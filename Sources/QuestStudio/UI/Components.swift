import SwiftUI
import AVKit
import CoreImage.CIFilterBuiltins

// MARK: card container

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .shadow(color: .black.opacity(0.06), radius: 6, y: 2)
            )
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
    }
}

struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
            if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.tertiary) }
        }
    }
}

/// Small capsule label used over the preview ("3200×1800", "60 fps").
struct Chip: View {
    let text: String
    var icon: String? = nil
    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon) }
            Text(text)
        }
        .font(.system(size: 11, weight: .semibold)).monospacedDigit()
        .lineLimit(1).fixedSize()
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.ultraThinMaterial, in: Capsule())
        .environment(\.colorScheme, .dark)
    }
}

// MARK: record controls

/// Camera-app style shutter: red circle that morphs into a rounded square while recording.
struct ShutterButton: View {
    let recording: Bool
    let busy: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().strokeBorder(Color.primary.opacity(hover ? 0.35 : 0.22), lineWidth: 4)
                    .frame(width: 70, height: 70)
                RoundedRectangle(cornerRadius: recording ? 7 : 27, style: .continuous)
                    .fill(Color.red.gradient)
                    .frame(width: recording ? 28 : 54, height: recording ? 28 : 54)
                if busy { ProgressView().controlSize(.small).tint(.white) }
            }
            .contentShape(Circle())
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: recording)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .disabled(busy)
        .help(recording ? tr("停止录制（⌘R）") : tr("开始录制（⌘R）"))
    }
}

struct RecPill: View {
    let since: Date
    @State private var blink = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            HStack(spacing: 6) {
                Circle().fill(.white).frame(width: 8, height: 8).opacity(blink ? 0.3 : 1)
                Text("REC  " + elapsed(ctx.date)).font(.system(size: 12, weight: .bold)).monospacedDigit()
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color.red, in: Capsule())
        }
        .onAppear { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { blink = true } }
    }
    func elapsed(_ now: Date) -> String { formatElapsed(now.timeIntervalSince(since)) }
}

func formatElapsed(_ t: TimeInterval) -> String {
    let s = max(0, Int(t))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60)
}

// MARK: aspect card

struct AspectShape: View {
    let aspect: Aspect
    let selected: Bool
    var body: some View {
        let r = aspect.ratio
        let box: CGFloat = 30
        let w = r >= 1 ? box : box * r, h = r >= 1 ? box / r : box
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(selected ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.06))
            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.35), lineWidth: 1.5))
            .frame(width: w, height: h)
            .frame(width: box, height: box)
    }
}

struct AspectCard: View {
    let aspect: Aspect
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                AspectShape(aspect: aspect, selected: selected)
                Text(aspect.ratioText).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                Text(aspect.shortLabel).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(hover ? 0.06 : 0.035))
            )
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: selected)
    }
}

extension Aspect {
    var shortLabel: String {
        switch self {
        case .r16x9: return tr("横屏")
        case .r9x16: return tr("竖屏")
        case .r1x1: return tr("方形")
        case .r4x3: return tr("经典")
        case .r3x4: return tr("竖版")
        case .native: return tr("= 屏幕")
        }
    }
}

// MARK: device badge

struct DeviceBadge: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(m.device == nil ? Color.gray.opacity(0.2) : Color.accentColor.opacity(0.15))
                    .frame(width: 36, height: 36)
                Image(systemName: "vision.pro").font(.system(size: 16, weight: .medium))
                    .foregroundStyle(m.device == nil ? Color.secondary : Color.accentColor)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(m.device.map { $0.model.replacingOccurrences(of: "_", with: " ") } ?? tr("未连接"))
                    .font(.system(size: 13, weight: .semibold))
                HStack(spacing: 6) {
                    Circle().fill(m.device == nil ? Color.orange : Color.green).frame(width: 6, height: 6)
                    Text(m.device == nil ? tr("插上 USB 线") : (m.device!.isWireless ? "Wi-Fi" : "USB"))
                    if let b = m.info?.battery { Text("·  \(b)%") }
                }
                .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}

// MARK: player + QR

/// AVPlayerView wrapper. SwiftUI's VideoPlayer crashes at metadata init when built with SwiftPM
/// against the macOS 26 runtime (_AVKit_SwiftUI getSuperclassMetadata), so use AppKit directly.
struct PlayerView: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView {
        let v = AVPlayerView()
        v.controlsStyle = .floating
        v.showsFullScreenToggleButton = true
        v.player = player
        return v
    }
    func updateNSView(_ v: AVPlayerView, context: Context) {
        if v.player !== player { v.player = player }
    }
}

