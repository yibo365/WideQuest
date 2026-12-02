import SwiftUI
import AppKit

/// Debug: `--args -qsSnapshotUI <dir>` captures the real main window (and the settings window) for each UI
/// version / page with `cacheDisplay` — works while the display sleeps, and renders real AppKit controls
/// (ImageRenderer doesn't). Files: <variant>-<page>-<lang>.png, settings-<tab>.png. Quits when done.
enum UISnapshot {
    @MainActor static func runIfAsked(_ m: AppModel, setVariant: @escaping (UIVariant) -> Void, openSettings: @escaping () -> Void) async {
        guard let dir = UserDefaults.standard.string(forKey: "qsSnapshotUI") else { return }
        let only = UserDefaults.standard.string(forKey: "qsSnapshotOnly")   // e.g. "b" to save time
        let url = URL(fileURLWithPath: dir)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try? await Task.sleep(nanoseconds: 2_500_000_000)   // device + thumbnails
        let lang = L10n.isEnglish ? "en" : "zh"
        // final home (RecordViewFinal): panel open / closed, library, then faked states
        let d = UserDefaults.standard, panelBefore = d.object(forKey: "customPanelOpen") as? Bool ?? true
        // README shots: `-qsSnapshotPreset landscape` (RecordPreset id) and `-qsSnapshotSize 1280x820` (points)
        let savedSettings = m.settings
        if let id = d.string(forKey: "qsSnapshotPreset"), let p = RecordPreset.all.first(where: { $0.id == id }) { m.apply(p) }
        if let sz = d.string(forKey: "qsSnapshotSize")?.split(separator: "x").compactMap({ Double($0) }), sz.count == 2 {
            mainWindow()?.setContentSize(NSSize(width: sz[0], height: sz[1]))
        }
        if only == nil || only == "home" {
            for (name, open) in [("record", true), ("record-collapsed", false)] {
                d.set(open, forKey: "customPanelOpen"); m.section = .record
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                capture(mainWindow(), to: url.appendingPathComponent("home-\(name)-\(lang).png"))
            }
            d.set(true, forKey: "customPanelOpen")
            m.section = .library
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            capture(mainWindow(), to: url.appendingPathComponent("home-library-\(lang).png"))
            m.section = .record
        }
        if UserDefaults.standard.bool(forKey: "qsSnapshotStates") {
            // extra states, faked on the model only (no headset command is sent)
            let saved = m.settings, devs = m.devices, sel = m.selectedID
            for (i, p) in RecordPreset.all.enumerated() {
                m.apply(p)
                try? await Task.sleep(nanoseconds: 800_000_000)
                capture(mainWindow(), to: url.appendingPathComponent("home-preset\(i + 1)-\(p.id)-\(lang).png"))
            }
            m.apply(RecordPreset.all[1])
            m.phase = .recording(since: Date().addingTimeInterval(-83))
            try? await Task.sleep(nanoseconds: 900_000_000)
            capture(mainWindow(), to: url.appendingPathComponent("home-recording-\(lang).png"))
            m.phase = .idle
            m.devices = []; m.selectedID = nil
            try? await Task.sleep(nanoseconds: 500_000_000)
            capture(mainWindow(), to: url.appendingPathComponent("home-nodevice-\(lang).png"))
            m.devices = devs; m.selectedID = sel
            m.settings = saved
        }
        d.set(panelBefore, forKey: "customPanelOpen")
        if d.string(forKey: "qsSnapshotPreset") != nil { m.settings = savedSettings }
        if only == nil || only == "settings" {
            for t in SettingsTab.allCases {
                m.settingsTab = t
                openSettings()
                try? await Task.sleep(nanoseconds: 900_000_000)
                if let w = NSApp.windows.first(where: { $0.isVisible && $0.identifier?.rawValue.contains("Settings") == true || $0.title == t.title }) {
                    capture(w, to: url.appendingPathComponent("settings-\(t.rawValue)-\(lang).png"))
                }
            }
        }
        try? await Task.sleep(nanoseconds: 300_000_000)
        NSApp.terminate(nil)
    }

    @MainActor static func mainWindow() -> NSWindow? {
        NSApp.windows.filter { $0.isVisible && $0.identifier?.rawValue == "main" }.first
            ?? NSApp.windows.filter { $0.isVisible }.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    @MainActor static func capture(_ w: NSWindow?, to file: URL) {
        guard let w, let v = w.contentView?.superview ?? w.contentView else { return }
        v.layoutSubtreeIfNeeded()
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: file)
    }
}
