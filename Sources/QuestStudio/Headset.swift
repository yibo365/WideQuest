import Foundation

/// Everything we ask the Quest to do. Facts behind each command: docs/capture-internals.md.
struct Headset {
    let adb: ADB
    let device: Device

    static let castPkg = "com.oculus.magicislandcastingservice"
    /// capture + stream size caps. Must be ≥ every request (a request above the cap is scaled down, and with the
    /// old 2560 default a 4K request jammed the pipeline until reboot). 8192 = the codec's own limit.
    static let cap = 8192

    /// fps above 90 needs the display at 120 Hz. `debug.oculus.refreshRate` switches it live; clearing the prop
    /// brings back the normal 90 Hz (verified 12-01). We only clear it if we set it (`qsHz` marker).
    static func refreshCmd(fps: Int) -> String {
        fps > 90
            ? "[ \"$(getprop debug.oculus.refreshRate)\" = 120 ] || { setprop debug.oculus.refreshRate 120; setprop debug.oculus.magic.qsHz 1; sleep 1; };"
            : "[ \"$(getprop debug.oculus.magic.qsHz)\" = 1 ] && { setprop debug.oculus.refreshRate ''; setprop debug.oculus.magic.qsHz ''; };"
    }
    static let restoreRefreshCmd = refreshCmd(fps: 0)

    /// 超广角 crop, done by the cast service itself (`debug.oculus.magic.crop*`, fractions of the frame; read when
    /// the service starts; also applied to the recording, verified 12-01: 2160² fov 32 → 1616×1746 file).
    static func cropValues(_ c: UltraWide.Crop) -> [(String, String)] {
        [("cropLeft", c.left), ("cropRight", c.right), ("cropTop", c.top), ("cropBottom", c.bottom)]
            .map { ($0.0, String(format: "%.4f", $0.1)) }
    }
    static func cropSetCmd(_ c: UltraWide.Crop) -> String {
        cropValues(c).map { "setprop debug.oculus.magic.\($0.0) \($0.1);" }.joined(separator: " ")
    }
    /// shell test: true when the props differ from `c`
    static func cropDiffers(_ c: UltraWide.Crop) -> String {
        cropValues(c).map { "[ \"$(getprop debug.oculus.magic.\($0.0))\" != \($0.1) ]" }.joined(separator: " || ")
    }

    struct Info { var user: Int; var battery: Int?; var charging: Bool; var wifiIP: String? }

    func info() async -> Info {
        let r = await adb.shell(device, "am get-current-user; dumpsys battery | grep -E 'level:|AC powered|USB powered'; ip -f inet addr show wlan0 | grep 'inet '", timeout: 10, log: false)
        let lines = r.out.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let user = Int(lines.first ?? "") ?? 0
        let level = lines.first { $0.hasPrefix("level:") }.flatMap { Int($0.dropFirst(6).trimmingCharacters(in: .whitespaces)) }
        let charging = lines.contains { $0.hasSuffix("powered: true") }
        let ip = lines.first { $0.hasPrefix("inet ") }.flatMap { $0.split(separator: " ").dropFirst().first }.map { String($0.split(separator: "/")[0]) }
        return Info(user: user, battery: level, charging: charging, wifiIP: ip)
    }

