import Foundation
import AVFoundation
import AppKit
import Combine

enum Phase: Equatable {
    case idle
    case starting
    case recording(since: Date)
    case finishing
    var isRecording: Bool { if case .recording = self { return true }; return false }
    var isBusy: Bool { self == .starting || self == .finishing }
}

struct PlayerRequest: Equatable {
    let url: URL
    let time: CMTime
    /// false = a normal resizable window (library "在窗口中播放"), true = straight to full screen
    var fullScreen = true
    let id = UUID()   // same clip again → still a new request
}

enum CastState: Equatable {
    case off, starting, live, failed(String)
    var isOn: Bool { self == .starting || self == .live }
}

enum NavSection: String, CaseIterable, Identifiable {
    case record, library, connect, remote, tools
    var id: String { rawValue }
    var title: String {
        switch self {
        case .record: return tr("录制")
        case .library: return tr("文件库")
        case .connect: return tr("连接")
        case .remote: return tr("遥控")
        case .tools: return tr("工具")
        }
    }
    var icon: String {
        switch self {
        case .record: return "record.circle"
        case .library: return "photo.stack"
        case .connect: return "cable.connector"
        case .remote: return "iphone.radiowaves.left.and.right"
        case .tools: return "wrench.and.screwdriver"
        }
    }
}

/// A headset advertising wireless debugging on the LAN (`adb mdns services`).
struct NearbyService: Identifiable, Hashable {
    var id: String { name + type }
    let name: String
    let type: String   // _adb-tls-connect._tcp / _adb-tls-pairing._tcp / _adb._tcp
    let host: String   // ip:port
    var isPairing: Bool { type.contains("pairing") }
}

@MainActor
final class AppModel: ObservableObject {
    let adb = ADB()

    @Published var devices: [Device] = []
    @Published var selectedID: String?
    @Published var info: Headset.Info?
    @Published var settings: RecordSettings { didSet { save(); if settings != oldValue { castFollowSettings() } } }
    @Published var castSettings: CastSettings { didSet { save(); if castSettings != oldValue { castFollowSettings() } } }
    @Published var cast: CastState = .off
    @Published var castStats: CastReceiver.Stats?
    @Published var phase: Phase = .idle
    @Published var message = tr("就绪")
    @Published var clips: [Clip] = []
    @Published var clipInfo: [URL: ClipInfo] = [:]
    @Published var thumbs: [URL: NSImage] = [:]
    @Published var commandLog: [String] = []
    @Published var keepAwake = true
    /// system recorder (MetaCam): settings, current headset config ("W×H @fps" or nil = defaults), live state
    @Published var sysSettings: SystemRecSettings { didSet { save() } }
    @Published var sysConfig: String?
    @Published var sysPhase: Phase = .idle
    /// where clips are saved (Library.folder), as shown in the UI; changes with chooseSaveFolder()
    @Published var folderPath = Library.displayPath
    /// UI language (跟随系统 / 中文 / English); switching re-renders every view
    @Published var uiLanguage = UILanguage(rawValue: UserDefaults.standard.string(forKey: L10n.key) ?? "") ?? .system {
        didSet {
            UserDefaults.standard.set(uiLanguage.rawValue, forKey: L10n.key)
            L10n.isEnglish = L10n.resolve()
            folderPath = Library.displayPath
        }
    }
    /// live cast shown in its own window (the record page then shows a placeholder)
    /// count, not a bool: a re-created view's onAppear can arrive before the old one's onDisappear
    @Published var castWindowViews = 0
    var castWindowOpen: Bool { castWindowViews > 0 }
    /// bumped to ask the (possibly already open) cast window to go full screen
    @Published var castFullScreenRequest = 0
    /// clip to play in the full-screen player window
    @Published var playerRequest: PlayerRequest?
    @Published var pairHost = ""
    @Published var pairCode = ""
    @Published var connectHost = ""
    @Published var lastClip: URL?
    /// pull window (从头显选择拉取): headset recordings, progress, per-file result
    @Published var showPullSheet = false
    @Published var remoteFiles: [Headset.RemoteVideo] = []
    @Published var remoteLoading = false
    @Published var remoteError: String?
    @Published var pullProgress: PullProgress?
    @Published var pullOutcome: [String: PullOutcome] = [:]
    /// local copies parked in 待修复/ (pulled but not playable), by headset name
    @Published var repairSources: Set<String> = []
    var pullCancel: ShellCancel?
    /// debug: `--args -qsSection library` opens that page (screenshots without clicking)
    @Published var section: NavSection? = NavSection(rawValue: UserDefaults.standard.string(forKey: "qsSection") ?? "") ?? .record
    @Published var settingsTab: SettingsTab = .general
    @Published var nearby: [NearbyService] = []
    @Published var scanning = false
    @Published var autoStopMinutes: Int = UserDefaults.standard.integer(forKey: "autoStopMinutes") {
        didSet { UserDefaults.standard.set(autoStopMinutes, forKey: "autoStopMinutes") }
    }
    static let autoStopOptions = [0, 1, 3, 5, 10, 30]
    private var recordingSerial = 0

