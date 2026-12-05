import SwiftUI

// Shared pieces of the two redesigned UIs (docs/ui-redesign.md): two pages (录制 / 文件库) in the toolbar,
// device pill, settings window, plain-language record options and the "将录制" summary.

/// The 录制 page layout (12-02: the user keeps the new shell — header + two pages + settings window — and
/// switches only the home page between three layouts). Raw values stay "a" / "b"; the old "classic" value
/// (sidebar UI) now means 上下排, the old record page inside the new shell.
enum UIVariant: String, CaseIterable, Identifiable {
    case a, stacked, b
    static let key = "uiVariant"
    init(stored: String?) {
        self = stored == "classic" ? .stacked : (stored.flatMap(UIVariant.init(rawValue:)) ?? .a)
    }
    var id: String { rawValue }
    var label: String {
        switch self {
        case .a: return tr("左右排：取景器 + 设置栏")
        case .stacked: return tr("上下排：预览在上，设置在下")
        case .b: return tr("预设卡片：点一下就设好")
        }
    }
    var short: String {
        switch self {
        case .a: return tr("左右")
        case .stacked: return tr("上下")
        case .b: return tr("卡片")
        }
    }
    var icon: String {
        switch self {
        case .a: return "rectangle.split.2x1"
        case .stacked: return "rectangle.split.1x2"
        case .b: return "rectangle.grid.3x2"
        }
    }
}

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, connect, remote, system, advanced
    var id: String { rawValue }
    var title: String {
        switch self {
        case .general: return tr("通用")
        case .connect: return tr("连接")
        case .remote: return tr("遥控")
        case .system: return tr("系统录屏")
        case .advanced: return tr("高级")
        }
    }
    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .connect: return "cable.connector"
        case .remote: return "iphone.radiowaves.left.and.right"
        case .system: return "record.circle"
        case .advanced: return "terminal"
        }
    }
}

/// Picks the UI version. Debug launch tasks live here so they work for every version.
struct MainRoot: View {
    @EnvironmentObject var m: AppModel
    @AppStorage(UIVariant.key) private var variantRaw = UIVariant.a.rawValue
    @Environment(\.openWindow) var openWindow
    @Environment(\.openSettings) var openSettings

    var variant: UIVariant { UIVariant(stored: variantRaw) }

