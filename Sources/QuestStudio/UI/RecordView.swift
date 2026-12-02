import SwiftUI

struct RecordView: View {
    @EnvironmentObject var m: AppModel
    var locked: Bool { m.phase != .idle }

    /// the encoder does ≈900 MP/s: say so when the chosen size × fps is more than that, plus 120 / MAX notes
    var encoderHint: String? {
        let s = m.settings
        var parts: [String] = []
        if s.expectedFps < s.fps { parts.append(tr("\(s.size.label) 超过编码器速度（约每秒 9 亿像素），实际约 \(s.expectedFps) fps")) }
        if s.fps > 90 { parts.append(tr("120 fps：录制时头显显示切到 120 Hz，录完恢复 90 Hz")) }
        if s.isMax { parts.append(tr("极致画质：约 200 Mbps，1 分钟约 1.5 GB，帧率会比设定略低")) }
        return parts.isEmpty ? nil : parts.joined(separator: tr("；"))
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HeroPreview()
                        .frame(maxWidth: .infinity)

                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: tr("画幅"), subtitle: m.settings.stereo ? tr("3D：每只眼是这个比例，左右眼并排成一个画面") : m.settings.aspect.use)
                        HStack(spacing: 10) {
                            ForEach(Aspect.allCases) { a in
                                AspectCard(aspect: a, selected: m.settings.aspect == a) { m.setAspect(a) }
                            }
                        }
                        .disabled(locked)
                    }

                    Card {
                        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 14) {
                            GridRow {
                                Text(tr("分辨率")).foregroundStyle(.secondary)
                                Picker("", selection: $m.settings.tierIndex) {
                                    ForEach(Array(m.settings.tiers.enumerated()), id: \.offset) { i, s in
                                        Text(verbatim: m.settings.stereo
                                             ? tr("\(VideoSize(w: s.w / 2, h: s.h).grade) 每眼  \(s.label)（每眼 \(s.w / 2)×\(s.h)）")
                                             : m.settings.tierText[i]).tag(i)
                                    }
                                }
                                .labelsHidden().frame(width: 240, alignment: .leading)
                                Text(tr("帧率")).foregroundStyle(.secondary).padding(.leading, 12)
                                Picker("", selection: $m.settings.fps) {
                                    ForEach(RecordSettings.fpsOptions, id: \.self) { Text(verbatim: "\($0)").tag($0) }
                                }
                                .pickerStyle(.segmented).labelsHidden().frame(width: 270)
                                .help(tr("帧/秒，最高 = 头显显示刷新率。选 120 时应用会把头显显示切到 120 Hz，录完恢复"))
                            }
                            GridRow {
                                Text(tr("画面")).foregroundStyle(.secondary)
                                Picker("", selection: Binding(get: { m.settings.stereo }, set: { m.setStereo($0) })) {
                                    Text(tr("平面")).tag(false)
                                    Text(tr("3D 左右眼")).tag(true)
                                }
                                .pickerStyle(.segmented).labelsHidden().frame(width: 240)
                                Text(tr("取景")).foregroundStyle(.secondary).padding(.leading, 12)
                                HStack(spacing: 8) {
                                    Picker("", selection: Binding(get: { m.settings.effectiveFraming }, set: { m.setFraming($0) })) {
                                        ForEach(Framing.allCases) { Text($0.label).tag($0) }
                                    }
                                    .pickerStyle(.segmented).labelsHidden().frame(width: 150)
                                    Picker("", selection: Binding(get: { m.settings.eyeSide }, set: { m.setEyeSide($0) })) {
                                        ForEach(EyeSide.allCases) { Text($0.label).tag($0) }
                                    }
                                    .pickerStyle(.segmented).labelsHidden().frame(width: 112)
                                    .help(tr("平面录哪只眼。超广角下两只眼多出来的方向相反"))
                                }
                                .disabled(m.settings.stereo)
                            }
                            GridRow {
                                Text(tr("码率上限")).foregroundStyle(.secondary)
                                Picker("", selection: $m.settings.bitrateMbps) {
                                    ForEach(RecordSettings.bitrateOptions, id: \.self) { Text(RecordSettings.bitrateLabel($0)).tag($0) }
                                }
                                .pickerStyle(.segmented).labelsHidden().frame(width: 380)
                                .gridCellColumns(3)
                                .help(tr("“极致” = 头显的 MAX 编码预设，约 200 Mbps，帧率会略低一点。静态画面 60M 实际约 37 Mbps，150M 约 90 Mbps"))
                            }
                        }
                        .disabled(locked)
                        Text(m.settings.stereo
                             ? tr("3D：左右眼各录一半，左半 = 左眼、右半 = 右眼（全宽 SBS）。文件名带 _LR，VR 播放器会自动按 3D 放。只有标准取景。")
                             : m.settings.framing.note).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true).padding(.top, 10)
                        if let hint = encoderHint {
                            Label(hint, systemImage: "gauge.with.dots.needle.67percent")
                                .font(.caption).foregroundStyle(.orange)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(24)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
            RecordBar()
        }
        .navigationTitle(tr("录制"))
        .navigationSubtitle(m.settings.summary)
    }
}