    var latestThumb: NSImage? {
        // debug (README screenshots): `-qsHeroImage <file>` shows that picture instead of the newest clip
        if let p = UserDefaults.standard.string(forKey: "qsHeroImage"), let img = NSImage(contentsOfFile: p) { return img }
        return clips.first.flatMap { thumbs[$0.url] }
    }
    var recordingSince: Date? { if case .recording(let d) = phase { return d }; return nil }

    let remoteToken: String
    let remotePort: UInt16 = 5398
    private var remote: RemoteServer?
    private var timer: Timer?
    private var recUser = 0
    private var sysUser = 0
    private var sysBefore: String?
    private var recStartMs: Int64 = 0
    private var recSettings = RecordSettings()
    let livePreview = LivePreview()
    let castPort: UInt16 = 4445
    private var castReceiver: CastReceiver?
    private var castUser = 0
    private var castSent: CastConfig?
    private var castUpdate: Task<Void, Never>?
    /// The cast service only writes sound into a recording while a cast layer is ACTIVE (StreamingManager drops
    /// audio samples for inactive layers, and AppAudioCapture starts only in startReceivingFrames — 12-02 night,
    /// capture-internals "Recording audio"). So a recording without the preview opens a small background cast
    /// first (`castForAudio`) and closes it afterwards.
    private var castForAudio = false
    var castConfig: CastConfig {
        var c = CastConfig(record: settings, cast: castSettings)
        if castForAudio {
            c.scale = min(c.scale, 960 / Double(max(c.layer.w, c.layer.h)))
            c.bitrateMbps = min(c.bitrateMbps, 4)
        }
        return c
    }

    var device: Device? { devices.first { $0.id == selectedID && $0.isReady } }
    var headset: Headset? { device.map { Headset(adb: adb, device: $0) } }
    var adbMissing: Bool { adb.path == nil }

    var remoteURL: String {
        "http://\(Shell.lanIP() ?? "localhost"):\(remotePort)/?t=\(remoteToken)"
    }

