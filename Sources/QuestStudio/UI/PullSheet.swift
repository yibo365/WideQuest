import SwiftUI

/// 从头显拉取: every recording on the headset (内录 + 系统录屏), tick some, pull them. Read-only on the
/// headset (one MediaStore query + `content read` per file).
struct PullSheet: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) var dismiss
    @State private var selected: Set<String> = []
    @State private var kind: Kind = .all
    @State private var hideDownloaded = false

    enum Kind: String, CaseIterable, Identifiable {
        case all = "全部", cast = "内录", system = "系统录屏"
        var id: String { rawValue }
    }

    var pulling: Bool { m.pullProgress != nil }

    var shown: [Headset.RemoteVideo] {
        m.remoteFiles.filter { v in
            switch kind { case .all: true; case .cast: !v.isSystem; case .system: v.isSystem }
        }.filter { !hideDownloaded || (m.localCopy(of: $0) == nil && !m.inRepair($0)) }
    }

    var notDownloaded: [Headset.RemoteVideo] { shown.filter { m.localCopy(of: $0) == nil && !m.inRepair($0) } }
    var selectedBytes: Int64 { m.remoteFiles.filter { selected.contains($0.id) }.reduce(0) { $0 + $1.size } }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
            Divider()
            footer
        }
        .frame(minWidth: 640, idealWidth: 720, minHeight: 460, idealHeight: 620)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("从头显拉取")).font(.title2.weight(.semibold))
                Text(tr("只读取，不会改动头显里的文件")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                if m.remoteLoading { ProgressView().controlSize(.small) }
                Button { Task { await m.loadRemoteFiles() } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).help(tr("刷新")).disabled(pulling || m.remoteLoading)
            }
            HStack(spacing: 14) {
                Picker(tr("类型"), selection: $kind) {
                    ForEach(Kind.allCases) { Text(trv($0.rawValue)).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Toggle(tr("隐藏已下载"), isOn: $hideDownloaded)
                Spacer()
                Text(tr("\(shown.count) 段 · 未下载 \(notDownloaded.count)")).foregroundStyle(.secondary).monospacedDigit()
            }
            .font(.callout)
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
    }

    @ViewBuilder private var content: some View {
        if let e = m.remoteError, m.remoteFiles.isEmpty {
            ContentUnavailableView(e, systemImage: "visionpro").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if m.remoteFiles.isEmpty {
            ProgressView(tr("正在读取头显里的录像…")).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(shown) { v in
                        PullRow(v: v, selected: Binding(get: { selected.contains(v.id) },
                                                        set: { on in if on { selected.insert(v.id) } else { selected.remove(v.id) } }),
                                locked: pulling)
                        Divider().padding(.leading, 52)
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if let p = m.pullProgress {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: p.total > 0 ? min(1, Double(p.done) / Double(p.total)) : 0)
                        .frame(width: 260)
                    Text(tr("第 \(p.index)/\(p.count) 段 · \(formatBytes(p.done)) / \(formatBytes(p.total)) · \(String(format: "%.0f", p.mbps)) MB/s"))
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                Button(tr("停止")) { m.cancelPull() }
            } else {
                Text(selected.isEmpty ? tr("勾选要拉回 Mac 的录像") : tr("已选 \(selected.count) 段 · \(formatBytes(selectedBytes))"))
                    .foregroundStyle(.secondary).monospacedDigit()
                Button(tr("选中所有未下载")) { selected = Set(notDownloaded.map(\.id)) }
                    .disabled(notDownloaded.isEmpty)
                if !selected.isEmpty { Button(tr("全不选")) { selected = [] } }
                Spacer()
                Button(tr("关闭")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("拉取")) {
                    let ids = selected
                    Task { await m.pullSelected(ids); selected.subtract(ids.filter { if case .saved = m.pullOutcome[$0] { true } else if case .broken = m.pullOutcome[$0] { true } else { false } }) }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(selected.isEmpty || m.phase != .idle || m.sysPhase != .idle)
            }
        }
        .font(.callout)
        .padding(.horizontal, 20).padding(.vertical, 12)
    }
}

private struct PullRow: View {
    @EnvironmentObject var m: AppModel
    let v: Headset.RemoteVideo
    @Binding var selected: Bool
    let locked: Bool

    var body: some View {
        let local = m.localCopy(of: v)
        HStack(spacing: 12) {
            Toggle("", isOn: $selected).toggleStyle(.checkbox).labelsHidden().disabled(locked)
            Image(systemName: v.isSystem ? "video" : "record.circle")
                .font(.system(size: 18)).foregroundStyle(v.isSystem ? Color.blue : Color.red).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(v.isSystem ? tr("系统录屏") : tr("内录")).font(.caption)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(Color.secondary.opacity(0.15)))
                }
                Text(detail).font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: 8)
            status(local)
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture { if !locked { selected.toggle() } }
        .opacity(local != nil && !selected ? 0.65 : 1)
    }

    var title: String {
        guard let d = v.started else { return v.name }
        let f = DateFormatter(); f.locale = Locale(identifier: L10n.isEnglish ? "en_US" : "zh_CN"); f.dateFormat = tr("M月d日 HH:mm")
        return f.string(from: d)
    }

    var detail: String {
        var parts: [String] = []
        if let w = v.width, let h = v.height { parts.append("\(w)×\(h)") }
        if let d = v.durationMs { parts.append(formatElapsed(Double(d) / 1000)) }
        parts.append(formatBytes(v.size))
        parts.append(v.name)
        return parts.joined(separator: " · ")
    }

    @ViewBuilder func status(_ local: Clip?) -> some View {
        switch m.pullOutcome[v.id] {
        case .pulling?:
            ProgressView().controlSize(.small)
        case .failed(let why)?:
            badge(tr("失败"), .red).help(why)
        case .broken?:
            badge(tr("不完整 · 在待修复"), .orange)
        default:
            if let local {
                HStack(spacing: 6) {
                    if local.isCustomName { Text(local.stem).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).frame(maxWidth: 160, alignment: .trailing) }
                    badge(tr("已下载"), .green)
                }
                .help(local.name)
            } else if m.inRepair(v) {
                badge(tr("不完整 · 在待修复"), .orange)
            } else if v.durationMs == nil {
                badge(tr("时长未知"), .secondary).help(tr("头显没登记它的时长：可能还没扫描，也可能录的时候断电、文件不完整。拉回来就知道"))
            }
        }
    }

    func badge(_ t: String, _ c: Color) -> some View {
        Text(t).font(.caption.weight(.medium)).foregroundStyle(c)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(Capsule().fill(c.opacity(0.14)))
    }
}

func formatBytes(_ b: Int64) -> String {
    b >= 1_000_000_000 ? String(format: "%.2f GB", Double(b) / 1e9) : String(format: "%.0f MB", Double(b) / 1e6)
}