/// Top of the record page: one click starts a live cast of what the headset shows, in the recording's
/// aspect and framing. Before that it shows the last clip's first frame as a framing sketch.
struct HeroPreview: View {
    @EnvironmentObject var m: AppModel
    /// fixed strip height (classic page); nil = as big as the space it gets (new versions)
    var height: CGFloat? = 340
    /// size / fps / framing chips over the picture (the new versions show them next to the record button instead)
    var specChips = true
    @Environment(\.openWindow) var openWindow
    @Environment(\.dismissWindow) var dismissWindow

    var ratio: CGFloat {
        let s = m.settings.tiers[0]
        return CGFloat(s.w) / CGFloat(s.h)
    }

    var body: some View {
        // explicit size: overlays (thumbnail fill, chips) must get exactly the aspect rect, not the row width
        GeometryReader { g in
            let h = min(g.size.height, g.size.width / ratio)
            content.frame(width: h * ratio, height: h).position(x: g.size.width / 2, y: g.size.height / 2)
        }
        .frame(height: height)
    }

    private var content: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return shape.fill(Color.black)
            .overlay {
                if m.cast.isOn && m.castWindowOpen {
                    VStack(spacing: 10) {
                        Image(systemName: "macwindow.on.rectangle").font(.system(size: 30))
                        Text(tr("投屏画面在单独的窗口里")).font(.callout.weight(.medium))
                        Button(tr("放回这里")) { dismissWindow(id: "cast") }
                            .buttonStyle(.borderedProminent)
                    }
                    .foregroundStyle(.white.opacity(0.85))
                } else if m.cast.isOn {
                    LiveCastView(preview: m.livePreview)
                        .overlay {
                            if m.cast == .starting {
                                VStack(spacing: 10) {
                                    ProgressView().controlSize(.large).tint(.white)
                                    Text(tr("正在连接头显…")).font(.callout)
                                }
                                .foregroundStyle(.white.opacity(0.8))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(.black.opacity(0.35))
                            }
                        }
                } else {
                    ZStack {
                        if let img = m.latestThumb {
                            // overlay (not a ZStack sibling of the frame) so the filled image can't grow it
                            Image(nsImage: img).resizable().scaledToFill().opacity(0.35).blur(radius: 1.5)
                        }
                        CastStartButton()
                    }
                }
            }
            .overlay {
                VStack {
                    // narrow (portrait) frames get a compact row instead of chips running off the edge
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            if m.cast == .live { LiveChip() }
                            if specChips {
                                Chip(text: m.settings.size.label)
                                Chip(text: "\(m.settings.fps) fps")
                            }
                            Spacer(minLength: 8)
                            if let since = m.recordingSince { RecPill(since: since) }
                            windowButtons
                            CastMenu()
                        }
                        HStack(spacing: 6) {
                            if m.cast == .live { LiveChip() }
                            Spacer(minLength: 0)
                            if let since = m.recordingSince { RecPill(since: since) }
                            windowButtons
                            CastMenu()
                        }
                    }
                    Spacer()
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            if specChips { angleChip }
                            statsChip(short: false)
                            Spacer(minLength: 8)
                            deviceChip
                            stopButton(short: false)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            statsChip(short: true)
                            HStack(spacing: 6) {
                                if specChips { angleChip }
                                Spacer(minLength: 0)
                                deviceChip
                                stopButton(short: true)
                            }
                        }
                    }
                }
                .padding(12)
            }
            .clipShape(shape)
            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: m.settings.aspect)
            .animation(.easeOut, value: m.settings.framing)
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: m.settings.stereo)
            .animation(.easeOut(duration: 0.2), value: m.cast)
    }
}

extension HeroPreview {
    /// open the live cast in its own window / full screen (casting starts if it isn't on yet)
    @ViewBuilder var windowButtons: some View {
        if !m.castWindowOpen {
            OverlayIconButton(icon: "macwindow.on.rectangle", help: tr("在单独窗口里看投屏")) { popOut(full: false) }
            OverlayIconButton(icon: "arrow.up.left.and.arrow.down.right", help: tr("全屏看投屏")) { popOut(full: true) }
        }
    }

    func popOut(full: Bool) {
        openWindow(id: "cast")
        if full { m.castFullScreenRequest += 1 }
        if !m.cast.isOn, m.device != nil, m.phase == .idle { Task { await m.startCast() } }
    }

    var angleChip: some View {
        Chip(text: m.settings.stereo ? tr("3D 左右眼") : "\(m.settings.framing.label) · \(m.settings.eyeSide.label)",
             icon: m.settings.stereo ? "eyeglasses" : "angle")
    }

    @ViewBuilder func statsChip(short: Bool) -> some View {
        if m.cast == .live, let s = m.castStats, s.width > 0 {
            let fps = Int(s.fps.rounded()), mb = String(format: "%.1f", s.mbps)
            Chip(text: short ? "\(s.width)×\(s.height) · \(fps) fps · \(mb)M" : tr("预览 \(s.width)×\(s.height) · \(fps) fps · \(mb) Mbps"),
                 icon: "dot.radiowaves.left.and.right")
        }
    }

