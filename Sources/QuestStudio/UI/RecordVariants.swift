import SwiftUI

// MARK: version A — viewfinder + one settings column

struct RecordViewA: View {
    @EnvironmentObject var m: AppModel

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                Viewfinder()
                HStack(spacing: 16) {
                    StatusLine()
                    Spacer(minLength: 8)
                    LatestClipButton()
                }
                .padding(.horizontal, 20).padding(.vertical, 10)
                .background(.bar)
                .overlay(alignment: .top) { Divider() }
            }
            Divider()
            VStack(spacing: 0) {
                ScrollView {
                    RecordOptions()
                        .padding(18)
                }
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    OutcomeSummary()
                    BigRecordButton()
                    RecordExtras()
                }
                .padding(18)
                .background(.bar)
            }
            .frame(width: 320)
        }
    }
}

/// Dark stage with the aspect-shaped preview as big as the window allows.
struct Viewfinder: View {
    var body: some View {
        HeroPreview(height: nil, specChips: false)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(white: 0.11))
    }
}

// MARK: version B — preset cards, viewfinder, bottom bar

/// The five quick picks (12-02, from the fov measurements in docs/capture-internals.md):
/// 横屏 = standard 4K · 竖屏 = ultra-wide 9:16 (standard 9:16 is only 51° wide) · 方形 = standard 3840² master to
/// crop later · 最大视野 = ultra-wide whole eye · 3D = native side by side. Ultra-wide uses the 2K source (≈ the eye's
/// own detail; bigger is upscaling).
struct RecordPreset: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let aspect: Aspect
    let stereo: Bool
    let framing: Framing
    /// output size this pick selects (nil = the aspect's default tier)
    var size: VideoSize? = nil
    var fps = 60

    static var all: [RecordPreset] {[
        RecordPreset(id: "landscape", title: tr("横屏视频"), subtitle: tr("YouTube / B站 · 4K"), icon: "rectangle",
                     aspect: .r16x9, stereo: false, framing: .wide, size: VideoSize(w: 3840, h: 2160)),
        RecordPreset(id: "portrait", title: tr("竖屏短视频"), subtitle: tr("抖音 / Shorts · 超广角"), icon: "rectangle.portrait",
                     aspect: .r9x16, stereo: false, framing: .ultra),
        RecordPreset(id: "square", title: tr("方形母版"), subtitle: tr("后期随意裁横竖"), icon: "crop",
                     aspect: .r1x1, stereo: false, framing: .wide, size: VideoSize(w: 3840, h: 3840)),
        RecordPreset(id: "ultra", title: tr("最大视野"), subtitle: tr("一只眼看到的全部"), icon: "viewfinder",
                     aspect: .native, stereo: false, framing: .ultra),
        RecordPreset(id: "stereo", title: tr("3D 视频"), subtitle: tr("左右眼，VR 里看"), icon: "vision.pro",
                     aspect: .native, stereo: true, framing: .wide, size: VideoSize(w: 4128, h: 2208)),
    ]}

    /// the settings this pick produces (other fields as in `base`)
    func settings(from base: RecordSettings = RecordSettings()) -> RecordSettings {
        var s = base
        s.aspect = aspect; s.stereo = stereo; s.framing = framing; s.fps = fps
        s.tierIndex = size.flatMap { want in s.tiers.firstIndex { $0.w == want.w && $0.h == want.h } } ?? s.defaultTierIndex
        return s
    }

    func matches(_ s: RecordSettings) -> Bool {
        let t = settings(from: s)
        return s.aspect == aspect && s.stereo == stereo && s.effectiveFraming == framing
            && s.size.w == t.size.w && s.size.h == t.size.h && s.fps == fps
    }

    static func == (a: RecordPreset, b: RecordPreset) -> Bool { a.id == b.id }

    /// "1276×2268 · 67°×98°" (3D: per eye)
    var spec: String {
        let s = settings()
        let (h, v) = s.viewAngles
        return "\(s.size.label) · " + (stereo ? tr("每眼 \(h)°×\(v)°") : "\(h)°×\(v)°") + (fps == 60 ? "" : " · \(fps) fps")
    }
}

/// Final home (12-02): quick-pick cards, big viewfinder, the custom settings fixed on the right (collapsible),
/// record bar along the bottom.
struct RecordViewFinal: View {
    @EnvironmentObject var m: AppModel
    @AppStorage("customPanelOpen") private var panelOpen = true

    var current: RecordPreset? { RecordPreset.all.first { $0.matches(m.settings) } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                GeometryReader { geo in
                    // always one row: panel open = the 5 presets (the panel is the custom part), closed = 5 + 自定义
                    let cols = panelOpen ? 5 : 6
                    VStack(spacing: 0) {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: cols), spacing: 8) {
                            ForEach(RecordPreset.all) { p in
                                PresetCard(title: p.title, subtitle: p.subtitle, spec: p.spec, icon: p.icon, selected: current == p, compact: true) { m.apply(p) }
                            }
                            if !panelOpen {
                            PresetCard(title: tr("自定义"), subtitle: tr("在右边自己调"),
                                       spec: current == nil ? m.settings.size.label : tr("画幅、视野、画质"),
                                       icon: "slider.horizontal.3", selected: current == nil, compact: true) {
                                withAnimation(.easeInOut(duration: 0.2)) { panelOpen = true }
                            }
                            }
                        }
                        .disabled(m.phase != .idle)
                        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 10)

