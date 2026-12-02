import SwiftUI

// MARK: connect

struct ConnectView: View {
    @EnvironmentObject var m: AppModel

    var body: some View {
        Form {
            Section(tr("当前设备")) {
                if m.devices.isEmpty {
                    Label(tr("没找到头显。插上 USB 线，并在头显里允许 USB 调试。"), systemImage: "cable.connector.slash")
                        .foregroundStyle(.secondary)
                } else {
                    Picker(tr("设备"), selection: Binding(get: { m.selectedID }, set: { m.select($0) })) {
                        ForEach(m.devices) { d in
                            Text(d.label + (d.isReady ? "" : tr("（\(d.state)）"))).tag(Optional(d.id))
                        }
                    }
                    if let d = m.device {
                        LabeledContent(tr("连接方式"), value: d.isWireless ? tr("Wi-Fi（\(d.serial)）") : "USB")
                        LabeledContent(tr("adb 服务端口"), value: "\(d.port)" + (d.port == 5038 ? tr("（Quest助手的 adb）") : ""))
                    }
                    if let i = m.info {
                        if let b = i.battery { LabeledContent(tr("电量"), value: "\(b)%" + (i.charging ? tr(" · 充电中") : "")) }
                        LabeledContent(tr("头显 Wi-Fi IP"), value: i.wifiIP ?? tr("未连 Wi-Fi"))
                        LabeledContent(tr("当前用户"), value: "\(i.user)")
                    }
                }
                Button(tr("刷新")) { Task { await m.refreshDevices() } }
            }

            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("切到无线"))
                        Text(tr("插着 USB 时点一下，头显改走 Wi-Fi adb（端口 5555），之后可以拔线走动。"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(tr("切到无线")) { Task { await m.goWireless() } }
                        .disabled(m.device == nil || m.device?.isWireless == true)
                }
            } header: { Text(tr("无线")) }

            Section {
                if m.nearby.isEmpty {
                    Text(m.scanning ? tr("正在扫描…") : tr("还没扫描，或附近没有开着无线调试的头显。"))
                        .foregroundStyle(.secondary)
                }
                ForEach(m.nearby) { s in
                    HStack {
                        Image(systemName: s.isPairing ? "key" : "wifi")
                        VStack(alignment: .leading) {
                            Text(s.name).font(.callout)
                            Text("\(s.host) · \(s.isPairing ? "等待配对" : "可连接")").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if s.isPairing {
                            Button(tr("填入配对")) { m.pairHost = s.host }
                        } else {
                            Button(tr("连接")) { Task { await m.connect(to: s.host) } }
                        }
                    }
                }
                Button { Task { await m.scanNearby() } } label: {
                    Label(tr("扫描附近的头显"), systemImage: "antenna.radiowaves.left.and.right")
                }
                .disabled(m.scanning)
            } header: { Text(tr("附近（无线调试 mDNS）")) }

            Section {
                HStack {
                    TextField(tr("IP:端口"), text: $m.connectHost, prompt: Text("192.168.1.20:5555"))
                    Button(tr("连接")) { Task { await m.connect() } }
                }
                HStack {
                    TextField(tr("配对地址"), text: $m.pairHost, prompt: Text(tr("IP:配对端口")))
                    TextField(tr("配对码"), text: $m.pairCode, prompt: Text(tr("6 位"))).frame(width: 110)
                    Button(tr("配对")) { Task { await m.pair() } }
                }
            } header: { Text(tr("手动")) } footer: {
                Text(tr("配对码在头显：设置 → 系统 → 开发者 → 无线调试 → 使用配对码配对。")).font(.caption).foregroundStyle(.secondary)
            }

            if !m.message.isEmpty { Section { Text(m.message).font(.callout).textSelection(.enabled) } }
        }
        .formStyle(.grouped)
        .navigationTitle(tr("连接"))
    }
}

// MARK: remote