    var body: some View {
        Group {
            // the old sidebar shell stays in the code (hide, don't delete): `--args -qsSidebarUI 1`
            if UserDefaults.standard.bool(forKey: "qsSidebarUI") { RootView() } else { ModernRoot(variant: variant) }
        }
        .id(m.uiLanguage)   // rebuild every view in the new language
        .frame(minWidth: 980, minHeight: 680)
        .sheet(isPresented: $m.showPullSheet) { PullSheet().environmentObject(m) }
        .task {
            // debug: `--args -qsPullSheet 1` opens the pull window
            guard UserDefaults.standard.bool(forKey: "qsPullSheet") else { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            m.openPullSheet()
            // debug: `-qsPullTest <id>` then pulls that MediaStore id (tests the pull without clicking)
            if let id = UserDefaults.standard.string(forKey: "qsPullTest") {
                while m.remoteLoading || m.remoteFiles.isEmpty { try? await Task.sleep(nanoseconds: 300_000_000) }
                await m.pullSelected([id])
            }
        }
        .task { await RootView.snapshotHeroIfAsked(m) }
        .task { await UISnapshot.runIfAsked(m, setVariant: { variantRaw = $0.rawValue }, openSettings: { openSettings() }) }
        .task {
            // debug: `--args -qsCastWindow full|window` opens the live-cast window (tests without clicking)
            guard let v = UserDefaults.standard.string(forKey: "qsCastWindow") else { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            openWindow(id: "cast")
            if v == "full" { try? await Task.sleep(nanoseconds: 500_000_000); m.castFullScreenRequest += 1 }
            if !m.cast.isOn { await m.startCast() }
        }
        .task {
            // debug: `--args -qsPlayLatest 1` opens the newest clip in the full-screen player
            guard UserDefaults.standard.bool(forKey: "qsPlayLatest") else { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let c = m.clips.first else { return }
            m.playerRequest = PlayerRequest(url: c.url, time: .zero)
            openWindow(id: "player")
        }
    }
}

/// Window: a tall header (device card · 录制 / 文件库 · home layout · settings) over the page.
/// The main window hides its title bar (QuestStudioApp), so the header sits where the toolbar was.
struct ModernRoot: View {
    @EnvironmentObject var m: AppModel
    let variant: UIVariant

    var page: NavSection { m.section == .library ? .library : .record }

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(page: page)
            Group {
                if page == .library {
                    LibraryView(inlineBar: true)
                } else if let raw = UserDefaults.standard.string(forKey: "qsLayout"), let v = UIVariant(rawValue: raw) {
                    // earlier layouts stay in the code (hide, don't delete): `--args -qsLayout a|stacked|b`
                    switch v {
                    case .a: RecordViewA()
                    case .stacked: RecordView()
                    case .b: RecordViewB()
                    }
                } else {
                    RecordViewFinal()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(.container, edges: .top)
        .navigationTitle("")
        .onAppear { if m.section != .library { m.section = .record } }
    }
}

struct AppHeader: View {
    @EnvironmentObject var m: AppModel
    let page: NavSection
    static let height: CGFloat = 72

    var body: some View {
        ZStack {
            HStack(spacing: 12) {
                DeviceCard()
                Spacer(minLength: 12)
                SettingsButton(iconOnly: true)
            }
            Picker("", selection: Binding(get: { page }, set: { m.section = $0 })) {
                Text(tr("录制")).tag(NavSection.record)
                Text(m.clips.isEmpty ? tr("文件库") : tr("文件库 \(m.clips.count)")).tag(NavSection.library)
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.large).frame(width: 240)
        }
        .padding(.leading, 86)      // traffic lights
        .padding(.trailing, 18)
        .frame(height: Self.height)
        .frame(maxWidth: .infinity)
        .background { WindowDragArea().background(.bar) }
        .overlay(alignment: .bottom) { Divider() }
    }
}

/// Empty header space drags the window (title bar is hidden); double-click zooms like a title bar.
struct WindowDragArea: View {
    var body: some View {
        let base = Color.clear.contentShape(Rectangle())
            .onTapGesture(count: 2) { NSApp.keyWindow?.zoom(nil) }
        if #available(macOS 15.0, *) { base.gesture(WindowDragGesture()) } else { base }
    }
}

/// Home page layout: 左右 / 上下 / 卡片 (also in Settings → 通用).
struct LayoutPicker: View {
    @EnvironmentObject var m: AppModel
    @AppStorage(UIVariant.key) private var variantRaw = UIVariant.a.rawValue
    var body: some View {
        Picker("", selection: Binding(get: { UIVariant(stored: variantRaw) }, set: { variantRaw = $0.rawValue })) {
            ForEach(UIVariant.allCases) { v in
                Label(v.short, systemImage: v.icon).labelStyle(.titleAndIcon).help(v.label).tag(v)
            }
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
        .disabled(m.phase != .idle)
        .help(tr("主页样式"))
    }
}

struct SettingsButton: View {
    @EnvironmentObject var m: AppModel
    var tab: SettingsTab? = nil
    var iconOnly = false
    @Environment(\.openSettings) var openSettings
    var body: some View {
        Button {
            if let tab { m.settingsTab = tab }
            openSettings()
        } label: {
            if iconOnly { Image(systemName: "gearshape").font(.system(size: 15)).frame(width: 22, height: 20) }
            else { Label(tr("设置"), systemImage: "gearshape") }
        }
        .controlSize(iconOnly ? .large : .regular)
        .help(tr("设置：连接、遥控、系统录屏、保存位置（⌘,）"))
    }
}

// MARK: device pill

struct DevicePill: View {
    @EnvironmentObject var m: AppModel
    @State private var open = false
    @Environment(\.openSettings) var openSettings

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 6) {
                Circle().fill(m.device == nil ? Color.orange : Color.green).frame(width: 7, height: 7)
                Text(m.device.map { $0.model.replacingOccurrences(of: "_", with: " ") } ?? tr("头显未连接"))
                    .font(.system(size: 12, weight: .semibold))
                if let d = m.device {
                    Text(d.isWireless ? "Wi-Fi" : "USB").foregroundStyle(.secondary)
                    if let b = m.info?.battery { Text("\(b)%").foregroundStyle(.secondary).monospacedDigit() }
                }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
            }
            .font(.system(size: 12))
            .padding(.horizontal, 6)
        }
        .popover(isPresented: $open, arrowEdge: .bottom) { DevicePopover(open: $open) }
        .help(tr("头显连接"))
    }
}

/// Header device card: icon · Quest 3 · ● USB · 100%; click → the same popover as the pill.
struct DeviceCard: View {
    @EnvironmentObject var m: AppModel
    @State private var open = false
    @State private var hover = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(m.device == nil ? Color.gray.opacity(0.2) : Color.accentColor.opacity(0.15))
                        .frame(width: 36, height: 36)
                    Image(systemName: "vision.pro").font(.system(size: 16, weight: .medium))
                        .foregroundStyle(m.device == nil ? Color.secondary : Color.accentColor)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.device.map { $0.model.replacingOccurrences(of: "_", with: " ") } ?? tr("头显未连接"))
                        .font(.system(size: 13, weight: .semibold))
                    HStack(spacing: 6) {
                        Circle().fill(m.device == nil ? Color.orange : Color.green).frame(width: 6, height: 6)
                        if let d = m.device {
                            Text(d.isWireless ? "Wi-Fi" : "USB")
                            if let b = m.info?.battery { Text("·  \(b)%" + (m.info?.charging == true ? " ⚡︎" : "")).monospacedDigit() }
                        } else {
                            Text(tr("点这里看怎么连"))
                        }
                    }
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary)
                    .padding(.leading, 2)
            }
            .padding(.vertical, 6).padding(.leading, 6).padding(.trailing, 12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(hover || open ? 0.09 : 0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .popover(isPresented: $open, arrowEdge: .bottom) { DevicePopover(open: $open) }
        .help(tr("头显连接"))
    }
}

