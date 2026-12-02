import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    // keep running in the menu bar when the window is closed
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
struct QuestStudioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("WideQuest", id: "main") {
            MainRoot().environmentObject(model)
        }
        .defaultSize(width: 1240, height: 820)
        .windowStyle(.hiddenTitleBar)   // the page draws its own tall header (AppHeader)
        .commands { RecordCommands(m: model) }

        Settings {
            SettingsView().environmentObject(model)
        }

        Window(tr("投屏画面"), id: "cast") {
            CastWindowView().environmentObject(model)
        }
        .defaultSize(width: 1280, height: 720)
        .windowResizability(.contentMinSize)

        Window(tr("播放"), id: "player") {
            PlayerWindowView().environmentObject(model)
        }
        .defaultSize(width: 1280, height: 720)

        MenuBarExtra {
            MenuBarContent().environmentObject(model)
        } label: {
            Image(systemName: model.phase.isRecording ? "record.circle.fill" : "record.circle")
        }
    }
}

/// ⌘R record / stop and ⌘P preview from any page (menu bar 录制 menu)
struct RecordCommands: Commands {
    @ObservedObject var m: AppModel
    var body: some Commands {
        CommandMenu(tr("录制")) {
            Button(m.phase.isRecording ? tr("停止录制") : tr("开始录制")) {
                Task { m.phase.isRecording ? await m.stopRecording() : await m.startRecording() }
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(m.phase.isBusy || (m.device == nil && !m.phase.isRecording))
            Button(m.cast.isOn ? tr("停止实时预览") : tr("开始实时预览")) { Task { await m.toggleCast() } }
                .keyboardShortcut("p", modifiers: .command)
                .disabled(m.device == nil || (!m.cast.isOn && m.phase != .idle))
        }
    }
}