    @ViewBuilder var deviceChip: some View {
        if m.device == nil { Chip(text: tr("头显未连接"), icon: "exclamationmark.triangle") }
    }

    @ViewBuilder func stopButton(short: Bool) -> some View {
        if m.cast.isOn {
            Button { Task { await m.stopCast() } } label: {
                Label(short ? tr("停止") : tr("停止投屏"), systemImage: "stop.fill").font(.system(size: 11, weight: .semibold))
                    .lineLimit(1).fixedSize()
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            .buttonStyle(.plain).environment(\.colorScheme, .dark)
            .help(tr("停止投屏（录制不受影响）"))
        }
    }
}

/// Big round "start casting" button in the middle of the idle hero.
struct CastStartButton: View {
    @EnvironmentObject var m: AppModel
    @State private var hover = false
    var body: some View {
        VStack(spacing: 10) {
            Button { Task { await m.startCast() } } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 64, height: 64)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                    .scaleEffect(hover ? 1.06 : 1)
            }
            .buttonStyle(.plain)
            .environment(\.colorScheme, .dark)
            .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
            .disabled(m.device == nil || m.phase != .idle)
            .help(tr("开始投屏，实时看头显画面（⌘P）"))
            Text(m.device == nil ? tr("连上头显后可以实时投屏") : tr("点一下看头显的实时画面")).font(.callout.weight(.medium))
                .foregroundStyle(.white.opacity(0.85))
            if m.device == nil {
                ConnectSteps(light: true).foregroundStyle(.white.opacity(0.75)).frame(maxWidth: 380).padding(.top, 6)
            }
            if case .failed(let e) = m.cast {
                Text(e).font(.caption).foregroundStyle(.orange).multilineTextAlignment(.center)
                    .lineLimit(3).frame(maxWidth: 420)
            }
        }
        .padding()
    }
}

struct LiveChip: View {
    @State private var pulse = false
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(.red).frame(width: 7, height: 7).opacity(pulse ? 0.35 : 1)
            Text(tr("实时"))
        }
        .font(.system(size: 11, weight: .bold))
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.ultraThinMaterial, in: Capsule())
        .environment(\.colorScheme, .dark)
        .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever()) { pulse = true } }
    }
}

/// Cast parameters: preview quality (stream scale) + bitrate. Size, aspect and fps follow the recording.
struct CastMenu: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        Menu {
            Picker(tr("预览清晰度"), selection: $m.castSettings.quality) {
                ForEach(PreviewQuality.allCases) { q in Text(verbatim: tr("\(q.label)（长边 \(q.longSide)）")).tag(q) }
            }
            .pickerStyle(.inline)
            Picker(tr("预览码率"), selection: $m.castSettings.bitrateMbps) {
                ForEach(CastSettings.bitrateOptions, id: \.self) { Text("\($0) Mbps").tag($0) }
            }
            .pickerStyle(.inline)
            Divider()
            Text(tr("画幅、取景、帧率跟随下面的录制设置"))
            Text(verbatim: tr("投屏中直接按录制：录出来仍是 \(m.settings.size.label)"))
            if m.castSettings.quality == .full {
                Text(tr("原画会和录像抢编码器（4K 录像码率约降 40%），边看边录建议用高清"))
            }
        } label: {
            Image(systemName: "slider.horizontal.3").font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(.ultraThinMaterial, in: Capsule())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .environment(\.colorScheme, .dark)
        .help(tr("投屏参数"))
    }
}

struct RecordBar: View {
    @EnvironmentObject var m: AppModel

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                    Text(m.recordingSince.map { formatElapsed(ctx.date.timeIntervalSince($0)) } ?? "00:00")
                        .font(.system(size: 26, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundStyle(m.phase.isRecording ? Color.red : Color.secondary)
                }
                Text(m.message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            ShutterButton(recording: m.phase.isRecording, busy: m.phase.isBusy) {
                Task { m.phase.isRecording ? await m.stopRecording() : await m.startRecording() }
            }
            .disabled(m.device == nil && !m.phase.isRecording)

            HStack(spacing: 10) {
                Menu {
                    Picker(tr("定时停止"), selection: $m.autoStopMinutes) {
                        ForEach(AppModel.autoStopOptions, id: \.self) { Text($0 == 0 ? tr("不定时") : tr("\($0) 分钟后停")).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label(m.autoStopMinutes == 0 ? tr("定时") : tr("\(m.autoStopMinutes) 分钟"), systemImage: "timer")
                }
                .menuStyle(.borderlessButton).fixedSize()
                Toggle(isOn: Binding(get: { m.keepAwake }, set: { v in Task { await m.setKeepAwake(v) } })) {
                    Label(tr("常亮"), systemImage: "sun.max")
                }
                .toggleStyle(.button)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 24).padding(.vertical, 14)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
