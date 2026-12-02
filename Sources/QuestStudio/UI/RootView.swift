import SwiftUI
import AVFoundation

struct RootView: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        NavigationSplitView {
            List(selection: $m.section) {
                Section {
                    ForEach([NavSection.record, .library], id: \.self) { s in
                        // .tag must be the outermost modifier (and ForEach ids are NavSection, not its String id),
                        // otherwise List selection can't match the row and it isn't clickable
                        Label(s.title, systemImage: s.icon).font(.system(size: 15))
                            .badge(s == .library ? m.clips.count : 0)
                            .tag(s)
                    }
                }
                Section {
                    ForEach([NavSection.connect, .remote, .tools], id: \.self) { s in
                        Label(s.title, systemImage: s.icon).font(.system(size: 15)).tag(s)
                    }
                } header: { Text(tr("头显")).font(.system(size: 12, weight: .semibold)) }
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .bottom) { DeviceBadge().padding(10) }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
        } detail: {
            Group {
                switch m.section ?? .record {
                case .record: RecordView()
                case .library: LibraryView()
                case .connect: ConnectView()
                case .remote: RemoteView()
                case .tools: ToolsView()
                }
            }
            .toolbar { ToolbarItem(placement: .primaryAction) { ToolbarRecord() } }
        }
    }

    /// Debug: `--args -qsSnapshotHero <dir>` renders the framing preview for every aspect to PNGs
    /// (works with the display asleep; used to check layout without a screenshot).
    @MainActor static func snapshotHeroIfAsked(_ m: AppModel) async {
        guard let dir = UserDefaults.standard.string(forKey: "qsSnapshotHero") else { return }
        try? await Task.sleep(nanoseconds: 2_000_000_000)   // let thumbnails load
        let saved = m.settings
        for a in Aspect.allCases {
            for f in Framing.allCases {
                m.settings.aspect = a; m.settings.framing = f; m.settings.tierIndex = m.settings.defaultTierIndex
                let r = ImageRenderer(content: HeroPreview().environmentObject(m).frame(width: 760).padding(20).background(Color.gray.opacity(0.15)))
                r.scale = 1
                if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("hero-\(a.fileTag)-\(f.rawValue).png"))
                }
            }
        }
        m.settings = saved
        NSApp.terminate(nil)
    }
}

/// Compact record control in the window toolbar, reachable from every page.
struct ToolbarRecord: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        Button {
            Task { m.phase.isRecording ? await m.stopRecording() : await m.startRecording() }
        } label: {
            if let since = m.recordingSince {
                TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                    Label(tr("停止 ") + formatElapsed(ctx.date.timeIntervalSince(since)), systemImage: "stop.fill").monospacedDigit()
                }
            } else {
                Label {
                    Text(m.phase.isBusy ? tr("处理中…") : tr("录制"))
                } icon: {
                    Image(systemName: "record.circle.fill").foregroundStyle(.red)
                }
            }
        }
        .labelStyle(.titleAndIcon)
        .buttonStyle(.borderedProminent)
        .tint(m.phase.isRecording ? .gray : .red)
        .disabled(m.phase.isBusy || (m.device == nil && !m.phase.isRecording))
    }
}