func qrImage(_ s: String, scale: CGFloat = 10) -> NSImage? {
    let f = CIFilter.qrCodeGenerator()
    f.message = Data(s.utf8)
    f.correctionLevel = "M"
    guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)),
          let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
    return NSImage(cgImage: cg, size: NSSize(width: out.extent.width, height: out.extent.height))
}

/// Hosts the live-cast AVSampleBufferDisplayLayer.
struct LiveCastView: NSViewRepresentable {
    let preview: LivePreview
    final class Host: NSView {
        var sub: CALayer?
        override func layout() { super.layout(); CATransaction.begin(); CATransaction.setDisableActions(true); sub?.frame = bounds; CATransaction.commit() }
    }
    func makeNSView(context: Context) -> Host {
        let v = Host()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.black.cgColor
        preview.layer.removeFromSuperlayer()
        v.layer?.addSublayer(preview.layer)
        v.sub = preview.layer
        return v
    }
    func updateNSView(_ v: Host, context: Context) { v.needsLayout = true }
}


// MARK: separate windows (cast, player) + full screen

/// Hands the hosting NSWindow to `onWindow` once it exists (SwiftUI has no direct API for full screen),
/// and optionally handles Esc in that window. The NSView keeps the window itself: SwiftUI @State read from a
/// long-lived key monitor can be stale (nil), and onExitCommand never fires while AVPlayerView has focus.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void
    var onEsc: ((NSWindow) -> Void)? = nil
    func makeNSView(context: Context) -> HookView {
        let v = HookView()
        v.onWindow = onWindow; v.onEsc = onEsc
        return v
    }
    func updateNSView(_ v: HookView, context: Context) { v.onEsc = onEsc }

    final class HookView: NSView {
        var onWindow: ((NSWindow) -> Void)?
        var onEsc: ((NSWindow) -> Void)?
        private var monitor: Any?
        private weak var handed: NSWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let w = window else {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
                return
            }
            if handed !== w {
                handed = w
                DispatchQueue.main.async { [weak self] in if let self, let w = self.window { self.onWindow?(w) } }
            }
            if monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                    guard e.keyCode == 53, let self, let f = self.onEsc, let w = self.window, e.window === w else { return e }
                    f(w); return nil
                }
            }
        }
        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
}

extension NSWindow {
    /// SwiftUI marks extra `Window` scenes as auxiliary (fullScreenAuxiliary + auxiliary): they can enter full
    /// screen but AppKit then refuses to leave it (no willExit, Esc / ⌃⌘F / green button all ignored).
    /// Make it a primary full-screen window — again before every toggle, SwiftUI may reset it.
    func makeFullScreenPrimary() {
        var b = collectionBehavior
        b.remove([.fullScreenAuxiliary, .auxiliary])
        b.insert([.fullScreenPrimary, .primary])
        collectionBehavior = b
    }
    func toggleFullScreenPrimary() { makeFullScreenPrimary(); toggleFullScreen(nil) }
}

/// Small round icon button used on top of video (dark material).
struct OverlayIconButton: View {
    let icon: String
    let help: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 22)
                .background(.ultraThinMaterial, in: Capsule())
        }
        .buttonStyle(.plain).environment(\.colorScheme, .dark)
        .help(help)
    }
}

/// The live cast in its own window: resizable, full screen with the green button, double-click, ⌃⌘F or the
/// button; Esc leaves full screen. While it is open the record page shows a placeholder (one layer, one view).
struct CastWindowView: View {
    @EnvironmentObject var m: AppModel
    @State private var window: NSWindow?
    @State private var hover = false
    @State private var handledFull = 0

    var ratio: CGFloat {
        if let s = m.castStats, s.width > 0 { return CGFloat(s.width) / CGFloat(s.height) }
        let s = m.settings.size
        return CGFloat(s.w) / CGFloat(s.h)
    }

