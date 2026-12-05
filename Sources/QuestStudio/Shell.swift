import Foundation
import Darwin

struct ShellResult {
    let code: Int32
    let out: String
    var ok: Bool { code == 0 }
}

/// Runs an external program (adb) without a shell. stdout can go straight to a file
/// (used for `adb exec-out content read`, which streams a whole video).
/// Lets a caller stop a running command (the pull window's 停止).
final class ShellCancel: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private(set) var cancelled = false
    func attach(_ p: Process) { lock.lock(); process = p; let c = cancelled; lock.unlock(); if c { p.terminate() } }
    func cancel() { lock.lock(); cancelled = true; let p = process; lock.unlock(); if p?.isRunning == true { p?.terminate() } }
}

enum Shell {
    static func run(_ exe: String, _ args: [String], timeout: TimeInterval = 60, stdoutFile: URL? = nil, cancel: ShellCancel? = nil) async -> ShellResult {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: exe)
                p.arguments = args
                let outPipe = Pipe(), errPipe = Pipe()
                var fileHandle: FileHandle?
                if let f = stdoutFile {
                    FileManager.default.createFile(atPath: f.path, contents: nil)
                    fileHandle = try? FileHandle(forWritingTo: f)
                    p.standardOutput = fileHandle
                } else {
                    p.standardOutput = outPipe
                }
                p.standardError = errPipe
                p.standardInput = FileHandle.nullDevice
                do { try p.run(); cancel?.attach(p) } catch {
                    cont.resume(returning: ShellResult(code: -1, out: "\(error.localizedDescription)"))
                    return
                }
                let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
                var errData = Data()
                let g = DispatchGroup()
                g.enter()
                DispatchQueue.global().async { errData = errPipe.fileHandleForReading.readDataToEndOfFile(); g.leave() }
                let outData = stdoutFile == nil ? outPipe.fileHandleForReading.readDataToEndOfFile() : Data()
                g.wait()
                p.waitUntilExit()
                killer.cancel()
                try? fileHandle?.close()
                let text = (String(decoding: outData, as: UTF8.self) + String(decoding: errData, as: UTF8.self))
                    .replacingOccurrences(of: "\r", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                cont.resume(returning: ShellResult(code: p.terminationStatus, out: text))
            }
        }
    }

    static func firstExisting(_ paths: [String]) -> String? {
        paths.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// true if something on 127.0.0.1 accepts TCP on this port (used to avoid spawning an adb server on 5038).
    static func isListening(_ port: UInt16) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let r = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        return r == 0
    }

    /// Mac's LAN IPv4 (en0/en1…), for the remote-page URL.
    static func lanIP() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var best: String?
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = ptr.pointee
            guard let sa = ifa.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: ifa.ifa_name)
            guard name.hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            let ip = String(cString: host)
            if ip.hasPrefix("169.254") { continue }
            if best == nil || name == "en0" { best = ip }
        }
        return best
    }
}
