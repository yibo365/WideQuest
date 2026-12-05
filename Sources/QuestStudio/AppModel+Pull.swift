import Foundation

struct PullProgress: Equatable {
    var index: Int          // 1-based
    var count: Int
    var name: String
    var done: Int64
    var total: Int64
    var mbps: Double
}

enum PullOutcome: Equatable {
    case pulling, saved(URL), broken(URL), failed(String), cancelled
}

/// pull window: list everything on the headset, pull the ones the user ticks, mark what's already here
extension AppModel {
    static let repairFolderName = "待修复"
    var repairFolder: URL { Library.folder.appendingPathComponent(Self.repairFolderName, isDirectory: true) }

    func openPullSheet() {
        showPullSheet = true
        Task { await loadRemoteFiles() }
    }

    /// read-only: one MediaStore query, nothing on the headset changes
    func loadRemoteFiles() async {
        guard let h = headset else { remoteError = tr("没连头显"); remoteFiles = []; return }
        remoteLoading = true
        remoteError = nil
        let user = await h.currentUser()
        let list = await h.listRecordings(user: user)
        remoteFiles = list.sorted { ($0.started ?? .distantPast) > ($1.started ?? .distantPast) }
        if list.isEmpty { remoteError = tr("头显里没找到录像（内录 Documents/Casting_Video_*，系统录屏 Oculus/VideoShots）") }
        refreshLibrary()
        refreshRepairSources()
        remoteLoading = false
    }

