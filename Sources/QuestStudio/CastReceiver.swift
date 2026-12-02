import Foundation
import Network
import CoreMedia
import AVFoundation
import AppKit

/// Live cast receiver. The Quest cast service (`START_CASTING`) connects OUT to localhost:4445 with two
/// TCP sockets; `adb reverse tcp:4445 tcp:4445` brings them to this listener.
/// Wire format (verified on a Quest 3, 2026-12-01; details in docs/capture-internals.md):
/// - Every packet: 8-byte little-endian header `flags(0x10, |0x08 = last byte is pad count), topic(2),
///   u16 words (= payload/4 + 1), u16 seq, u16 0`, then the payload.
/// - Headset → host on ONE socket: `["MGIK", u32 LE n]`, then n packets: a 24-byte big-endian datagram
///   header `appId, datagramId, messageId, index, total, qos` and the message chunk(s).
/// - Host → headset on the OTHER socket: one packet = datagram header (headset's appId) + message.
/// - Messages are big-endian, `int32 type` first. We answer LayerConfiguration (300) with ActivateLayer (301)
///   and Ping (3) with Pong (4); VideoSegment (100) carries Annex-B H.264 after 3 ints.
final class CastReceiver {
    struct Stats: Equatable { var width = 0; var height = 0; var fps = 0.0; var mbps = 0.0 }
    enum Event { case connected, layer(w: Int, h: Int), stats(Stats), ended, recordingSaved, error(String) }

    let port: UInt16
    let preview: LivePreview
    /// called on the main queue
    var onEvent: ((Event) -> Void)?

    private let q = DispatchQueue(label: "cast-receiver")
    private var listener: NWListener?
    private var conns: [Conn] = []
    private var talker: Conn?
    private let h264 = H264Depacketizer()
    private var frameCount = 0, byteCount = 0, lastTick = Date()
    private var statsTimer: DispatchSourceTimer?

    init(port: UInt16 = 4445, preview: LivePreview) { self.port = port; self.preview = preview }