struct RemoteView: View {
    @EnvironmentObject var m: AppModel

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Card(padding: 28) {
                    HStack(alignment: .center, spacing: 28) {
                        if let img = qrImage(m.remoteURL) {
                            Image(nsImage: img).interpolation(.none).resizable()
                                .frame(width: 190, height: 190)
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white))
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            Text(tr("在头显或手机上遥控")).font(.title2.bold())
                            Text(tr("同一 Wi-Fi 下，用手机扫码，或在 Quest 浏览器里打开下面的地址：大按钮开始 / 停止、切画幅、看和下载录好的文件。"))
                                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            Text(m.remoteURL)
                                .font(.system(.body, design: .monospaced))
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
                                .textSelection(.enabled)
                            HStack {
                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(m.remoteURL, forType: .string)
                                } label: { Label(tr("复制链接"), systemImage: "doc.on.doc") }
                                Button { Task { await m.openRemoteInHeadset() } } label: {
                                    Label(tr("在头显里打开"), systemImage: "vision.pro")
                                }
                                .disabled(m.device == nil)
                                .buttonStyle(.borderedProminent)
                            }
                        }
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(tr("小提示"), systemImage: "lightbulb").font(.headline)
                        Text(tr("· 在头显里点了开始后，把浏览器窗口挪开或关小，不然它也会被录进去。"))
                        Text(tr("· 链接里的 t= 是口令，没有它打不开；不要发给别人。"))
                        Text(tr("· Mac 和头显要在同一个 Wi-Fi；Mac 的防火墙第一次可能会问是否允许传入连接。"))
                    }
                    .font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(24)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(tr("遥控"))
    }
}

// MARK: tools

struct ToolsView: View {
    var body: some View {
        Form {
            GeneralSettingsSections()
            SystemRecorderSection()
            AdvancedSection()
        }
        .formStyle(.grouped)
        .navigationTitle(tr("工具"))
    }
}

/// language, recording behaviour, save folder (classic 工具 page + Settings → 通用)
struct GeneralSettingsSections: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        Section {
            // bilingual on purpose: findable whatever language is showing
            Picker("界面语言 / Language", selection: $m.uiLanguage) {
                ForEach(UILanguage.allCases) { Text($0.label).tag($0) }
            }
        }
        Section(tr("录制")) {
            Toggle(tr("录制时保持头显常亮（摘下也不熄屏）"), isOn: Binding(get: { m.keepAwake }, set: { v in Task { await m.setKeepAwake(v) } }))
            Picker(tr("定时停止"), selection: $m.autoStopMinutes) {
                ForEach(AppModel.autoStopOptions, id: \.self) { Text($0 == 0 ? tr("不定时") : tr("\($0) 分钟")).tag($0) }
            }
            LabeledContent(tr("保存到")) {
                HStack(spacing: 10) {
                    Button(m.folderPath) { NSWorkspace.shared.open(Library.folder) }
                        .buttonStyle(.link).lineLimit(1).truncationMode(.middle)
                        .help(tr("在 Finder 里打开"))
                    Button(tr("更改…")) { m.chooseSaveFolder() }
                        .disabled(m.phase != .idle || m.sysPhase != .idle)
                    if UserDefaults.standard.string(forKey: Library.folderKey) != nil {
                        Button(tr("恢复默认")) { m.resetSaveFolder() }
                            .disabled(m.phase != .idle || m.sysPhase != .idle)
                    }
                }
            }
            if Library.customFolderMissing {
                Text(tr("选的文件夹现在找不到（移动硬盘没插？），暂时存到默认的 \((Library.defaultFolder.path as NSString).abbreviatingWithTildeInPath)")).font(.caption).foregroundStyle(.orange)
            }
            Button(tr("拉取头显里最新一条内录")) { Task { await m.pullLatest(system: false) } }
                .disabled(m.device == nil || m.phase != .idle)
        }

    }
}

