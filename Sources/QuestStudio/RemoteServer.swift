import Foundation
import Network

/// Tiny HTTP server for the remote page (Quest browser / phone on the same Wi-Fi).
/// One request per connection (Connection: close); every request needs ?t=<token>.
final class RemoteServer {
    let port: UInt16
    let token: String
    weak var model: AppModel?
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "remote-server")

    init(port: UInt16, token: String, model: AppModel) {
        self.port = port; self.token = token; self.model = model
    }

    func start() throws {
        let l = try NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: port)!)
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        l.start(queue: queue)
        listener = l
    }

    private func accept(_ c: NWConnection) {
        c.start(queue: queue)
        receive(c, Data())
    }

    private func receive(_ c: NWConnection, _ buf: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, err in
            guard let self else { c.cancel(); return }
            var b = buf
            if let data { b.append(data) }
            if let r = b.range(of: Data("\r\n\r\n".utf8)) {
                self.route(c, String(decoding: b[..<r.lowerBound], as: UTF8.self))
            } else if done || err != nil || b.count > 65536 {
                c.cancel()
            } else {
                self.receive(c, b)
            }
        }
    }

    private func route(_ c: NWConnection, _ head: String) {
        let lines = head.components(separatedBy: "\r\n")
        let parts = lines.first?.split(separator: " ").map(String.init) ?? []
        guard parts.count >= 2, let comps = URLComponents(string: parts[1]) else { return send(c, 400, "bad request") }
        let method = parts[0]
        var q: [String: String] = [:]
        for i in comps.queryItems ?? [] { q[i.name] = i.value ?? "" }
        var headers: [String: String] = [:]
        for l in lines.dropFirst() {
            if let i = l.firstIndex(of: ":") { headers[l[..<i].lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces) }
        }
        guard q["t"] == token else { return send(c, 403, tr("需要正确的链接（Mac 上 WideQuest 窗口里的二维码 / 地址）"), type: "text/plain; charset=utf-8") }
        let path = comps.path

        if path == "/" { return send(c, 200, RemotePage.html, type: "text/html; charset=utf-8") }
        if path.hasPrefix("/files/") {
            let name = String(path.dropFirst(7))
            return serveFile(c, name: name, range: headers["range"], download: q["dl"] != nil)
        }
        Task { @MainActor in
            guard let m = self.model else { return self.send(c, 503, "{}") }
            switch (method, path) {
            case ("GET", "/api/status"):
                let data = (try? JSONSerialization.data(withJSONObject: m.statusJSON())) ?? Data("{}".utf8)
                self.send(c, 200, data, type: "application/json; charset=utf-8")
            case ("POST", "/api/start"):
                Task { await m.startRecording() }; self.send(c, 200, "{}")
            case ("POST", "/api/stop"):
                Task { await m.stopRecording() }; self.send(c, 200, "{}")
            case ("POST", "/api/sys"):     // system recorder start / stop (toggle)
                Task { await m.toggleSystemRecording() }; self.send(c, 200, "{}")
            case ("POST", "/api/cast"):
                Task { await m.toggleCast() }; self.send(c, 200, "{}")
            case ("POST", "/api/set"):
                m.remoteSet(aspect: q["aspect"], framing: q["framing"], eye: q["eye"], tier: q["tier"], fps: q["fps"], bitrate: q["bitrate"], stereo: q["stereo"],
                           preview: q["preview"], previewBitrate: q["previewBitrate"], sysPreset: q["sysPreset"], sysBitrate: q["sysBitrate"]); self.send(c, 200, "{}")
            default:
                self.send(c, 404, "{}")
            }
        }
    }

    private func send(_ c: NWConnection, _ code: Int, _ body: String, type: String = "application/json; charset=utf-8") {
        send(c, code, Data(body.utf8), type: type)
    }

    private func send(_ c: NWConnection, _ code: Int, _ body: Data, type: String) {
        let head = "HTTP/1.1 \(code) \(code == 200 ? "OK" : "Error")\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        var d = Data(head.utf8); d.append(body)
        c.send(content: d, completion: .contentProcessed { _ in c.cancel() })
    }

    private func serveFile(_ c: NWConnection, name: String, range: String?, download: Bool) {
        let folder = Library.folder.standardizedFileURL
        let f = folder.appendingPathComponent(name).standardizedFileURL
        guard f.deletingLastPathComponent().path == folder.path,
              let size = (try? f.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > 0,
              let fh = try? FileHandle(forReadingFrom: f) else { return send(c, 404, "{}") }
        var start = 0, end = size - 1
        if let r = range, r.hasPrefix("bytes=") {
            let spec = r.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false).map(String.init)
            if spec.count == 2 {
                if spec[0].isEmpty, let n = Int(spec[1]) { start = max(0, size - n) }
                else { start = Int(spec[0]) ?? 0; if let e = Int(spec[1]) { end = min(e, size - 1) } }
            }
        }
        guard start <= end else { return send(c, 416, "{}") }
        var head = "HTTP/1.1 \(range == nil ? "200 OK" : "206 Partial Content")\r\nContent-Type: video/mp4\r\nAccept-Ranges: bytes\r\nContent-Length: \(end - start + 1)\r\nConnection: close\r\n"
        if range != nil { head += "Content-Range: bytes \(start)-\(end)/\(size)\r\n" }
        if download {
            let enc = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "video.mp4"
            head += "Content-Disposition: attachment; filename*=UTF-8''\(enc)\r\n"
        }
        head += "\r\n"
        try? fh.seek(toOffset: UInt64(start))
        c.send(content: Data(head.utf8), completion: .contentProcessed { _ in })
        pump(c, fh, left: end - start + 1)
    }

    private func pump(_ c: NWConnection, _ fh: FileHandle, left: Int) {
        guard left > 0, let chunk = try? fh.read(upToCount: min(1 << 20, left)), !chunk.isEmpty else {
            try? fh.close(); c.cancel(); return
        }
        c.send(content: chunk, completion: .contentProcessed { [weak self] err in
            if err != nil { try? fh.close(); c.cancel(); return }
            self?.pump(c, fh, left: left - chunk.count)
        })
    }
}