    init() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: "settings"), let s = try? JSONDecoder().decode(RecordSettings.self, from: data) {
            settings = s
        } else {
            settings = RecordSettings()
        }
        sysSettings = d.data(forKey: "sysSettings").flatMap { try? JSONDecoder().decode(SystemRecSettings.self, from: $0) } ?? SystemRecSettings()
        if let data = d.data(forKey: "castSettings"), let c = try? JSONDecoder().decode(CastSettings.self, from: data) {
            castSettings = c
        } else {
            castSettings = CastSettings()
        }
        if let t = d.string(forKey: "remoteToken") { remoteToken = t } else {
            let t = String((0..<6).map { _ in "abcdefghjkmnpqrstuvwxyz23456789".randomElement()! })
            d.set(t, forKey: "remoteToken"); remoteToken = t
        }
        adb.onCommand = { [weak self] c in Task { @MainActor in self?.log(c) } }
        // `open … --args -qsSection library` opens a given page (used for screenshots / demos)
        if let s = d.string(forKey: "qsSection").flatMap(NavSection.init(rawValue:)) { section = s }
        refreshLibrary()
        let server = RemoteServer(port: remotePort, token: remoteToken, model: self)
        do { try server.start(); remote = server } catch { log(tr("遥控页启动失败：\(error)")) }
        Task { await refreshDevices() }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.shutdown() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refreshDevices() }
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: "settings") }
        if let data = try? JSONEncoder().encode(castSettings) { UserDefaults.standard.set(data, forKey: "castSettings") }
        if let data = try? JSONEncoder().encode(sysSettings) { UserDefaults.standard.set(data, forKey: "sysSettings") }
    }

    func log(_ s: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        commandLog.append("[\(f.string(from: Date()))] \(s)")
        if commandLog.count > 300 { commandLog.removeFirst(commandLog.count - 300) }
    }

    // MARK: devices

    func refreshDevices() async {
        guard !adbMissing else { message = tr("没找到 adb：装 Android platform-tools（brew install android-platform-tools）"); return }
        let list = await adb.devices()
        let changed = list != devices
        devices = list
        if cast.isOn, device == nil { endCast(tr("头显断开了，投屏已停止")) }
        if device == nil, let first = list.first(where: { $0.isReady }) {
            selectedID = first.id
            await refreshInfo()
        } else if changed {
            await refreshInfo()
        }
    }

    func refreshInfo() async {
        guard let h = headset else { info = nil; return }
        info = await h.info()
        sysConfig = await h.systemRecorderConfig()
    }

    func select(_ id: String?) {
        selectedID = id
        Task { await refreshInfo() }
    }

    func goWireless() async {
        guard let h = headset else { return }
        message = tr("正在切到无线…")
        let r = await h.goWireless()
        message = r.ok ? r.msg + tr("，现在可以拔掉 USB 线") : tr("无线连接失败：\(r.msg)")
        await refreshDevices()
        if r.ok, let w = devices.first(where: { $0.isWireless && $0.isReady }) { select(w.id) }
    }

    func connect() async {
        let host = connectHost.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty else { return }
        let r = await adb.run(port: 5037, ["connect", host.contains(":") ? host : host + ":5555"], timeout: 10)
        message = r.out
        await refreshDevices()
    }

    func scanNearby() async {
        scanning = true
        defer { scanning = false }
        let r = await adb.run(port: 5037, ["mdns", "services"], timeout: 10)
        nearby = r.out.split(separator: "\n").compactMap { line in
            let p = line.split(whereSeparator: { $0 == "\t" || $0 == " " }).map(String.init)
            guard p.count >= 3, p[1].hasPrefix("_adb") else { return nil }
            return NearbyService(name: p[0], type: p[1], host: p[2])
        }
        if nearby.isEmpty { message = tr("附近没发现开着无线调试的头显（头显：设置 → 系统 → 开发者 → 无线调试）") }
    }

    func connect(to host: String) async {
        connectHost = host
        await connect()
    }

    func pair() async {
        let r = await adb.run(port: 5037, ["pair", pairHost.trimmingCharacters(in: .whitespaces), pairCode.trimmingCharacters(in: .whitespaces)], timeout: 20)
        message = r.out.contains("Successfully") ? tr("配对成功，再用“连接”填头显无线调试页上的 IP:端口") : tr("配对失败：\(r.out)")
    }

    func setKeepAwake(_ on: Bool) async {
        keepAwake = on
        guard let h = headset else { return }
        _ = await h.keepAwake(on)
        message = on ? tr("头显保持常亮（摘下也不熄屏）") : tr("已恢复正常休眠")
    }

    /// Opens the remote page in the headset's browser (VIEW intent for the current user).
    func openRemoteInHeadset() async {
        guard let h = headset else { return }
        let u = await h.currentUser()
        let r = await adb.shell(h.device, "am start --user \(u) -a android.intent.action.VIEW -d '\(remoteURL)'")
        message = r.ok ? tr("已在头显浏览器里打开遥控页") : tr("打开失败：\(r.out)")
    }

    // MARK: save folder

    func chooseSaveFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.allowsMultipleSelection = false
        p.prompt = tr("存到这里")
        p.message = tr("选一个文件夹，以后的录像都保存到这里（已有的录像不会被移动）")
        p.directoryURL = Library.folder
        guard p.runModal() == .OK, let u = p.url else { return }
        guard FileManager.default.isWritableFile(atPath: u.path) else { message = tr("这个文件夹不能写入，换一个"); return }
        UserDefaults.standard.set(u.path, forKey: Library.folderKey)
        folderChanged()
    }

    func resetSaveFolder() {
        UserDefaults.standard.removeObject(forKey: Library.folderKey)
        folderChanged()
    }

    private func folderChanged() {
        folderPath = Library.displayPath
        lastClip = nil
        refreshLibrary()
        message = tr("录像保存到 \(folderPath)（原来的录像还在原文件夹）")
    }

    // MARK: system recorder (MetaCam)

    /// write the chosen settings to the headset (also used by Meta button + trigger recordings)
    func applySystemSettings() async {
        guard let h = headset else { return }
        _ = await h.configureSystemRecorder(sysSettings)
        sysConfig = await h.systemRecorderConfig()
        message = tr("系统录屏设为 \(sysSettings.preset.label)，Meta 键 + 扳机录的也按这个；头显重启后会复位")
    }

    func resetSystemRecorder() async {
        guard let h = headset else { return }
        _ = await h.resetSystemRecorder()
        sysConfig = await h.systemRecorderConfig()
        message = tr("系统录屏恢复默认")
    }

    func toggleSystemRecording() async { sysPhase.isRecording ? await stopSystemRecording() : await startSystemRecording() }

    func startSystemRecording() async {
        guard sysPhase == .idle, let h = headset else { return }
        guard phase == .idle, !cast.isOn else { message = tr("系统录屏和内录 / 投屏抢同一个编码器，先停掉它们"); return }
        sysPhase = .starting
        if keepAwake { _ = await h.keepAwake(true) }
        sysUser = await h.currentUser()
        sysBefore = await h.newestSystemRecording(user: sysUser)?.id
        let r = await h.startSystemRecording(sysSettings, user: sysUser)
        sysConfig = await h.systemRecorderConfig()
        guard r.ok, !r.out.contains("Error") else { sysPhase = .idle; message = tr("系统录屏没开起来：\(r.out.suffix(200))"); return }
        if r.out.contains("MVHEVC") {
            _ = await h.stopSystemRecording(user: sysUser)
            sysPhase = .idle
            message = tr("系统录屏被切到了“空间视频”相机，这样录不出文件。请在头显里打开相机菜单选回普通录屏，或重启头显，再试")
            return
        }
        sysPhase = .recording(since: Date())
        message = tr("系统录屏中：\(sysSettings.preset.label)（HEVC，标准取景）")
    }

    func stopSystemRecording() async {
        guard sysPhase.isRecording, let h = headset else { return }
        sysPhase = .finishing
        message = tr("系统录屏已停止，等头显写完文件…")
        _ = await h.stopSystemRecording(user: sysUser)
        var lastSize: Int64 = -1
        for attempt in 0..<30 {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let v = await h.newestSystemRecording(user: sysUser), v.id != sysBefore else {
                message = tr("等头显把系统录屏登记好…（\(attempt + 1)）"); continue
            }
            if v.size != lastSize { lastSize = v.size; continue }
            message = tr("正在拉回 Mac（\(v.size / 1_000_000) MB）…")
            let dest = Library.folder.appendingPathComponent("system-" + v.name)
            _ = await h.pull(v, user: sysUser, to: dest)
            if let i = await Library.info(dest) {
                Library.markSource(dest, v.name)
                message = tr("已保存 \(dest.lastPathComponent)：\(i.summary)"); lastClip = dest
                sysPhase = .idle; refreshLibrary(); return
            }
            try? FileManager.default.removeItem(at: dest)
        }
        sysPhase = .idle
        message = tr("系统录屏停了，但文件没拉成功（在头显 Oculus/VideoShots 里）。可以点“导入最新的系统录屏”")
    }

    // MARK: recording

    func setAspect(_ a: Aspect) {
        guard !phase.isRecording, !phase.isBusy else { return }
        var s = settings
        s.aspect = a
        s.tierIndex = s.defaultTierIndex
        settings = s
    }

    /// 标准 ↔ 超广角: the tier list changes (ultra tiers = square request sizes), start from its default.
    func setFraming(_ f: Framing) {
        guard !phase.isRecording, !phase.isBusy, settings.framing != f else { return }
        var s = settings
        s.framing = f
        s.tierIndex = s.defaultTierIndex
        settings = s
    }

    func setEyeSide(_ e: EyeSide) {
        guard !phase.isRecording, !phase.isBusy else { return }
        settings.eyeSide = e
    }

    /// Flat ↔ 3D (both eyes side by side). The tier list changes, so start from its default tier.
    func setStereo(_ on: Bool) {
        guard !phase.isRecording, !phase.isBusy, settings.stereo != on else { return }
        var s = settings
        s.stereo = on
        s.tierIndex = s.defaultTierIndex
        settings = s
    }

    func startRecording() async {
        guard phase == .idle, let h = headset else { message = headset == nil ? tr("头显没连上") : message; return }
        guard sysPhase == .idle else { message = tr("系统录屏正在录，先停掉它"); return }
        phase = .starting
        message = tr("正在开始…")
        if keepAwake { _ = await h.keepAwake(true) }
        recUser = await h.currentUser()
        recSettings = settings
        // no preview running → background cast so the recording gets the headset's sound
        if !cast.isOn || castUser != recUser {
            if cast.isOn { await stopCast() }
            castForAudio = true
            message = tr("正在准备声音…")
            await startCast(forRecording: true)
            for _ in 0..<40 where cast != .live { try? await Task.sleep(nanoseconds: 200_000_000) }
            if cast != .live { log("background cast for audio didn't connect; recording without it") }
            message = tr("正在开始…")
        }
        let live = cast.isOn && castUser == recUser
        if live, castSent != castConfig { await pushCastConfig() }   // layer must be the recording size
        let r = await h.startCastRecording(settings, user: recUser, recast: live ? castConfig : nil)
        if r.ok {
            recStartMs = r.startMs
            phase = .recording(since: Date())
            message = tr("录制中：\(settings.summary)")
            recordingSerial += 1
            let serial = recordingSerial, minutes = autoStopMinutes
            if minutes > 0 {
                Task {
                    try? await Task.sleep(nanoseconds: UInt64(minutes) * 60_000_000_000)
                    if self.phase.isRecording && self.recordingSerial == serial { await self.stopRecording() }
                }
            }
        } else {
            phase = .idle
            message = tr("开始失败：\(r.out.suffix(200))")
            await endAudioCast()
        }
    }

    /// close the background cast a recording opened for its sound (the user's own preview stays on)
    private func endAudioCast() async {
        guard castForAudio else { return }
        castForAudio = false
        let keep = message   // keep "已保存 …", not "投屏已停止"
        if cast.isOn { await stopCast() } else { castSent = nil }
        message = keep
    }

    func stopRecording() async {
        guard phase.isRecording, let h = headset else { return }
        phase = .finishing
        message = tr("已停止，正在等头显写完文件…")
        // the background cast stays until the file is pulled: tearing the streamer down right after
        // STOP_RECORDING could cut the file short
        _ = await h.stopCastRecording(user: recUser, keepRefresh: cast.isOn && castConfig.fps > 90)
        let s = recSettings
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
        // 3D files end in "_LR" (left | right side by side): the tag Skybox / DeoVR / most VR players use to switch to 3D
        let stamp = "quest-\(f.string(from: Date()))-\(s.aspect.fileTag)-\(s.size.w)x\(s.size.h)-\(s.fps)fps"
            + (s.isUltra ? "-uw" : "") + (!s.stereo && s.eyeSide == .left ? "-L" : "")
            + (s.stereo ? "-3D_LR" : "")
        let dest = Library.folder.appendingPathComponent(stamp + ".mp4")
        var info: ClipInfo?
        var lastSize: Int64 = -1
        for attempt in 0..<20 {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard let v = await h.newestCastVideo(user: recUser, sinceMs: recStartMs) else {
                message = tr("等头显把文件登记好…（\(attempt + 1)）"); continue
            }
            // wait until the file stops growing, then pull and check it is a complete MP4
            if v.size != lastSize { lastSize = v.size; continue }
            message = tr("正在拉回 Mac（\(v.size / 1_000_000) MB）…")
            _ = await h.pull(v, user: recUser, to: dest)
            info = await Library.info(dest)
            if info != nil { Library.markSource(dest, v.name); break }
        }
        guard let final = info else {
            phase = .idle
            message = tr("停止了，但文件没拉成功（头显 Documents/ 里应该还在）。下次开始会先重启头显的录制服务")
            await h.markCastServiceStale()
            try? FileManager.default.removeItem(at: dest)
            await endAudioCast()
            refreshLibrary(); return
        }
        let out = dest
        let asked = s.size
        // the headset's crop rounds on its own (±1–2 px)
        let tol = s.isUltra ? 4 : 0
        let mismatch = abs(final.width - asked.w) > tol || abs(final.height - asked.h) > tol
        message = tr("已保存 \(out.lastPathComponent)：\(final.summary)") + (mismatch ? tr("（请求的是 \(asked.label)，头显实际给了 \(final.width)×\(final.height)）") : "")
        lastClip = out
        await endAudioCast()
        phase = .idle
        refreshLibrary()
    }

    func pullLatest(system: Bool) async {
        guard phase == .idle, let h = headset else { return }
        phase = .finishing
        let user = await h.currentUser()
        let v = system ? await h.newestSystemRecording(user: user) : await h.newestCastVideo(user: user, sinceMs: 0)
        guard let v else { phase = .idle; message = system ? tr("头显里没找到系统录屏（Oculus/VideoShots）") : tr("头显里没找到内录文件"); return }
        message = tr("正在拉回 \(v.name)…")
        let dest = Library.folder.appendingPathComponent((system ? "system-" : "") + v.name)
        _ = await h.pull(v, user: user, to: dest)
        if let i = await Library.info(dest) { Library.markSource(dest, v.name); message = tr("已保存 \(dest.lastPathComponent)：\(i.summary)"); lastClip = dest }
        else { message = tr("拉取失败或文件不完整"); try? FileManager.default.removeItem(at: dest) }
        phase = .idle
        refreshLibrary()
    }

    // MARK: live cast (preview)

    func toggleCast() async { cast.isOn ? await stopCast() : await startCast() }

    /// `forRecording`: the background cast startRecording opens for the sound (phase is already .starting)
    func startCast(forRecording: Bool = false) async {
        guard !cast.isOn, let h = headset else { return }
        guard phase == .idle || forRecording else { message = tr("录制中不能开始投屏（会打断录制），先停止录制"); return }
        if castReceiver == nil {
            let r = CastReceiver(port: castPort, preview: livePreview)
            r.onEvent = { [weak self] e in self?.castEvent(e) }
            do { try r.start(); castReceiver = r } catch { cast = .failed(tr("端口 \(castPort) 打不开：\(error)")); return }
        }
        cast = .starting
        watchCastConnect(seconds: 10)   // before the ~3 s restart, so an older timer can't fire meanwhile
        castStats = nil
        message = tr("正在开始投屏…")
        if keepAwake { _ = await h.keepAwake(true) }
        castUser = await h.currentUser()
        let c = castConfig
        let r = await h.startCasting(c, settings: settings, user: castUser, port: castPort)
        guard r.ok, r.out.contains("Broadcast completed") else {
            cast = .failed(tr("投屏没开起来：\(r.out.suffix(160))")); message = tr("投屏失败"); return
        }
        castSent = c
    }

    /// the headset connects within ~1 s; if nothing arrives, say so. Only the newest start counts
    /// (an older start's timer must not fail a restarted cast).
    private func watchCastConnect(seconds: UInt64) {
        castGen += 1
        let gen = castGen
        Task {
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            if self.castGen == gen, self.cast == .starting { self.castStats = nil; self.cast = .failed(tr("头显没连过来（adb reverse tcp:\(self.castPort) 是否成功？）")) }
        }
    }
    private var castGen = 0

    func stopCast() async {
        guard cast.isOn else { return }
        let h = headset
        endCast(tr("投屏已停止"))
        if let h { await h.stopCasting(user: castUser, port: castPort) }
    }

    private func endCast(_ msg: String) {
        cast = .off; castStats = nil; castSent = nil
        livePreview.clear()
        message = msg
    }

    private func castEvent(_ e: CastReceiver.Event) {
        switch e {
        case .connected: if cast == .starting || cast.isOn { cast = .live; message = tr("投屏中：\(castConfig.streamLabel) 预览") }
        case .layer: break
        case .stats(let s): if cast.isOn { castStats = s }
        case .ended:
            // a recording that had to restart the service re-casts and reconnects; anything else is a real stop
            guard cast == .live, !phase.isBusy else { return }
            cast = .starting
            castGen += 1
            let gen = castGen
            Task {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if self.castGen == gen, self.cast == .starting { await self.stopCast(); self.message = tr("头显那边停止了投屏") }
            }
        case .recordingSaved: break
        case .error(let m): cast = .failed(m)
        }
    }

    /// Aspect / resolution / fps / preview quality changed while casting → re-send the config (debounced).
    private func castFollowSettings() {
        guard cast.isOn, phase == .idle else { return }
        castUpdate?.cancel()
        castUpdate = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await self.pushCastConfig()
        }
    }

    private func pushCastConfig() async {
        guard let h = headset, cast.isOn else { return }
        let c = castConfig
        guard c != castSent else { return }
        // fov / crop / eye are read when the service starts → restart the cast (the receiver takes the reconnect)
        if let old = castSent, old.fov != c.fov || old.crop != c.crop || old.eye != c.eye {
            castSent = c
            cast = .starting   // the old connection's end must not count as "the headset stopped"
            watchCastConnect(seconds: 12)   // bump the generation BEFORE the restart: the start timer may still be pending
            let r = await h.startCasting(c, settings: settings, user: castUser, port: castPort)
            message = r.ok ? tr("投屏中：\(c.streamLabel) 预览") : tr("投屏没开起来：\(r.out.suffix(160))")
            return
        }
        let same = castSent.map { $0.layer.w == c.layer.w && $0.layer.h == c.layer.h } ?? false
        _ = await h.updateCasting(c, settings: settings, user: castUser, sameSize: same)
        castSent = c
        message = tr("投屏中：\(c.streamLabel) 预览")
    }

    /// best effort when the app quits: don't leave the headset casting into nothing
    func shutdown() {
        guard cast.isOn, let d = device, let path = adb.path else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["-P", String(d.port), "-s", d.serial, "shell", "am broadcast --user \(castUser) -a \(Headset.castPkg).STOP_CASTING; true"]
        try? p.run(); p.waitUntilExit()
        let r = Process(); r.executableURL = p.executableURL
        r.arguments = ["-P", String(d.port), "-s", d.serial, "reverse", "--remove", "tcp:\(castPort)"]
        try? r.run(); r.waitUntilExit()
    }

    // MARK: library

    func refreshLibrary() {
        clips = Library.list()
        for c in clips where clipInfo[c.url] == nil || thumbs[c.url] == nil {
            Task {
                if let i = await Library.info(c.url) { clipInfo[c.url] = i }
                if let t = await Library.thumbnail(c.url) { thumbs[c.url] = t }
            }
        }
    }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    func trash(_ url: URL) {
        try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        refreshLibrary()
    }

    // MARK: remote page JSON

    func statusJSON() -> [String: Any] {
        var since: Double?
        if case .recording(let d) = phase { since = d.timeIntervalSince1970 }
        return [
            "recording": phase.isRecording, "busy": phase.isBusy, "since": since as Any, "msg": message,
            "connected": device != nil, "device": device?.label ?? "",
            "battery": info?.battery as Any,
            "casting": cast.isOn, "castLive": cast == .live, "castState": String(describing: cast),
            "castStats": castStats.map { ["w": $0.width, "h": $0.height, "fps": $0.fps, "mbps": $0.mbps] } as Any,
            "sysRecording": sysPhase.isRecording, "sysBusy": sysPhase.isBusy, "sysConfig": sysConfig as Any,
            "aspect": settings.aspect.rawValue, "framing": settings.framing.rawValue, "eye": settings.eyeSide.rawValue, "stereo": settings.stereo, "summary": settings.summary,
            "aspects": Aspect.allCases.map { ["id": $0.rawValue, "label": $0.label] },
            "files": clips.prefix(24).map { c -> [String: Any] in
                ["name": c.name, "mb": c.mb, "info": clipInfo[c.url]?.summary ?? ""]
            },
        ]
    }

    func remoteSet(aspect: String?, framing: String?, eye: String? = nil, tier: String? = nil, fps: String? = nil, bitrate: String? = nil, stereo: String? = nil,
                   preview: String? = nil, previewBitrate: String? = nil, sysPreset: String? = nil, sysBitrate: String? = nil) {
        // live-cast preview settings work any time (they never touch the recording)
        if let q = preview.flatMap(PreviewQuality.init(rawValue:)) { castSettings.quality = q }
        if let b = previewBitrate.flatMap(Int.init), CastSettings.bitrateOptions.contains(b) { castSettings.bitrateMbps = b }
        if let p = sysPreset, SystemRecPreset.all.contains(where: { $0.id == p }) { sysSettings.presetID = p }
        if let b = sysBitrate.flatMap(Int.init), SystemRecSettings.bitrateOptions.contains(b) { sysSettings.bitrateMbps = b }
        guard phase == .idle else { return }
        if let a = aspect.flatMap(Aspect.init(rawValue:)) { setAspect(a) }
        if let s = stereo { setStereo(s == "1" || s == "true") }
        if let f = framing.flatMap(Framing.init(rawValue:)) { setFraming(f) }
        if let e = eye.flatMap(EyeSide.init(rawValue:)) { setEyeSide(e) }
        if let t = tier.flatMap(Int.init), settings.tiers.indices.contains(t) { settings.tierIndex = t }
        if let f = fps.flatMap(Int.init), RecordSettings.fpsOptions.contains(f) { settings.fps = f }
        if let b = bitrate.flatMap(Int.init), RecordSettings.bitrateOptions.contains(b) { settings.bitrateMbps = b }
    }
}