/// the headset's own recorder (Meta button + trigger) driven from the Mac
struct SystemRecorderSection: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        Section {
            Picker(tr("分辨率 / 帧率"), selection: $m.sysSettings.presetID) {
                ForEach(SystemRecPreset.all) { p in Text("\(p.tag)  \(p.label)").tag(p.id) }
            }
            Picker(tr("码率"), selection: $m.sysSettings.bitrateMbps) {
                ForEach(SystemRecSettings.bitrateOptions, id: \.self) { Text(tr("\($0)M（实际约 \($0 * 65 / 100)M）")).tag($0) }
            }
            HStack {
                Button {
                    Task { await m.toggleSystemRecording() }
                } label: {
                    if case .recording(let since) = m.sysPhase {
                        Label { Text(tr("停止系统录屏  ")) + Text(since, style: .timer).monospacedDigit() } icon: { Image(systemName: "stop.fill") }
                    } else {
                        Label(tr("开始系统录屏"), systemImage: "record.circle")
                    }
                }
                .tint(m.sysPhase.isRecording ? .red : .accentColor)
                .buttonStyle(.borderedProminent)
                .disabled(m.device == nil || m.sysPhase.isBusy || (!m.sysPhase.isRecording && (m.phase != .idle || m.cast.isOn)))
                if m.sysPhase.isBusy { ProgressView().controlSize(.small) }
                Spacer()
                Button(tr("只写入设置")) { Task { await m.applySystemSettings() } }
                    .disabled(m.device == nil || m.sysPhase != .idle)
                Button(tr("恢复默认")) { Task { await m.resetSystemRecorder() } }
                    .disabled(m.device == nil || m.sysPhase != .idle)
            }
            LabeledContent(tr("头显当前设置"), value: m.sysConfig ?? tr("系统默认"))
            Button(tr("导入头显里最新的系统录屏")) { Task { await m.pullLatest(system: true) } }
                .disabled(m.device == nil || m.phase != .idle || m.sysPhase != .idle)
        } header: { Text(tr("系统录屏（Meta 键 + 扳机那个）")) } footer: {
            Text(tr("系统录屏和内录的“标准”取景一样（水平约 80°）、只有单眼，没有超广角，但编码是 HEVC，最高能到 8K。实测：8K @30、5K @60、4K @90（120 要头显切 120 Hz，应用会自动切）。录完自动拉回 Mac。“只写入设置”后在头显里按 Meta 键 + 扳机录也是这个画质；头显重启后复位。"))
                .font(.caption).foregroundStyle(.secondary)
        }

    }
}

/// every adb command sent + the cast service dump
struct AdvancedSection: View {
    @EnvironmentObject var m: AppModel
    @State private var dump = ""
    var body: some View {
        Section {
            ScrollView {
                Text(m.commandLog.suffix(80).joined(separator: "\n"))
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 200)
            HStack {
                Button(tr("复制全部命令")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(m.commandLog.joined(separator: "\n"), forType: .string)
                }
                Button(tr("读取投屏服务配置")) { Task { dump = await m.headset?.dumpCastConfig() ?? "" } }
                    .disabled(m.device == nil)
            }
            if !dump.isEmpty {
                ScrollView {
                    Text(dump).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 200)
            }
        } header: { Text(tr("引擎盖下面")) } footer: {
            Text(tr("这里是 App 发给头显的每一条 adb 命令，原理见 docs/capture-internals.md。")).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Settings window (new versions): everything that used to be a sidebar page.
struct SettingsView: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        TabView(selection: $m.settingsTab) {
            Form {
                GeneralSettingsSections()
            }
            .formStyle(.grouped)
            .tabItem { Label(SettingsTab.general.title, systemImage: SettingsTab.general.icon) }.tag(SettingsTab.general)
            ConnectView()
                .tabItem { Label(SettingsTab.connect.title, systemImage: SettingsTab.connect.icon) }.tag(SettingsTab.connect)
            RemoteView()
                .tabItem { Label(SettingsTab.remote.title, systemImage: SettingsTab.remote.icon) }.tag(SettingsTab.remote)
            Form { SystemRecorderSection() }.formStyle(.grouped)
                .tabItem { Label(SettingsTab.system.title, systemImage: SettingsTab.system.icon) }.tag(SettingsTab.system)
            Form { AdvancedSection() }.formStyle(.grouped)
                .tabItem { Label(SettingsTab.advanced.title, systemImage: SettingsTab.advanced.icon) }.tag(SettingsTab.advanced)
        }
        .frame(width: 680, height: 600)
        .id(m.uiLanguage)
    }
}

// MARK: menu bar

struct MenuBarContent: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(m.device.map { tr("已连接：") + $0.label } ?? tr("头显未连接"))
        Text(m.settings.summary)
        Divider()
        if m.phase.isRecording {
            Button(tr("■ 停止录制")) { Task { await m.stopRecording() } }
        } else {
            Button(tr("● 开始录制")) { Task { await m.startRecording() } }
                .disabled(m.device == nil || m.phase.isBusy)
        }
        Button(m.cast.isOn ? tr("停止投屏") : tr("开始投屏（实时预览）")) { Task { await m.toggleCast() } }
            .disabled(m.device == nil || (!m.cast.isOn && m.phase != .idle))
        Menu(tr("画幅")) {
            ForEach(Aspect.allCases) { a in
                Button((m.settings.aspect == a ? "✓ " : "   ") + a.label) { m.setAspect(a) }
            }
        }
        .disabled(m.phase != .idle)
        Divider()
        Button(tr("打开 WideQuest")) {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button(tr("打开文件库文件夹")) { NSWorkspace.shared.open(Library.folder) }
        Divider()
        Button(tr("退出")) { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
