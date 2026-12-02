import SwiftUI
import AVKit

enum ClipFilter: String, CaseIterable, Identifiable {
    case all = "全部", landscape = "横", portrait = "竖", square = "方", stereo = "3D"
    var id: String { rawValue }
    /// 3D clips (left | right, "_LR" in the name) count by ONE eye's shape for 横 / 竖 / 方
    func matches(_ c: Clip, _ i: ClipInfo?) -> Bool {
        let is3D = c.name.contains("_LR")
        if self == .stereo { return is3D }
        guard let i else { return self == .all }
        let w = is3D ? i.width / 2 : i.width, h = i.height
        switch self {
        case .all, .stereo: return true
        case .landscape: return w > h
        case .portrait: return h > w
        case .square: return w == h
        }
    }
}

struct LibraryView: View {
    @EnvironmentObject var m: AppModel
    @State private var selected: URL?
    @State private var filter: ClipFilter = .all
    /// Details pane. Remembered, so the page opens in its final layout. Not SwiftUI's `.inspector`: inside the
    /// NavigationSplitView detail it shoved the whole window (sidebar included) left and back when it opened —
    /// the "jump" on entering 文件库 / pressing 详情 (12-01, frame-by-frame screen recording).
    @AppStorage("libraryInspector") private var showInspector = true

    var shown: [Clip] { m.clips.filter { filter.matches($0, m.clipInfo[$0.url]) } }

    /// new UI versions: filter / folder / details sit in a bar on the page (the window toolbar holds the page switch)
    var inlineBar = false

    var body: some View {
        if inlineBar {
            VStack(spacing: 0) {
                header
                Divider()
                content
            }
        } else {
            content
                .navigationTitle(tr("文件库"))
                .navigationSubtitle(tr("\(m.clips.count) 段 · \(m.folderPath)"))
                .toolbar {
                    ToolbarItem { filterPicker }
                    ToolbarItem { Button { NSWorkspace.shared.open(Library.folder) } label: { Label(tr("打开文件夹"), systemImage: "folder") } }
                    ToolbarItem { Button { m.refreshLibrary() } label: { Label(tr("刷新"), systemImage: "arrow.clockwise") } }
                    ToolbarItem { inspectorToggle }
                }
        }
    }

    private var content: some View {
        HStack(spacing: 0) {
            grid.frame(maxWidth: .infinity, maxHeight: .infinity)
            if showInspector {
                Divider()
                ClipInspector(url: selected)
                    .frame(width: 340)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .onAppear { if selected == nil { selected = m.lastClip ?? m.clips.first?.url } }
        .onChange(of: m.lastClip) { _, u in if let u { selected = u } }
    }

    private var filterPicker: some View {
        Picker(tr("筛选"), selection: $filter) {
            ForEach(ClipFilter.allCases) { Text(trv($0.rawValue)).tag($0) }
        }
        .pickerStyle(.segmented)
    }

    private var inspectorToggle: some View {
        Button { withAnimation(.easeInOut(duration: 0.22)) { showInspector.toggle() } } label: { Label(tr("详情"), systemImage: "sidebar.trailing") }
    }

    private var header: some View {
        HStack(spacing: 12) {
            filterPicker.labelsHidden().fixedSize()
            Text(tr("\(shown.count) 段")).foregroundStyle(.secondary).monospacedDigit()
            Spacer()
            Button { NSWorkspace.shared.open(Library.folder) } label: { Label(m.folderPath, systemImage: "folder") }
                .buttonStyle(.borderless).lineLimit(1).truncationMode(.middle)
                .help(tr("在 Finder 里打开"))
            Button { m.refreshLibrary() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless).help(tr("刷新"))
            inspectorToggle.labelStyle(.iconOnly).buttonStyle(.borderless).help(tr("详情"))
        }
        .font(.callout)
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    @ViewBuilder var grid: some View {
        if m.clips.isEmpty {
            ContentUnavailableView(tr("还没有录像"), systemImage: "photo.stack",
                                   description: Text(tr("在“录制”里点红色按钮，录完会自动出现在这里。")))
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210, maximum: 300), spacing: 16)], spacing: 18) {
                    ForEach(shown) { c in
                        ClipCard(clip: c, selected: c.url == selected)
                            .onTapGesture { select(c.url) }
                            .onTapGesture(count: 2) { NSWorkspace.shared.open(c.url) }
                            .contextMenu {
                                Button(tr("在 Finder 中显示")) { m.reveal(c.url) }
                                Button(tr("用默认应用打开")) { NSWorkspace.shared.open(c.url) }
                                Divider()
                                Button(tr("移到废纸篓"), role: .destructive) { trash(c.url) }
                            }
                    }
                }
                .padding(20)
            }
        }
    }

    func select(_ u: URL) {
        selected = u
        if !showInspector { withAnimation(.easeInOut(duration: 0.22)) { showInspector = true } }
    }

    func trash(_ u: URL) {
        if selected == u { selected = nil }
        m.trash(u)
    }
}

