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
    var name: String { url.lastPathComponent }
    var mb: Int { Int(Double(bytes) / 1e6) }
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

    static func list() -> [Clip] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        return items.filter { ["mp4", "mov"].contains($0.pathExtension.lowercased()) }.compactMap { u in
            let v = try? u.resourceValues(forKeys: Set(keys))
            return Clip(url: u, modified: v?.contentModificationDate ?? .distantPast, bytes: Int64(v?.fileSize ?? 0))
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