    func refreshRepairSources() {
        let items = (try? FileManager.default.contentsOfDirectory(at: repairFolder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        repairSources = Set(items.map { Library.xattr($0, Library.sourceKey) ?? $0.lastPathComponent })
    }

    /// the Mac copy of a headset file, if there is one: by the name recorded when it was pulled, by the
    /// app's own names (system-<name> / <name>), or for clips pulled before that was recorded by the exact size
    func localCopy(of v: Headset.RemoteVideo) -> Clip? {
        if let c = clips.first(where: { $0.source == v.name }) { return c }
        if let c = clips.first(where: { $0.kindName == v.name || $0.kindName == "system-" + v.name }) { return c }
        guard v.size > 0 else { return nil }
        return clips.first { $0.source == nil && $0.bytes == v.size }
    }

    /// pulled before but only the unplayable copy in 待修复/
    func inRepair(_ v: Headset.RemoteVideo) -> Bool { repairSources.contains(v.name) }

    func cancelPull() { pullCancel?.cancel() }

    /// pull the chosen files one by one (oldest first), each into a hidden temp file, then rename it in place
    func pullSelected(_ ids: Set<String>) async {
        guard phase == .idle, sysPhase == .idle, let h = headset else {
            message = tr("录制中不能拉取，先停止录制"); return
        }
        let todo = remoteFiles.filter { ids.contains($0.id) }.sorted { ($0.started ?? .distantPast) < ($1.started ?? .distantPast) }
        guard !todo.isEmpty else { return }
        let need = todo.reduce(Int64(0)) { $0 + $1.size }
        if let free = try? Library.folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
           free < need + 2_000_000_000 {
            message = tr("Mac 空间不够：要 \(need / 1_000_000_000) GB，只剩 \(free / 1_000_000_000) GB"); return
        }
        phase = .finishing
        let user = await h.currentUser()
        let cancel = ShellCancel()
        pullCancel = cancel
        var saved = 0, broken = 0, failed = 0
        for (i, v) in todo.enumerated() {
            if cancel.cancelled { pullOutcome[v.id] = .cancelled; continue }
            pullOutcome[v.id] = .pulling
            pullProgress = PullProgress(index: i + 1, count: todo.count, name: v.name, done: 0, total: v.size, mbps: 0)
            message = tr("正在拉取 \(i + 1)/\(todo.count)：\(v.name)")
            let tmp = Library.folder.appendingPathComponent(".wq-pull-\(v.id).mp4")
            let started = Date()
            let watcher = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    let n = Int64((try? tmp.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                    let t = Date().timeIntervalSince(started)
                    self?.pullProgress?.done = n
                    self?.pullProgress?.mbps = t > 0 ? Double(n) / t / 1e6 : 0
                }
            }
            let r = await h.pull(v, user: user, to: tmp, cancel: cancel)
            watcher.cancel()
            if cancel.cancelled { try? FileManager.default.removeItem(at: tmp); pullOutcome[v.id] = .cancelled; continue }
            let got = Int64((try? tmp.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            guard r.ok, got > 0, v.size == 0 || got == v.size else {
                try? FileManager.default.removeItem(at: tmp)
                pullOutcome[v.id] = .failed(tr("只拉到 \(got / 1_000_000) / \(v.size / 1_000_000) MB"))
                failed += 1; continue
            }
            if let info = await Library.info(tmp) {
                let dest = uniqueURL(Library.folder, localName(for: v, info: info))
                do {
                    try FileManager.default.moveItem(at: tmp, to: dest)
                    Library.markSource(dest, v.name)
                    // date it like the recording, not the copy: the library sorts and titles by this date
                    if let d = v.modified ?? v.started {
                        try? FileManager.default.setAttributes([.modificationDate: d, .creationDate: v.started ?? d], ofItemAtPath: dest.path)
                    }
                    pullOutcome[v.id] = .saved(dest); lastClip = dest; saved += 1
                } catch { pullOutcome[v.id] = .failed(error.localizedDescription); failed += 1 }
            } else {
                // no moov (headset crashed / lost power while recording): keep it for repair (docs/recovery.md)
                try? FileManager.default.createDirectory(at: repairFolder, withIntermediateDirectories: true)
                let dest = uniqueURL(repairFolder, v.name)
                try? FileManager.default.moveItem(at: tmp, to: dest)
                Library.markSource(dest, v.name)
                pullOutcome[v.id] = .broken(dest); broken += 1
            }
            refreshLibrary()
        }
        pullProgress = nil
        pullCancel = nil
        phase = .idle
        refreshLibrary()
        refreshRepairSources()
        var parts = [tr("拉回 \(saved) 段")]
        if broken > 0 { parts.append(tr("\(broken) 段文件不完整（录的时候头显断电？），放在 \(Self.repairFolderName) 文件夹")) }
        if failed > 0 { parts.append(tr("\(failed) 段失败")) }
        if cancel.cancelled { parts.append(tr("已停止")) }
        message = parts.joined(separator: "，")
    }

    /// quest-<start time>-<W>x<H>-<fps>fps.mp4 for cast recordings, system-<name> for the system recorder
    private func localName(for v: Headset.RemoteVideo, info: ClipInfo) -> String {
        if v.isSystem { return "system-" + v.name }
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
        let when = v.started.map { f.string(from: $0) } ?? v.name
        return "quest-\(when)-\(info.width)x\(info.height)-\(Int(info.fps.rounded()))fps.mp4"
    }

    private func uniqueURL(_ dir: URL, _ name: String) -> URL {
        var u = dir.appendingPathComponent(name)
        let stem = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: u.path) { u = dir.appendingPathComponent("\(stem)-\(n).\(ext)"); n += 1 }
        return u
    }

    // MARK: rename (Mac copy only)

    /// returns the new URL, or nil (message says why)
    @discardableResult
    func rename(_ url: URL, to name: String) -> URL? {
        do {
            let new = try Library.rename(url, to: name)
            guard new != url else { return url }
            if let i = clipInfo.removeValue(forKey: url) { clipInfo[new] = i }
            if let t = thumbs.removeValue(forKey: url) { thumbs[new] = t }
            if lastClip == url { lastClip = new }
            refreshLibrary()
            message = tr("已改名为 \(new.lastPathComponent)")
            return new
        } catch {
            message = tr("改名失败：\(error.localizedDescription)")
            return nil
        }
    }
}
