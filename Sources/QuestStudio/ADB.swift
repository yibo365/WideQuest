import Foundation

struct Device: Identifiable, Hashable {
    var id: String { "\(port)/\(serial)" }
    let serial: String
    let port: Int          // adb server port that holds this transport (5037 or 5038)
    let state: String      // device / unauthorized / offline
    let model: String
    var isWireless: Bool { serial.contains(":") || serial.hasPrefix("adb-") }
    var isReady: Bool { state == "device" }
    var label: String {
        let m = model.replacingOccurrences(of: "_", with: " ")
        return "\(m.isEmpty ? "设备" : m) · \(isWireless ? "无线 " + serial : "USB") \(port == 5037 ? "" : "(adb :\(port))")"
    }
}

/// Thin wrapper over the adb binary. Every command is reported to `onCommand` so the app can show
/// exactly what it sent to the headset ("under the hood" panel).
final class ADB {
    static let knownPorts: [Int] = [5037, 5038]   // 5038 = Quest助手's own adb server

    let path: String?
    var onCommand: ((String) -> Void)?

    init() {
        let home = NSHomeDirectory()
        var candidates: [String] = []
        if let env = ProcessInfo.processInfo.environment["QS_ADB"] { candidates.append(env) }
        if let res = Bundle.main.resourceURL?.appendingPathComponent("platform-tools/adb").path { candidates.append(res) }
        candidates += ["\(home)/Library/Android/sdk/platform-tools/adb", "/opt/homebrew/bin/adb", "/usr/local/bin/adb"]
        path = Shell.firstExisting(candidates)
    }

    @discardableResult
    func run(port: Int = 5037, serial: String? = nil, _ args: [String], timeout: TimeInterval = 60, stdoutFile: URL? = nil, log: Bool = true, cancel: ShellCancel? = nil) async -> ShellResult {
        guard let path else { return ShellResult(code: -1, out: tr("找不到 adb")) }
        var full = ["-P", String(port)]
        if let serial { full += ["-s", serial] }
        full += args
        if log { onCommand?("adb " + full.map { $0.contains(" ") ? "'\($0)'" : $0 }.joined(separator: " ")) }
        return await Shell.run(path, full, timeout: timeout, stdoutFile: stdoutFile, cancel: cancel)
    }

    @discardableResult
    func shell(_ d: Device, _ cmd: String, timeout: TimeInterval = 60, log: Bool = true) async -> ShellResult {
        await run(port: d.port, serial: d.serial, ["shell", cmd], timeout: timeout, log: log)
    }

    /// List devices on 5037 (always) and 5038 (only if a server is already listening there —
    /// never start our own server on Quest助手's port).
    func devices() async -> [Device] {
        var out: [Device] = []
        var seen = Set<String>()
        for port in Self.knownPorts {
            if port != 5037 && !Shell.isListening(UInt16(port)) { continue }
            let r = await run(port: port, ["devices", "-l"], timeout: 10, log: false)
            guard r.ok else { continue }
            for line in r.out.split(separator: "\n").dropFirst() {
                let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
                guard parts.count >= 2, !seen.contains(parts[0]) else { continue }
                seen.insert(parts[0])
                let model = parts.first { $0.hasPrefix("model:") }.map { String($0.dropFirst(6)) } ?? ""
                out.append(Device(serial: parts[0], port: port, state: parts[1], model: model))
            }
        }
        // USB first: it is the most reliable transport
        return out.sorted { ($0.isWireless ? 1 : 0, $0.port) < ($1.isWireless ? 1 : 0, $1.port) }
    }
}