    func start() throws {
        guard listener == nil else { return }
        let p = NWParameters.tcp
        p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        p.allowLocalEndpointReuse = true
        let l = try NWListener(using: p)
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        l.stateUpdateHandler = { [weak self] s in
            if case .failed(let e) = s { self?.emit(.error(tr("端口 \(self?.port ?? 0) 监听失败：\(e)"))) }
        }
        l.start(queue: q)
        listener = l
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now() + 1, repeating: 1)
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume(); statsTimer = t
    }

    func stop() {
        q.async { [self] in
            listener?.cancel(); listener = nil
            statsTimer?.cancel(); statsTimer = nil
            for c in conns { c.c.cancel() }
            conns = []; talker = nil
        }
    }

    // MARK: connections

    private final class Conn {
        let c: NWConnection
        var buf: [UInt8] = []
        var pos = 0
        var seqOut: UInt16 = 0
        var datagramOut: Int32 = 0
        var left = 0
        var parts: [ArraySlice<UInt8>] = []
        var chunks: [Int32: [Int32: [UInt8]]] = [:]
        var appId: Int32 = 0
        var gotBytes = false
        init(_ c: NWConnection) { self.c = c }
    }

    private func accept(_ nc: NWConnection) {
        let c = Conn(nc)
        conns.append(c)
        nc.stateUpdateHandler = { [weak self, weak c] s in
            guard let self, let c else { return }
            switch s {
            case .failed, .cancelled: self.drop(c)
            default: break
            }
        }
        nc.start(queue: q)
        receive(c)
    }

    private func drop(_ c: Conn) {
        guard let i = conns.firstIndex(where: { $0 === c }) else { return }
        conns.remove(at: i)
        if c === talker { talker = nil; emit(.ended) }
    }

    private func receive(_ c: Conn) {
        c.c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, err in
            guard let self else { return }
            if let data, !data.isEmpty {
                if !c.gotBytes { c.gotBytes = true; self.talker = c; self.h264.reset(); self.emit(.connected) }
                c.buf.append(contentsOf: data)
                self.parse(c)
            }
            if done || err != nil { c.c.cancel(); return }
            self.receive(c)
        }
    }

    /// the socket the headset reads from = the newest other open connection
    private func writer(for c: Conn) -> Conn? { conns.last { $0 !== c && !$0.gotBytes } ?? conns.last { $0 !== c } }

    // MARK: parsing

    private func parse(_ c: Conn) {
        while c.buf.count - c.pos >= 8 {
            let b = c.buf, p = c.pos
            let flags = b[p]
            let words = Int(b[p + 2]) | Int(b[p + 3]) << 8
            let total = (words + 1) * 4
            guard c.buf.count - p >= total else { break }
            var end = p + total
            if flags & 0x08 != 0, total > 8 { end -= Int(b[end - 1]) }
            let payload = b[(p + 8)..<max(p + 8, end)]
            c.pos += total
            packet(c, payload)
        }
        if c.pos > 1 << 20 || c.pos == c.buf.count { c.buf.removeFirst(c.pos); c.pos = 0 }
    }

    private func packet(_ c: Conn, _ p: ArraySlice<UInt8>) {
        if c.left == 0 {
            guard p.count >= 8, Array(p.prefix(4)) == Array("MGIK".utf8) else { return }
            c.left = Int(le32(p, 4)); c.parts = []
            return
        }
        c.parts.append(p); c.left -= 1
        guard c.left == 0, let hdr = c.parts.first, hdr.count >= 24 else { return }
        let appId = be32(hdr, 0), mid = be32(hdr, 8), idx = be32(hdr, 12), total = be32(hdr, 16)
        c.appId = appId
        var chunk: [UInt8] = Array(hdr.dropFirst(24))
        for x in c.parts.dropFirst() { chunk.append(contentsOf: x) }
        if total <= 1 { message(c, chunk); return }
        c.chunks[mid, default: [:]][idx] = chunk
        if let ch = c.chunks[mid], ch.count == Int(total) {
            c.chunks[mid] = nil
            message(c, (0..<total).flatMap { ch[$0] ?? [] })
        }
    }

    private func message(_ c: Conn, _ m: [UInt8]) {
        guard m.count >= 4 else { return }
        let s = m[...]
        switch be32(s, 0) {
        case 300 where m.count >= 16:               // LayerConfiguration: layerId, w, h, …
            let layer = be32(s, 4)
            emit(.layer(w: Int(be32(s, 8)), h: Int(be32(s, 12))))
            send(from: c, [301, layer])            // ActivateLayer — layers start inactive
        case 3 where m.count >= 8:                  // Ping → Pong (feeds congestion control)
            send(from: c, [4, be32(s, 4)])
        case 100 where m.count > 16:                // VideoSegment: layerId, gopIndex, canonicalIndex, Annex-B
            frameCount += 1; byteCount += m.count - 16
            for sb in h264.feed(m[16...]) { preview.enqueue(sb, newFormat: h264.formatChanged) }
        case 305:                                   // a recording finished while casting
            emit(.recordingSaved)
        case 8:                                     // StopCasting (headset side) — only from the current stream;
            if c === talker { emit(.ended) }        // an old connection saying goodbye after a restart doesn't count
        default: break
        }
    }

    private func send(from c: Conn, _ ints: [Int32]) {
        guard let w = writer(for: c) else { return }
        var body: [UInt8] = []
        func put(_ v: Int32) { withUnsafeBytes(of: v.bigEndian) { body.append(contentsOf: $0) } }
        for v in [c.appId, w.datagramOut, w.datagramOut, 0, 1, 2] { put(v) }
        w.datagramOut &+= 1
        for v in ints { put(v) }
        let words = body.count / 4 + 1
        var pkt: [UInt8] = [0x10, 2, UInt8(words & 0xff), UInt8(words >> 8), UInt8(w.seqOut & 0xff), UInt8(w.seqOut >> 8), 0, 0]
        w.seqOut &+= 1
        pkt.append(contentsOf: body)
        w.c.send(content: Data(pkt), completion: .idempotent)
    }

    private func tick() {
        let now = Date(), dt = now.timeIntervalSince(lastTick)
        guard dt > 0 else { return }
        let st = Stats(width: h264.width, height: h264.height, fps: Double(frameCount) / dt, mbps: Double(byteCount) * 8 / dt / 1e6)
        frameCount = 0; byteCount = 0; lastTick = now
        if talker != nil { emit(.stats(st)) }
    }

    private func emit(_ e: Event) { DispatchQueue.main.async { [weak self] in self?.onEvent?(e) } }
}