struct ClipCard: View {
    @EnvironmentObject var m: AppModel
    let clip: Clip
    let selected: Bool
    @State private var hover = false

    var info: ClipInfo? { m.clipInfo[clip.url] }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.black
                .aspectRatio(16.0 / 10.0, contentMode: .fit)
                .overlay {
                    if let t = m.thumbs[clip.url] {
                        Image(nsImage: t).resizable().scaledToFit()
                    } else if info == nil {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.white.opacity(0.4))
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let i = info { Chip(text: formatElapsed(i.duration)).padding(8) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 3))
            .shadow(color: .black.opacity(hover ? 0.25 : 0.1), radius: hover ? 10 : 4, y: hover ? 5 : 2)
            .scaleEffect(hover ? 1.02 : 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }

    var title: String {
        let f = DateFormatter(); f.locale = Locale(identifier: L10n.isEnglish ? "en_US" : "zh_CN"); f.dateFormat = tr("M月d日 HH:mm")
        let kind = clip.name.hasPrefix("system-") ? tr("系统录屏") : clip.name.contains("_LR") ? tr("3D 左右眼") : clip.name.contains("-uw") ? tr("超广角") : ""
        return f.string(from: clip.modified) + (kind.isEmpty ? "" : " · " + kind)
    }
    var subtitle: String {
        guard let i = info else { return tr("无法读取（可能没录完整）· \(clip.mb) MB") }
        return String(format: "%d×%d · %.0f fps · %d MB", i.width, i.height, i.fps, clip.mb)
    }
}

struct ClipInspector: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.openWindow) var openWindow
    let url: URL?
    @State private var player: AVPlayer?

    var body: some View {
        if let url {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ZStack {
                        Color.black
                        if let player { PlayerView(player: player) }
                    }
                    .aspectRatio(aspect, contentMode: .fit)
                    .frame(maxHeight: 420)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        OverlayIconButton(icon: "arrow.up.left.and.arrow.down.right", help: tr("全屏播放")) { fullScreen(url) }
                            .padding(8)
                    }

                    Text(url.lastPathComponent).font(.headline).textSelection(.enabled)

                    if let i = m.clipInfo[url] {
                        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                            row(tr("分辨率"), "\(i.width) × \(i.height)")
                            row(tr("帧率"), String(format: "%.1f fps", i.fps))
                            row(tr("时长"), formatElapsed(i.duration))
                            row(tr("平均码率"), String(format: "%.1f Mbps", i.mbps))
                            row(tr("大小"), "\(m.clips.first { $0.url == url }?.mb ?? 0) MB")
                        }
                        .font(.callout)
                    }

                    HStack {
                        Button { m.reveal(url) } label: { Label("Finder", systemImage: "folder") }
                        ShareLink(item: url) { Label(tr("共享"), systemImage: "square.and.arrow.up") }
                        Spacer()
                        Button(role: .destructive) { player = nil; m.trash(url) } label: { Label(tr("废纸篓"), systemImage: "trash") }
                    }
                }
                .padding(16)
            }
            .onAppear { player = AVPlayer(url: url) }
            .contextMenu { Button(tr("全屏播放")) { fullScreen(url) } }
            .onChange(of: url) { _, u in player = AVPlayer(url: u) }
        } else {
            ContentUnavailableView(tr("选一段录像"), systemImage: "play.rectangle")
        }
    }

    var aspect: CGFloat {
        guard let u = url, let i = m.clipInfo[u], i.height > 0 else { return 16 / 9 }
        return CGFloat(i.width) / CGFloat(i.height)
    }

    /// continue in the full-screen player window from where the inline player is
    func fullScreen(_ url: URL) {
        let t = player?.currentTime() ?? .zero
        player?.pause()
        m.playerRequest = PlayerRequest(url: url, time: t)
        openWindow(id: "player")
    }

    @ViewBuilder func row(_ k: String, _ v: String) -> some View {
        GridRow {
            Text(k).foregroundStyle(.secondary)
            Text(v).monospacedDigit().textSelection(.enabled)
        }
    }
}