struct DevicePopover: View {
    @EnvironmentObject var m: AppModel
    @Binding var open: Bool
    @Environment(\.openSettings) var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if m.devices.isEmpty {
                Label(tr("没找到头显"), systemImage: "exclamationmark.triangle").font(.headline)
                ConnectSteps()
            } else {
                Text(tr("头显")).font(.headline)
                if m.devices.count > 1 {
                    Picker("", selection: Binding(get: { m.selectedID }, set: { m.select($0) })) {
                        ForEach(m.devices) { d in Text(d.label).tag(Optional(d.id)) }
                    }
                    .labelsHidden()
                }
                if let d = m.device {
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                        GridRow { Text(tr("设备")).foregroundStyle(.secondary); Text(d.label) }
                        GridRow { Text(tr("连接")).foregroundStyle(.secondary); Text(d.isWireless ? "Wi-Fi" : "USB") }
                        if let b = m.info?.battery {
                            GridRow { Text(tr("电量")).foregroundStyle(.secondary); Text("\(b)%" + (m.info?.charging == true ? tr(" · 充电中") : "")) }
                        }
                    }
                    .font(.callout)
                    if !d.isWireless {
                        Button { Task { await m.goWireless() } } label: { Label(tr("切到无线（之后可以拔线）"), systemImage: "wifi") }
                    }
                }
            }
            Divider()
            HStack {
                Button(tr("刷新")) { Task { await m.refreshDevices() } }
                Spacer()
                Button(tr("更多连接方式…")) { m.settingsTab = .connect; open = false; openSettings() }
            }
        }
        .padding(16)
        .frame(width: 320)
    }
}