private func be32(_ b: ArraySlice<UInt8>, _ o: Int) -> Int32 {
    let i = b.startIndex + o
    return Int32(bitPattern: UInt32(b[i]) << 24 | UInt32(b[i + 1]) << 16 | UInt32(b[i + 2]) << 8 | UInt32(b[i + 3]))
}
private func le32(_ b: ArraySlice<UInt8>, _ o: Int) -> UInt32 {
    let i = b.startIndex + o
    return UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
}

/// Annex-B H.264 → CMSampleBuffers (AVCC) ready for AVSampleBufferDisplayLayer.
/// The cast encoder sends SPS/PPS + one IDR at start (and again after every size change), then P frames only.
final class H264Depacketizer {
    private var sps: [UInt8]?, pps: [UInt8]?
    private var format: CMVideoFormatDescription?
    private(set) var formatChanged = false
    private(set) var width = 0, height = 0

    func reset() { sps = nil; pps = nil; format = nil; width = 0; height = 0 }

    func feed(_ data: ArraySlice<UInt8>) -> [CMSampleBuffer] {
        formatChanged = false
        var avcc: [UInt8] = []
        var newParams = false
        for nal in Self.split(data) where !nal.isEmpty {
            switch nal[nal.startIndex] & 0x1f {
            case 7: if sps != Array(nal) { sps = Array(nal); newParams = true }
            case 8: if pps != Array(nal) { pps = Array(nal); newParams = true }
            default:
                let n = UInt32(nal.count).bigEndian
                withUnsafeBytes(of: n) { avcc.append(contentsOf: $0) }
                avcc.append(contentsOf: nal)
            }
        }
        if newParams || format == nil, let sps, let pps { makeFormat(sps, pps) }
        guard !avcc.isEmpty, let format else { return [] }
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: avcc.count,
                                                 blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
                                                 dataLength: avcc.count, flags: 0, blockBufferOut: &block) == noErr, let block,
              avcc.withUnsafeBytes({ CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: avcc.count) }) == noErr
        else { return [] }
        var sb: CMSampleBuffer?
        var size = avcc.count
        guard CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format, sampleCount: 1,
                                        sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1,
                                        sampleSizeArray: &size, sampleBufferOut: &sb) == noErr, let sb else { return [] }
        if let att = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true), CFArrayGetCount(att) > 0 {
            let d = unsafeBitCast(CFArrayGetValueAtIndex(att, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(d, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return [sb]
    }

    private func makeFormat(_ sps: [UInt8], _ pps: [UInt8]) {
        var f: CMVideoFormatDescription?
        let st = sps.withUnsafeBufferPointer { s in
            pps.withUnsafeBufferPointer { p in
                let ptrs = [s.baseAddress!, p.baseAddress!]
                let sizes = [sps.count, pps.count]
                return CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: kCFAllocatorDefault, parameterSetCount: 2,
                                                                           parameterSetPointers: ptrs, parameterSetSizes: sizes,
                                                                           nalUnitHeaderLength: 4, formatDescriptionOut: &f)
            }
        }
        guard st == noErr, let f else { return }
        format = f; formatChanged = true
        let d = CMVideoFormatDescriptionGetDimensions(f)
        width = Int(d.width); height = Int(d.height)
    }

    /// split on 00 00 01 / 00 00 00 01 start codes
    static func split(_ b: ArraySlice<UInt8>) -> [ArraySlice<UInt8>] {
        var out: [ArraySlice<UInt8>] = []
        var i = b.startIndex, start: Int? = nil
        let end = b.endIndex
        while i + 2 < end {
            if b[i] == 0, b[i + 1] == 0, b[i + 2] == 1 {
                if let s = start {
                    var e = i
                    while e > s, b[e - 1] == 0 { e -= 1 }
                    out.append(b[s..<e])
                }
                i += 3; start = i
            } else { i += 1 }
        }
        if let s = start, s < end { out.append(b[s..<end]) }
        return out
    }
}

/// Owns the display layer the live cast is drawn into (one view shows it at a time).
final class LivePreview {
    let layer: AVSampleBufferDisplayLayer = {
        let l = AVSampleBufferDisplayLayer()
        l.videoGravity = .resizeAspect
        l.backgroundColor = NSColor.black.cgColor
        return l
    }()

    func enqueue(_ sb: CMSampleBuffer, newFormat: Bool) {
        let r = layer.sampleBufferRenderer
        if newFormat || r.status == .failed { r.flush() }
        r.enqueue(sb)
    }

    func clear() { layer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil) }
}