    var body: some View {
        ZStack {
            Color.black
            if m.cast.isOn {
                LiveCastView(preview: m.livePreview)
            } else {
                CastStartButton()
            }
        }
        .overlay(alignment: .top) {
            if hover || !m.cast.isOn {
                HStack(spacing: 6) {
                    if m.cast == .live { LiveChip() }
                    if let s = m.castStats, s.width > 0 {
                        Chip(text: "\(s.width)×\(s.height) · \(Int(s.fps.rounded())) fps · \(String(format: "%.1f", s.mbps)) Mbps", icon: "dot.radiowaves.left.and.right")
                    }
                    Spacer()
                    if let since = m.recordingSince { RecPill(since: since) }
                    OverlayIconButton(icon: isFull ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                                      help: isFull ? tr("退出全屏（Esc）") : tr("全屏（双击画面也可以）")) { window?.toggleFullScreenPrimary() }
                    if m.cast.isOn {
                        OverlayIconButton(icon: "stop.fill", help: tr("停止投屏")) { Task { await m.stopCast() } }
                    }
                }
                .padding(12)
                .transition(.opacity)
            }
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.2)) { hover = h } }
        .onTapGesture(count: 2) { window?.toggleFullScreenPrimary() }
        .frame(minWidth: 480, minHeight: 270)
        .background(WindowAccessor(onWindow: { w in
            window = w
            w.makeFullScreenPrimary()
            w.contentAspectRatio = NSSize(width: ratio, height: 1)
            // the default size includes the title bar → snap the content to the picture's aspect (no black bars)
            if !w.styleMask.contains(.fullScreen) {
                let cw = w.contentLayoutRect.width
                w.setContentSize(NSSize(width: cw, height: (cw / ratio).rounded()))
            }
            if m.castFullScreenRequest > handledFull { handledFull = m.castFullScreenRequest; enterFullScreen(w) }
        }, onEsc: { w in if w.styleMask.contains(.fullScreen) { w.toggleFullScreenPrimary() } }))
        .onChange(of: m.castFullScreenRequest) { _, n in
            guard let w = window, n > handledFull else { return }
            handledFull = n; enterFullScreen(w)
        }
        .onChange(of: ratio) { _, r in window?.contentAspectRatio = NSSize(width: r, height: 1) }
        .onAppear { m.castWindowViews += 1 }
        .onDisappear { m.castWindowViews -= 1 }
        .navigationTitle(tr("投屏画面"))
    }

    var isFull: Bool { window?.styleMask.contains(.fullScreen) ?? false }

    func enterFullScreen(_ w: NSWindow) {
        w.makeKeyAndOrderFront(nil)
        if !w.styleMask.contains(.fullScreen) { w.toggleFullScreenPrimary() }
    }
}

/// Clip player in its own window, opened from the library: a resizable window that keeps the clip's shape
/// ("在窗口中播放", like the cast window) or straight to full screen. Esc leaves full screen, then closes.
struct PlayerWindowView: View {
    @EnvironmentObject var m: AppModel
    @State private var player: AVPlayer?
    @State private var window: NSWindow?
    @State private var hover = false

    var ratio: CGFloat {
        guard let u = m.playerRequest?.url, let i = m.clipInfo[u], i.height > 0 else { return 16 / 9 }
        return CGFloat(i.width) / CGFloat(i.height)
    }

    var body: some View {
        ZStack {
            Color.black
            if let player { PlayerView(player: player) }
        }
        .overlay(alignment: .topTrailing) {
            if hover {
                OverlayIconButton(icon: isFull ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                                  help: isFull ? tr("退出全屏（Esc）") : tr("全屏")) { window?.toggleFullScreenPrimary() }
                    .padding(12).transition(.opacity)
            }
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.2)) { hover = h } }
        .frame(minWidth: 320, minHeight: 200)
        .background(WindowAccessor(onWindow: { w in
            window = w
            w.makeFullScreenPrimary()
            show(w)
        }, onEsc: { w in
            if w.styleMask.contains(.fullScreen) { w.toggleFullScreenPrimary() } else { w.close() }
        }))
        .onAppear { load() }
        .onChange(of: m.playerRequest) { _, _ in load(); if let w = window { show(w) } }
        .onDisappear { player?.pause(); player = nil }
        .navigationTitle(m.playerRequest?.url.lastPathComponent ?? tr("播放"))
    }

    var isFull: Bool { window?.styleMask.contains(.fullScreen) ?? false }

    func show(_ w: NSWindow) {
        w.makeKeyAndOrderFront(nil)
        if m.playerRequest?.fullScreen ?? true {
            if !w.styleMask.contains(.fullScreen) { w.toggleFullScreenPrimary() }
            return
        }
        if w.styleMask.contains(.fullScreen) { w.toggleFullScreenPrimary() }
        // window mode: the clip's shape, at most ~70% of the screen, no black bars
        // the content view runs under the title bar: add its height so the picture itself has the clip's shape
        let bar = max(0, (w.contentView?.frame.height ?? 0) - w.contentLayoutRect.height)
        let vis = (w.screen ?? NSScreen.main)?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
        var cw = min(vis.width * 0.7, 1280.0), ch = cw / ratio
        if ch > vis.height * 0.75 - bar { ch = vis.height * 0.75 - bar; cw = ch * ratio }
        w.contentAspectRatio = NSSize(width: cw, height: ch + bar)
        w.setContentSize(NSSize(width: cw.rounded(), height: (ch + bar).rounded()))
        w.center()
    }

    func load() {
        guard let r = m.playerRequest else { return }
        let p = AVPlayer(url: r.url)
        p.seek(to: r.time, toleranceBefore: .zero, toleranceAfter: .zero)
        p.play()
        player = p
    }
}