                        HeroPreview(height: nil, specChips: false)
                            .padding(.horizontal, 24).padding(.bottom, 16)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                if panelOpen {
                    Divider()
                    CustomPanel { withAnimation(.easeInOut(duration: 0.2)) { panelOpen = false } }
                        .frame(width: 320)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            bottomBar
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var bottomBar: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                OutcomeSummary(compact: true)
                StatusLine()
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 4) {
                ShutterButton(recording: m.phase.isRecording, busy: m.phase.isBusy) {
                    Task { m.phase.isRecording ? await m.stopRecording() : await m.startRecording() }
                }
                .disabled(m.device == nil && !m.phase.isRecording)
                TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                    Text(m.recordingSince.map { formatElapsed(ctx.date.timeIntervalSince($0)) } ?? tr("录制"))
                        .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(m.phase.isRecording ? Color.red : Color.secondary)
                }
            }

            HStack(spacing: 16) {
                RecordExtras()
                Button { withAnimation(.easeInOut(duration: 0.2)) { panelOpen.toggle() } } label: {
                    Label(tr("自定义设置"), systemImage: "sidebar.right")
                }
                .help(panelOpen ? tr("收起右边的自定义设置") : tr("展开右边的自定义设置"))
                LatestClipButton(showName: false)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 24).padding(.vertical, 14)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

/// Right column: every record option, with a collapse button.
struct CustomPanel: View {
    let collapse: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(tr("自定义设置")).font(.headline)
                Spacer()
                Button(action: collapse) { Image(systemName: "sidebar.right") }
                    .buttonStyle(.borderless)
                    .help(tr("收起"))
            }
            .padding(.horizontal, 18).frame(height: 44)
            Divider()
            ScrollView { RecordOptions().padding(18) }
        }
        .background(.bar)
    }
}

struct RecordViewB: View {
    @EnvironmentObject var m: AppModel
    @State private var adjust = false

    var current: RecordPreset? { RecordPreset.all.first { $0.matches(m.settings) } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ForEach(RecordPreset.all) { p in
                    PresetCard(title: p.title, subtitle: p.subtitle, spec: p.spec, icon: p.icon, selected: current == p, compact: true) { m.apply(p) }
                }
                PresetCard(title: tr("自定义"), subtitle: tr("画幅、画质自己选"), spec: current == nil ? m.settings.size.label : tr("4:3、3:4、超广角横竖…"),
                           icon: "slider.horizontal.3", selected: current == nil) { adjust = true }
            }
            .disabled(m.phase != .idle)
            .padding(.horizontal, 20).padding(.vertical, 14)

            HeroPreview(height: nil, specChips: false)
                .padding(.horizontal, 24).padding(.bottom, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            bottomBar
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var bottomBar: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 12) {
                    OutcomeSummary(compact: true)
                    Button(tr("调整…")) { adjust = true }
                        .popover(isPresented: $adjust, arrowEdge: .top) {
                            ScrollView { RecordOptions().padding(18) }
                                .frame(width: 340, height: 560)
                        }
                        .disabled(m.phase != .idle)
                }
                StatusLine()
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 4) {
                ShutterButton(recording: m.phase.isRecording, busy: m.phase.isBusy) {
                    Task { m.phase.isRecording ? await m.stopRecording() : await m.startRecording() }
                }
                .disabled(m.device == nil && !m.phase.isRecording)
                TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                    Text(m.recordingSince.map { formatElapsed(ctx.date.timeIntervalSince($0)) } ?? tr("录制"))
                        .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(m.phase.isRecording ? Color.red : Color.secondary)
                }
            }

            HStack(spacing: 16) {
                RecordExtras()
                LatestClipButton(showName: false)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 24).padding(.vertical, 14)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

struct PresetCard: View {
    let title: String
    let subtitle: String
    let spec: String
    let icon: String
    let selected: Bool
    var compact = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: compact ? 3 : 6) {
                if compact {
                    HStack(spacing: 6) {
                        Image(systemName: icon).font(.system(size: 13, weight: .medium))
                            .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                            .frame(width: 16)
                        Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    }
                } else {
                    Image(systemName: icon).font(.system(size: 18, weight: .medium))
                        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                        .frame(height: 22)
                    Text(title).font(.system(size: 14, weight: .semibold))
                }
                Text(subtitle).font(compact ? .caption2 : .caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
                Text(spec).font(.caption2).foregroundStyle(.tertiary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, compact ? 10 : 12).padding(.vertical, compact ? 8 : 12)
            .background(RoundedRectangle(cornerRadius: compact ? 10 : 12, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor).opacity(hover ? 1 : 0.7)))
            .overlay(RoundedRectangle(cornerRadius: compact ? 10 : 12, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: selected ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: selected)
    }
}
