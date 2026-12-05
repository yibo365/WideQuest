import Foundation
import AVFoundation
import AppKit

struct ClipInfo: Hashable {
    let width: Int
    let height: Int
    let fps: Double
    let duration: Double
    let mbps: Double
    var summary: String { String(format: tr("%d×%d · %.0f fps · %.0f 秒 · %.0f Mbps"), width, height, fps, duration, mbps) }
}

struct Clip: Identifiable, Hashable {
    var id: URL { url }
    let url: URL
    let modified: Date
    let bytes: Int64
    /// headset file it was pulled from (xattr, set when pulled) — survives renames
    var source: String? = nil
    /// the file's name before the user renamed it (xattr)
    var original: String? = nil
    var name: String { url.lastPathComponent }
    var mb: Int { Int(Double(bytes) / 1e6) }
    /// the name the app gave it: tags like _LR / -uw / system- are read from this, so a rename keeps the kind
    var kindName: String { original ?? name }
    /// the user typed this name (not one of the app's quest-… / system-… / Casting_Video_… names)
    var isCustomName: Bool { !Library.isAutoName(name) }
    var stem: String { url.deletingPathExtension().lastPathComponent }
}

enum Library {
    static let folderKey = "saveFolder"

    /// ~/Movies/WideQuest; installs from before the rename keep using ~/Movies/Quest Studio if it exists.
    static var defaultFolder: URL {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]
        let old = movies.appendingPathComponent("Quest Studio", isDirectory: true)
        return FileManager.default.fileExists(atPath: old.path) ? old : movies.appendingPathComponent("WideQuest", isDirectory: true)
    }

    /// The user's chosen folder (UserDefaults `saveFolder`), if it still exists. A missing one (external drive
    /// unplugged) falls back to the default instead of being re-created somewhere under /Volumes.
    static var customFolder: URL? {
        guard let p = UserDefaults.standard.string(forKey: folderKey), !p.isEmpty else { return nil }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: p, isDirectory: &isDir) && isDir.boolValue ? URL(fileURLWithPath: p, isDirectory: true) : nil
    }

    static var folder: URL {
        if let c = customFolder { return c }
        let u = defaultFolder
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// "~/Movies/WideQuest" style path for labels
    static var displayPath: String { (folder.path as NSString).abbreviatingWithTildeInPath }

    /// true when a folder was chosen but is gone right now (we're saving to the default instead)
    static var customFolderMissing: Bool {
        (UserDefaults.standard.string(forKey: folderKey).map { !$0.isEmpty } ?? false) && customFolder == nil
    }

    // MARK: extended attributes (kept by Finder renames / moves)

    static let sourceKey = "com.widequest.source", originalKey = "com.widequest.original"

    static func xattr(_ url: URL, _ key: String) -> String? {
        url.withUnsafeFileSystemRepresentation { p -> String? in
            guard let p else { return nil }
            let n = getxattr(p, key, nil, 0, 0, 0)
            guard n > 0 else { return nil }
            var buf = [UInt8](repeating: 0, count: n)
            guard getxattr(p, key, &buf, n, 0, 0) == n else { return nil }
            return String(decoding: buf, as: UTF8.self)
        }
    }

    static func setXattr(_ url: URL, _ key: String, _ value: String) {
        let d = Array(value.utf8)
        url.withUnsafeFileSystemRepresentation { p in if let p { _ = setxattr(p, key, d, d.count, 0, 0) } }
    }

    /// remember which headset file this is, so the pull window can mark it 已下载 even after a rename
    static func markSource(_ url: URL, _ remoteName: String) { setXattr(url, sourceKey, remoteName) }

    static func isAutoName(_ n: String) -> Bool { n.hasPrefix("quest-") || n.hasPrefix("system-") || n.hasPrefix("Casting_Video_") }

    /// Rename on the Mac only (the headset copy keeps its name). Keeps the extension; returns the new URL.
    static func rename(_ url: URL, to newStem: String) throws -> URL {
        let clean = newStem.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.hasPrefix(".") else { throw RenameError.empty }
        let dest = url.deletingLastPathComponent().appendingPathComponent(clean).appendingPathExtension(url.pathExtension)
        if dest == url { return url }
        // case-only change (a.mp4 → A.mp4) is the same file on APFS: allowed
        if FileManager.default.fileExists(atPath: dest.path), dest.path.lowercased() != url.path.lowercased() { throw RenameError.exists }
        if xattr(url, originalKey) == nil { setXattr(url, originalKey, url.lastPathComponent) }
        try FileManager.default.moveItem(at: url, to: dest)
        return dest
    }

    enum RenameError: LocalizedError {
        case empty, exists
        var errorDescription: String? { self == .empty ? tr("名字不能为空") : tr("已经有同名的文件了") }
    }

    static func list() -> [Clip] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        return items.filter { ["mp4", "mov"].contains($0.pathExtension.lowercased()) }.compactMap { u in
            let v = try? u.resourceValues(forKeys: Set(keys))
            return Clip(url: u, modified: v?.contentModificationDate ?? .distantPast, bytes: Int64(v?.fileSize ?? 0),
                        source: xattr(u, sourceKey), original: xattr(u, originalKey))
        }.sorted { $0.modified > $1.modified }
    }

    /// nil = not a playable video (e.g. a recording whose moov atom was never written)
    static func info(_ url: URL) async -> ClipInfo? {
        let a = AVURLAsset(url: url)
        guard let d = try? await a.load(.duration), d.seconds.isFinite, d.seconds > 0,
              let t = try? await a.loadTracks(withMediaType: .video).first,
              let (size, fps, xf) = try? await t.load(.naturalSize, .nominalFrameRate, .preferredTransform) else { return nil }
        let s = size.applying(xf)
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ClipInfo(width: Int(abs(s.width)), height: Int(abs(s.height)), fps: Double(fps), duration: d.seconds,
                        mbps: Double(bytes) * 8 / d.seconds / 1e6)
    }

    static func thumbnail(_ url: URL) async -> NSImage? {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 480, height: 480)
        guard let (cg, _) = try? await g.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)) else { return nil }
        return NSImage(cgImage: cg, size: .zero)
    }

}