    func currentUser() async -> Int {
        Int(await adb.shell(device, "am get-current-user", timeout: 10).out.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    // MARK: keep awake

    func keepAwake(_ on: Bool) async -> ShellResult {
        if on {
            return await adb.shell(device, "am broadcast --user 0 -a com.oculus.vrpowermanager.prox_close >/dev/null; svc power stayon true")
        }
        return await adb.shell(device, "svc power stayon false; am broadcast --user 0 -a com.oculus.vrpowermanager.automation_disable >/dev/null")
    }

    // MARK: cast ("内录") recording

    /// Returns the headset clock (ms) at start, used to find the new file afterwards.
    /// `recast`: casting is live. The cast layer must already be the recording size (a recording started
    /// during a cast records at the LAYER size, not its own width/height). If the service has to restart,
    /// casting is started again before the recording (the receiver accepts the reconnect).
    func startCastRecording(_ s: RecordSettings, user: Int, recast: CastConfig? = nil) async -> (ok: Bool, startMs: Int64, out: String) {
        let size = s.request
        // Caps MUST be raised before asking for big sizes: requesting 4K with the default 2560×1440 cap
        // jammed the capture pipeline until reboot (11-30). Caps reset on reboot, so set them every time.
        // The service reads its config at start, hence the force-stop.
        // Fast path: if the caps/bitrate are already what we want and the service is running for this
        // user, skip the force-stop + restart (saves ~2.5 s before recording really starts).
        // BUT the first recording of a service instance fixes size / fps / eye for every later recording of
        // that instance (12-01: asked 1920×1080 after a 3200×1800 one → got 3200×1800). So we remember
        // "<service pid>:<config>" in a debug prop and restart when the same instance recorded something else.
        // While casting the recording follows the cast LAYER instead (changed layer → next recording follows,
        // no restart needed, verified 12-01), so the check is skipped then.
        let br = s.bitrateMbps * 1_000_000
        let cap = Self.cap
        let key = "\(size.w)x\(size.h)@\(s.fps)e\(s.eye)f\(s.fov)\(s.isMax ? "m" : "")"
        // MAX = the service's MAX_CAPTURE encoder preset (≈200 Mbps); NORMAL is the default
        let format = s.isMax ? " --es capture_format MAX" : ""
        let staleCheck = recast == nil ? #"case "$last" in "$cur:"*) [ "$last" != "$cur:\#(key)" ] && stale=1;; esac;"# : ""
        let cmd = """
        \(Self.refreshCmd(fps: s.fps)) date +%s; \
        cur=$(pidof \(Self.castPkg)); last=$(getprop debug.oculus.magic.qsLast); stale=0; \(staleCheck) \
        if [ $stale = 1 ] || [ "$(getprop debug.oculus.magic.maxCaptureWidth)" != \(cap) ] || [ "$(getprop debug.oculus.magic.maxCaptureHeight)" != \(cap) ] \
           || [ "$(getprop debug.oculus.magic.captureBitrate)" != \(br) ] || \(Self.cropDiffers(s.crop)) \
           || ! dumpsys activity service \(Self.castPkg) | grep -q "user=\(user)"; then \
          setprop debug.oculus.magic.maxCaptureWidth \(cap); setprop debug.oculus.magic.maxCaptureHeight \(cap); \
          setprop debug.oculus.magic.captureBitrate \(br); \(Self.cropSetCmd(s.crop)) \
          am force-stop --user all \(Self.castPkg); sleep 1; \
          am start-foreground-service --user \(user) -n \(Self.castPkg)/.CastingService >/dev/null; sleep 1; \
          \(recast.map { "am broadcast --user \(user) -a \(Self.castPkg).START_CASTING \(castExtras($0)) >/dev/null; sleep 1;" } ?? "") \
        fi; \
        am broadcast --user \(user) -a \(Self.castPkg).START_RECORDING --ei width \(size.w) --ei height \(size.h) --ei fps \(s.fps) --ef fov \(s.fov) --ei eye \(s.eye)\(format); \
        setprop debug.oculus.magic.qsLast "$(pidof \(Self.castPkg)):\(key)"
        """
        let r = await adb.shell(device, cmd, timeout: 30)
        let secs = Int64(r.out.split(separator: "\n").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? "") ?? 0
        return (r.ok && r.out.contains("Broadcast completed"), secs * 1000, r.out)
    }

    // MARK: live cast (preview) — see CastReceiver for the wire format

    /// Props the cast path reads live (no restart needed): stream scale + bitrate, plus the stream size caps.
    /// The capture caps/bitrate are set too, so a recording started while casting takes the fast path
    /// (a restart would kill the cast).
    private func castProps(_ c: CastConfig, _ s: RecordSettings) -> String {
        Self.refreshCmd(fps: c.fps) + " " +
        "setprop debug.oculus.magic.maxWidth \(Self.cap); setprop debug.oculus.magic.maxHeight \(Self.cap); " +
        "setprop debug.oculus.magic.maxFps \(max(60, c.fps)); " +   // default 60 caps the stream (and a recording made during the cast)
        "setprop debug.oculus.magic.scalingFactor \(String(format: "%.4f", c.scale)); " +
        "setprop debug.oculus.magic.bitrate \(c.bitrateMbps * 1_000_000); " +
        "setprop debug.oculus.magic.maxCaptureWidth \(Self.cap); setprop debug.oculus.magic.maxCaptureHeight \(Self.cap); " +
        "setprop debug.oculus.magic.captureBitrate \(s.bitrateMbps * 1_000_000); " + Self.cropSetCmd(c.crop) + " true"
    }

    private func castExtras(_ c: CastConfig) -> String {
        "--ei width \(c.layer.w) --ei height \(c.layer.h) --ei fps \(c.fps) --ei eye \(c.eye) --ef fov \(c.fov)" + (c.maxQuality ? " --es capture_format MAX" : "")
    }

    /// Fresh service + START_CASTING. Always restarts the service: if a recording created the streamer
    /// first, START_CASTING would reuse it without connecting. So never call this while recording.
    func startCasting(_ c: CastConfig, settings s: RecordSettings, user: Int, port: UInt16) async -> ShellResult {
        let r = await adb.run(port: device.port, serial: device.serial, ["reverse", "tcp:\(port)", "tcp:\(port)"], timeout: 10)
        guard r.ok else { return r }
        return await adb.shell(device, """
        \(castProps(c, s)); setprop debug.oculus.magic.port \(port); \
        am force-stop --user all \(Self.castPkg); sleep 1; \
        am start-foreground-service --user \(user) -n \(Self.castPkg)/.CastingService >/dev/null; sleep 1; \
        am broadcast --user \(user) -a \(Self.castPkg).START_CASTING \(castExtras(c))
        """, timeout: 30)
    }

    /// New layer size / fps / scale / bitrate while casting. Only a SIZE change builds a new encoder (fresh
    /// SPS + IDR) and re-reads scale/bitrate; an update with the same size is ignored. So when only the
    /// preview quality/bitrate changed, nudge the height by 8 px first (≥0.5 s apart, back-to-back
    /// broadcasts drop the second one). Never while recording: the recording follows the layer size.
    func updateCasting(_ c: CastConfig, settings s: RecordSettings, user: Int, sameSize: Bool) async -> ShellResult {
        var nudge = c; nudge.layer = VideoSize(w: c.layer.w, h: c.layer.h - 8)
        let upd = "am broadcast --user \(user) -a \(Self.castPkg).UPDATE_CASTING_CONFIG"
        let pre = sameSize ? "\(upd) \(castExtras(nudge)) >/dev/null; sleep 0.6; " : ""
        return await adb.shell(device, "\(castProps(c, s)); \(pre)\(upd) \(castExtras(c))", timeout: 15)
    }

    func stopCasting(user: Int, port: UInt16) async {
        _ = await adb.shell(device, "am broadcast --user \(user) -a \(Self.castPkg).STOP_CASTING; \(Self.restoreRefreshCmd) true", timeout: 15)
        _ = await adb.run(port: device.port, serial: device.serial, ["reverse", "--remove", "tcp:\(port)"], timeout: 10)
    }

    /// A recording came back empty (12-01: after vrshell restarted under a running cast service every file had
    /// `_size` NULL until the service was restarted). Poison the qsLast key so the next start restarts the service.
    func markCastServiceStale() async {
        _ = await adb.shell(device, "setprop debug.oculus.magic.qsLast \"$(pidof \(Self.castPkg)):broken\"", timeout: 10)
    }

    /// `keepRefresh`: a cast is still running at 120 fps, leave the display at 120 Hz
    func stopCastRecording(user: Int, keepRefresh: Bool = false) async -> ShellResult {
        await adb.shell(device, "am broadcast --user \(user) -a \(Self.castPkg).STOP_RECORDING" + (keepRefresh ? "" : "; \(Self.restoreRefreshCmd) true"), timeout: 15)
    }

    // MARK: files on the headset (MediaStore works for every user, /storage/emulated/<U> does not)

    struct RemoteVideo: Identifiable, Hashable {
        let id: String; let name: String; let size: Int64; let path: String
        var durationMs: Int64? = nil; var width: Int? = nil; var height: Int? = nil
        var added: Date? = nil; var modified: Date? = nil
        /// Oculus/VideoShots = the headset's own recorder (Meta button + trigger, or 系统录屏 here)
        var isSystem: Bool { path.hasPrefix("Oculus/VideoShots") }
        /// recording start: Casting_Video_<ms>.mp4 carries it, else MediaStore's date_added
        var started: Date? {
            if name.hasPrefix("Casting_Video_"), let ms = Double(name.dropFirst(14).prefix { $0.isNumber }) { return Date(timeIntervalSince1970: ms / 1000) }
            return added
        }
    }

    func listVideos(user: Int, whereClause: String, limit: Int = 10) async -> [RemoteVideo] {
        let cmd = "content query --user \(user) --uri content://media/external/video/media --projection _id:_display_name:_size:relative_path:duration:width:height:date_added:date_modified --where \"\(whereClause)\" --sort 'date_added DESC'"
        let r = await adb.shell(device, cmd, timeout: 20, log: false)
        var out: [RemoteVideo] = []
        for line in r.out.split(separator: "\n") where line.hasPrefix("Row:") {
            func field(_ k: String) -> String? {
                guard let range = line.range(of: " \(k)=") else { return nil }
                let rest = line[range.upperBound...]
                let v = String(rest.split(separator: ",", maxSplits: 1).first ?? "")
                return v == "NULL" ? nil : v
            }
            guard let id = field("_id"), let name = field("_display_name") else { continue }
            func date(_ k: String) -> Date? { field(k).flatMap(Double.init).map { Date(timeIntervalSince1970: $0) } }
            out.append(RemoteVideo(id: id, name: name, size: Int64(field("_size") ?? "") ?? 0, path: field("relative_path") ?? "",
                                   durationMs: field("duration").flatMap { Int64($0) }, width: field("width").flatMap { Int($0) },
                                   height: field("height").flatMap { Int($0) }, added: date("date_added"), modified: date("date_modified")))
            if out.count >= limit { break }
        }
        return out
    }

    /// everything the pull window offers: cast recordings (Documents/Casting_Video_*) + system recordings (Oculus/VideoShots)
    func listRecordings(user: Int) async -> [RemoteVideo] {
        await listVideos(user: user, whereClause: "_display_name LIKE 'Casting_Video%' OR relative_path LIKE 'Oculus/VideoShots%'", limit: 2000)
    }

    /// Newest Casting_Video whose name timestamp is not older than `sinceMs`.
    func newestCastVideo(user: Int, sinceMs: Int64) async -> RemoteVideo? {
        let vids = await listVideos(user: user, whereClause: "_display_name LIKE 'Casting_Video%'")
        return vids.first { v in
            let ms = Int64(v.name.replacingOccurrences(of: "Casting_Video_", with: "").replacingOccurrences(of: ".mp4", with: "")) ?? 0
            return ms >= sinceMs - 5000
        }
    }

    func newestSystemRecording(user: Int) async -> RemoteVideo? {
        await listVideos(user: user, whereClause: "relative_path LIKE 'Oculus/VideoShots%'", limit: 1).first
    }

    /// exec-out (not `shell`): binary-safe; a `shell` pipe stopped at 1.03 of 2.19 GB (12-03). Timeout scales
    /// with size (Wi-Fi can be ~3 MB/s: 4.7 GB ≈ 26 min).
    func pull(_ v: RemoteVideo, user: Int, to dest: URL, cancel: ShellCancel? = nil) async -> ShellResult {
        await adb.run(port: device.port, serial: device.serial,
                      ["exec-out", "content", "read", "--user", String(user), "--uri", "content://media/external/video/media/\(v.id)"],
                      timeout: max(900, Double(v.size) / 1_500_000), stdoutFile: dest, cancel: cancel)
    }

    // MARK: system recorder (MetaCam, Meta button + trigger) — startable from adb once
    // `debug.oculus.command_line_media_capture` is true. A second START starts a NEW file (it doesn't toggle).

    static let metacam = "com.oculus.metacam/.capture.CaptureService"
    static let systemProps = ["capture.width", "capture.height", "capture.fps", "capture.bitrate", "fullRateCapture"]

    private func systemPropsCmd(_ s: SystemRecSettings) -> String {
        let p = s.preset
        return "setprop debug.oculus.command_line_media_capture true; " +
            "setprop debug.oculus.capture.width \(p.w); setprop debug.oculus.capture.height \(p.h); " +
            "setprop debug.oculus.capture.fps \(p.fps); setprop debug.oculus.capture.bitrate \(s.bitrateMbps * 1_000_000); " +
            "setprop debug.oculus.fullRateCapture \(p.fps > 60 ? "1" : "''")"   // >60 fps needs full-rate capture
    }

    /// Only set the props (they also apply to recordings started with the Meta button + trigger).
    func configureSystemRecorder(_ s: SystemRecSettings) async -> ShellResult {
        await adb.shell(device, systemPropsCmd(s))
    }

    func resetSystemRecorder() async -> ShellResult {
        await adb.shell(device, (Self.systemProps.map { "setprop debug.oculus.\($0) ''" } + [Self.restoreRefreshCmd, "true"]).joined(separator: "; "))
    }

    /// Output ends with MetaCam's "encoderSettings: X" line. MVHEVC = it is stuck on the spatial-video camera
    /// (left over from a START_SPATIAL_VIDEO… shortcut; only a reboot or picking the normal view in the headset's
    /// camera menu resets it) and the recording will fail — caller must stop and tell the user.
    func startSystemRecording(_ s: SystemRecSettings, user: Int) async -> ShellResult {
        await adb.shell(device, "\(Self.refreshCmd(fps: s.preset.fps)) \(systemPropsCmd(s)); logcat -c; " +
                        "am start-foreground-service --user \(user) -n \(Self.metacam) -a START_RECORDING_CONTROLLER_SHORTCUT; sleep 1; " +
                        "logcat -d | grep -o 'encoderSettings: [A-Z_]*' | tail -1", timeout: 20)
    }

    func stopSystemRecording(user: Int) async -> ShellResult {
        await adb.shell(device, "am start-foreground-service --user \(user) -n \(Self.metacam) -a STOP_INTERNAL_CAPTURE_TO_DISK; \(Self.restoreRefreshCmd) true", timeout: 20)
    }

    /// "W H fps" the system recorder is set to, or nil when it is on its defaults
    func systemRecorderConfig() async -> String? {
        let r = await adb.shell(device, "echo $(getprop debug.oculus.capture.width) $(getprop debug.oculus.capture.height) $(getprop debug.oculus.capture.fps)", timeout: 10, log: false)
        let parts = r.out.split(separator: " ")
        return parts.count == 3 ? "\(parts[0])×\(parts[1]) @\(parts[2])" : nil
    }

    func dumpCastConfig() async -> String {
        await adb.shell(device, "dumpsys activity service \(Self.castPkg)", timeout: 15).out
    }

    // MARK: wireless

    /// Switch an USB-connected headset to Wi-Fi adb. Tries a plain connect first (adbd may already
    /// listen on 5555) and only restarts adbd in tcpip mode if that fails.
    func goWireless() async -> (ok: Bool, msg: String) {
        let inf = await info()
        guard let ip = inf.wifiIP else { return (false, tr("头显没连 Wi-Fi？读不到 wlan0 的 IP")) }
        let target = "\(ip):5555"
        var r = await adb.run(port: 5037, ["connect", target], timeout: 10)
        if r.out.contains("connected to") { return (true, tr("已无线连接 \(target)")) }
        _ = await adb.run(port: device.port, serial: device.serial, ["tcpip", "5555"], timeout: 15)
        try? await Task.sleep(nanoseconds: 2_500_000_000)
        r = await adb.run(port: 5037, ["connect", target], timeout: 10)
        return (r.out.contains("connected to"), r.out)
    }
}