/// The three things to do when no headset shows up.
struct ConnectSteps: View {
    var light = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            step(1, tr("用 USB-C 线把头显连到这台 Mac"))
            step(2, tr("戴上头显，在弹出的窗口里点「允许 USB 调试」"))
            step(3, tr("头显需要先打开开发者模式（Meta Horizon 手机 App → 设备 → 开发者模式）"))
        }
        .font(.callout)
    }
    func step(_ n: Int, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(n)").font(.system(size: 11, weight: .bold)).frame(width: 18, height: 18)
                .background(Circle().fill(light ? Color.white.opacity(0.2) : Color.accentColor.opacity(0.18)))
            Text(t).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: record options (version A column, version B "调整…" popover)

struct OptionGroup<Content: View>: View {
    let title: String
    var note: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            content
            if let note, !note.isEmpty {
                Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension RecordSettings {
    static func bitrateChoice(_ b: Int) -> String {
        switch b {
        case ..<45: return tr("\(b) Mbps · 省空间")
        case 45..<100: return b == 60 ? tr("\(b) Mbps · 推荐") : tr("\(b) Mbps · 标准")
        case 100..<maxBitrate: return tr("\(b) Mbps · 高画质")
        default: return tr("极致 ≈200 Mbps")
        }
    }

    /// What the file covers, degrees (horizontal, vertical; 3D = per eye). Pinhole model from the 12-02 measurements:
    /// standard (fov 0) long side ≈ 80°, other aspects centre crops; ultra-wide = the crop on the fov 32 canvas,
    /// whose focal length is 0.566 × the fov 0 one (docs/capture-internals.md, tools/fov-map).
    var viewAngles: (Int, Int) {
        let t = tan(40.0 * .pi / 180), deg = 180.0 / .pi
        if isUltra {
            let S = Double(request.w), f = S / 2 / t * (2174.0 / 3840.0), c = S / 2
            let x0 = crop.left * S, y0 = crop.top * S
            func span(_ a: Double, _ len: Double) -> Int { Int(((atan((a + len - c) / f) - atan((a - c) / f)) * deg).rounded()) }
            return (span(x0, Double(size.w)), span(y0, Double(size.h)))
        }
        let r = aspect.ratio
        let th = r >= 1 ? t : t * r, tv = r >= 1 ? t / r : t
        return (Int((2 * atan(th) * deg).rounded()), Int((2 * atan(tv) * deg).rounded()))
    }

    /// ≈ upper bound of the file size, from the bitrate cap (static scenes use less)
    var mbPerMinute: Int { (isMax ? 200 : bitrateMbps) * 60 / 8 }

    var tierText: [String] {
        tiers.enumerated().map { i, s in
            if isUltra {
                // plain words instead of the S×S canvas: one eye has ≈2064×2208 px, the default source matches it
                let src = UltraWide.sources[min(i, UltraWide.sources.count - 1)]
                let note = src == UltraWide.defaultSource ? tr("原生清晰度，推荐")
                    : src > UltraWide.defaultSource ? tr("放大，文件更大") : tr("省空间")
                return tr("\(s.grade)  \(s.label)（\(note)）")
            }
            if stereo { return tr("\(VideoSize(w: s.w / 2, h: s.h).grade) 每眼  \(s.label)") }
            return "\(s.grade)  \(s.label)"
        }
    }

    /// what the user gets, in words: "平面 · 标准视野 · 右眼"
    var kindText: String {
        let (h, v) = viewAngles
        return stereo ? tr("3D 左右眼并排 · 每眼 \(h)°×\(v)°") : tr("平面 · \(framing.label)视野 \(h)°×\(v)° · \(eyeSide.label)")
    }

    var warnings: [String] {
        var parts: [String] = []
        if expectedFps < fps { parts.append(tr("\(size.label) 超过头显编码器的速度，实际约 \(expectedFps) fps")) }
        if fps > 90 { parts.append(tr("120 fps：录制时头显显示切到 120 Hz，录完恢复")) }
        if isMax { parts.append(tr("极致画质：1 分钟约 1.5 GB，帧率会比设定略低")) }
        return parts
    }
}

struct AspectGrid: View {
    @EnvironmentObject var m: AppModel
    var columns = 3
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
            ForEach(Aspect.allCases) { a in
                AspectChip(aspect: a, selected: m.settings.aspect == a) { m.setAspect(a) }
            }
        }
    }
}

/// Compact aspect button: shape + "16:9 横屏" in one small tile.
struct AspectChip: View {
    let aspect: Aspect
    let selected: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                AspectShape(aspect: aspect, selected: selected).scaleEffect(0.75).frame(height: 24)
                Text(aspect == .native ? tr("原生比例") : "\(aspect.rawValue) \(aspect.shortLabel)")
                    .font(.system(size: 11, weight: selected ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(hover ? 0.07 : 0.04)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// Every recording choice, top to bottom in the order you decide them.
struct RecordOptions: View {
    @EnvironmentObject var m: AppModel
    var showAspect = true
    var locked: Bool { m.phase != .idle }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if showAspect {
                OptionGroup(title: tr("画幅"), note: m.settings.stereo ? tr("3D：每只眼是这个比例，两只眼并排成一个画面") : m.settings.aspect.use) {
                    AspectGrid()
                }
            }
            OptionGroup(title: tr("类型")) {
                Picker("", selection: Binding(get: { m.settings.stereo }, set: { m.setStereo($0) })) {
                    Text(tr("平面")).tag(false)
                    Text(tr("3D 左右眼")).tag(true)
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            OptionGroup(title: tr("视野"), note: m.settings.stereo ? tr("3D 只有标准视野，两只眼都录。") : m.settings.framing.shortNote) {
                if m.settings.stereo {
                    // a disabled segmented picker draws its selected label almost invisible → plain fixed row
                    HStack(spacing: 6) {
                        Image(systemName: "lock.fill").font(.system(size: 10)).foregroundStyle(.secondary)
                        Text(tr("标准"))
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))
                } else {
                    Picker("", selection: Binding(get: { m.settings.effectiveFraming }, set: { m.setFraming($0) })) {
                        Text(tr("标准")).tag(Framing.wide)
                        Text(tr("超广角")).tag(Framing.ultra)
                    }
                    .pickerStyle(.segmented).labelsHidden()
                }
                if !m.settings.stereo {
                    Picker("", selection: Binding(get: { m.settings.eyeSide }, set: { m.setEyeSide($0) })) {
                        ForEach(EyeSide.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    .help(tr("平面录哪只眼。超广角下两只眼多出来的方向相反"))
                }
            }
            OptionGroup(title: tr("画质")) {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                    GridRow {
                        Text(tr("分辨率")).foregroundStyle(.secondary)
                        Picker("", selection: $m.settings.tierIndex) {
                            ForEach(Array(m.settings.tierText.enumerated()), id: \.offset) { i, t in Text(verbatim: t).tag(i) }
                        }
                        .labelsHidden()
                    }
                    GridRow {
                        Text(tr("帧率")).foregroundStyle(.secondary)
                        Picker("", selection: $m.settings.fps) {
                            ForEach(RecordSettings.fpsOptions, id: \.self) { f in
                                Text(verbatim: f == 60 ? tr("\(f) fps · 推荐") : "\(f) fps").tag(f)
                            }
                        }
                        .labelsHidden()
                    }
                    GridRow {
                        Text(tr("码率")).foregroundStyle(.secondary)
                        Picker("", selection: $m.settings.bitrateMbps) {
                            ForEach(RecordSettings.bitrateOptions, id: \.self) { Text(RecordSettings.bitrateChoice($0)).tag($0) }
                        }
                        .labelsHidden()
                    }
                }
                .font(.callout)
            }
        }
        .disabled(locked)
    }
}

extension Framing {
    var shortNote: String {
        self == .wide ? tr("和系统录屏一样的视野（水平约 80°）。")
                      : tr("一只眼能看到的全部画面（约 94°×100°），比标准多出外侧和上下一圈。")
    }
}

/// "将录制 3840×2160 · 60 fps" + kind + size per minute + warnings.
struct OutcomeSummary: View {
    @EnvironmentObject var m: AppModel
    var compact = false
    var body: some View {
        let s = m.settings
        VStack(alignment: .leading, spacing: 4) {
            if !compact { Text(tr("将录制")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary) }
            Text(verbatim: "\(s.size.label) · \(s.fps) fps").font(.system(size: compact ? 15 : 17, weight: .semibold)).monospacedDigit()
            Text(verbatim: tr("\(s.kindText) · 最多约 \(s.mbPerMinute) MB/分钟")).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(s.warnings, id: \.self) { w in
                Label(w, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Wide red record button (version A); the timer runs inside it while recording.
struct BigRecordButton: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        Button {
            Task { m.phase.isRecording ? await m.stopRecording() : await m.startRecording() }
        } label: {
            HStack(spacing: 10) {
                if m.phase.isBusy {
                    ProgressView().controlSize(.small).tint(.white)
                    Text(m.phase == .starting ? tr("正在开始…") : tr("正在保存…"))
                } else if let since = m.recordingSince {
                    Image(systemName: "stop.fill")
                    TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                        Text(tr("停止录制  ") + formatElapsed(ctx.date.timeIntervalSince(since))).monospacedDigit()
                    }
                } else {
                    Circle().fill(.white).frame(width: 12, height: 12)
                    Text(tr("开始录制"))
                }
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity).frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(m.phase.isRecording ? Color(white: 0.2) : (m.device == nil ? Color.red.opacity(0.4) : Color.red)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(m.phase.isBusy || (m.device == nil && !m.phase.isRecording))
        .help(m.phase.isRecording ? tr("停止录制（⌘R）") : tr("开始录制（⌘R）"))
    }
}

/// 定时 + 常亮, small, under the record button.
struct RecordExtras: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        HStack(spacing: 12) {
            Menu {
                Picker(tr("定时停止"), selection: $m.autoStopMinutes) {
                    ForEach(AppModel.autoStopOptions, id: \.self) { Text($0 == 0 ? tr("不定时") : tr("\($0) 分钟后停")).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Label(m.autoStopMinutes == 0 ? tr("不定时") : tr("\(m.autoStopMinutes) 分钟后停"), systemImage: "timer")
            }
            .menuStyle(.borderlessButton).fixedSize()
            .help(tr("录到这个时长自动停止"))
            Toggle(isOn: Binding(get: { m.keepAwake }, set: { v in Task { await m.setKeepAwake(v) } })) {
                Label(tr("头显常亮"), systemImage: m.keepAwake ? "sun.max.fill" : "sun.max")
            }
            .toggleStyle(.button).buttonStyle(.borderless)
            .help(tr("录制时头显不熄屏（摘下也继续录）"))
        }
        .font(.callout)
    }
}

/// Newest clip: thumbnail + name, click → 文件库.
struct LatestClipButton: View {
    @EnvironmentObject var m: AppModel
    var showName = true
    var body: some View {
        if let c = m.clips.first {
            Button { m.section = .library } label: {
                HStack(spacing: 8) {
                    Group {
                        if let t = m.latestThumb { Image(nsImage: t).resizable().scaledToFill() } else { Color.black.opacity(0.3) }
                    }
                    .frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.15)))
                    if showName {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr("最新录像")).font(.caption).foregroundStyle(.secondary)
                            Text(m.clipInfo[c.url].map { "\($0.width)×\($0.height) · \(formatElapsed($0.duration))" } ?? c.name)
                                .font(.caption.weight(.medium)).lineLimit(1).monospacedDigit()
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(tr("打开文件库"))
        }
    }
}

/// Status message, readable size (it used to be a tiny grey caption).
struct StatusLine: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: icon).foregroundStyle(color)
            Text(m.device == nil && m.phase == .idle ? tr("头显未连接：按画面里的步骤连上") : m.message)
                .foregroundStyle(.primary.opacity(0.8)).lineLimit(2).textSelection(.enabled)
        }
        .font(.callout)
    }
    var icon: String {
        if m.phase.isRecording { return "record.circle.fill" }
        if m.device == nil { return "exclamationmark.triangle.fill" }
        return "info.circle"
    }
    var color: Color { m.phase.isRecording ? .red : (m.device == nil ? .orange : .secondary) }
}

extension AppModel {
    /// one-click setups (version B cards). Quality goes back to the recommended 60 fps / 60 Mbps / default size.
    func apply(_ p: RecordPreset) {
        guard !phase.isRecording, !phase.isBusy else { return }
        var s = p.settings(from: settings)
        s.bitrateMbps = 60
        settings = s
    }
}
