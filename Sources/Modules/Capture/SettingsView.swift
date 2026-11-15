import SwiftUI
import AppKit
import XCastKit

/// Capture's page in XCast Settings.
struct CaptureSettingsView: View {
    var body: some View {
        SettingsTabs([
            SettingsPane("General") { GeneralSettings() },
            SettingsPane("Screenshots") { ScreenshotSettings() },
            SettingsPane("Recording") { RecordingSettings() },
            SettingsPane("Shortcuts") { ShortcutSettings() },
            SettingsPane("Quick Access") { QuickAccessSettings() },
        ])
    }
}

struct GeneralSettings: View {
    @AppStorage(K.playSounds) var sounds = true
    @AppStorage(K.saveDirectory) var dir = ""
    @AppStorage(K.filePrefix) var prefix = "XCast"
    @AppStorage(K.keepHistory) var keepHistory = true
    @AppStorage(K.historyDays) var historyDays = 30
    @AppStorage(K.hideIconsWhileCapturing) var hideIcons = false

    var body: some View {
        Form {
            Section("After capture") { AfterCaptureToggles() }
            Section("Files") {
                HStack {
                    Text("Save to")
                    Spacer()
                    Text(Prefs.saveDirectory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Button("Choose…") {
                        let p = NSOpenPanel()
                        p.canChooseDirectories = true
                        p.canChooseFiles = false
                        p.canCreateDirectories = true
                        if p.runModal() == .OK, let u = p.url { dir = u.path }
                    }
                }
                TextField("File name prefix", text: $prefix)
            }
            Section("Behavior") {
                Toggle("Play sounds", isOn: $sounds)
                Toggle("Hide desktop icons while capturing", isOn: $hideIcons)
            }
            Section("History") {
                Toggle("Keep capture history", isOn: $keepHistory)
                Picker("Delete history after", selection: $historyDays) {
                    Text("1 day").tag(1); Text("1 week").tag(7); Text("1 month").tag(30); Text("1 year").tag(365); Text("Never").tag(0)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct AfterCaptureToggles: View {
    @AppStorage(K.showQuickAccess) var qa = true
    @AppStorage(K.saveToDisk) var save = true
    @AppStorage(K.copyToClipboard) var copy = false
    @AppStorage(K.openAnnotator) var annotate = false
    var body: some View {
        Toggle("Show Quick Access Overlay", isOn: $qa)
        Toggle("Save to disk", isOn: $save)
        Toggle("Copy to clipboard", isOn: $copy)
        Toggle("Open annotation editor", isOn: $annotate)
    }
}

struct ScreenshotSettings: View {
    @AppStorage(K.imageFormat) var format = "png"
    @AppStorage(K.jpgQuality) var quality = 0.9
    @AppStorage(K.downscaleRetina) var downscale = false
    @AppStorage(K.freezeScreen) var freeze = false
    @AppStorage(K.showMagnifier) var magnifier = false
    @AppStorage(K.showCrosshair) var crosshair = false
    @AppStorage(K.windowShadow) var shadow = true
    @AppStorage(K.windowBackground) var windowBG = false
    @AppStorage(K.captureCursor) var cursor = false
    @AppStorage(K.timerSeconds) var timer = 5
    @AppStorage(K.ocrKeepLineBreaks) var lineBreaks = true
    @AppStorage(K.ocrDetectQR) var qr = true

    var body: some View {
        Form {
            Section("Format") {
                Picker("File format", selection: $format) {
                    ForEach(ImageFormat.allCases) { Text($0.title).tag($0.rawValue) }
                }
                if format == "jpg" || format == "heic" {
                    HStack { Text("Quality"); Slider(value: $quality, in: 0.3...1); Text("\(Int(quality * 100))%").monospacedDigit() }
                }
                Toggle("Downscale Retina screenshots to 1x", isOn: $downscale)
            }
            Section("Area selection") {
                Toggle("Freeze screen while selecting", isOn: $freeze)
                Toggle("Show magnifier", isOn: $magnifier)
                Toggle("Show full-screen crosshair lines", isOn: $crosshair)
                Toggle("Capture mouse cursor", isOn: $cursor)
            }
            Section("Window capture") {
                Toggle("Include window shadow", isOn: $shadow)
                Toggle("Add background automatically", isOn: $windowBG)
            }
            Section("Self-timer & OCR") {
                Picker("Self-timer delay", selection: $timer) {
                    Text("3 seconds").tag(3); Text("5 seconds").tag(5); Text("10 seconds").tag(10)
                }
                Toggle("Keep line breaks in recognized text", isOn: $lineBreaks)
                Toggle("Detect QR codes & barcodes", isOn: $qr)
            }
        }
        .formStyle(.grouped)
    }
}

struct RecordingSettings: View {
    @AppStorage(K.recFPS) var fps = 60
    @AppStorage(K.recQuality) var quality = 1
    @AppStorage(K.recCountdown) var countdown = true
    @AppStorage(K.recStatusItem) var statusItem = true
    @AppStorage(K.recShowCursor) var cursor = true
    @AppStorage(K.recShowClicks) var clicks = true
    @AppStorage(K.recShowKeys) var keys = false
    @AppStorage(K.recSystemAudio) var sysAudio = false
    @AppStorage(K.recMic) var mic = false
    @AppStorage(K.recWebcam) var webcam = false
    @AppStorage(K.gifFPS) var gifFPS = 15
    @AppStorage(K.gifMaxWidth) var gifWidth = 960

    var body: some View {
        Form {
            Section("Video") {
                Picker("Frame rate", selection: $fps) { Text("24 fps").tag(24); Text("30 fps").tag(30); Text("60 fps").tag(60) }
                Picker("Quality", selection: $quality) { Text("Low (small files)").tag(0); Text("High").tag(1); Text("Maximum").tag(2) }
                Toggle("Show 3-second countdown", isOn: $countdown)
                Toggle("Show the elapsed time in the menu bar while recording", isOn: $statusItem)
                Text("XCast’s menu bar icon turns red while recording. Stop the recording from XCast’s menu.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Defaults (can be changed before each recording)") {
                Toggle("Show cursor", isOn: $cursor)
                Toggle("Highlight mouse clicks", isOn: $clicks)
                Toggle("Show keystrokes (requires Accessibility)", isOn: $keys)
                Toggle("Record system audio", isOn: $sysAudio)
                Toggle("Record microphone", isOn: $mic)
                Toggle("Show webcam overlay", isOn: $webcam)
            }
            Section("GIF") {
                Picker("Frame rate", selection: $gifFPS) { Text("10 fps").tag(10); Text("15 fps").tag(15); Text("20 fps").tag(20); Text("30 fps").tag(30) }
                Picker("Max width", selection: $gifWidth) { Text("480 px").tag(480); Text("640 px").tag(640); Text("960 px").tag(960); Text("1280 px").tag(1280); Text("1920 px").tag(1920) }
            }
        }
        .formStyle(.grouped)
    }
}

struct QuickAccessSettings: View {
    @AppStorage(K.qaPosition) var pos = "left"
    @AppStorage(K.qaAutoClose) var autoClose = false
    @AppStorage(K.qaAutoCloseSeconds) var seconds = 10
    var body: some View {
        Form {
            Section("Overlay") {
                Picker("Position", selection: $pos) { Text("Bottom left").tag("left"); Text("Bottom right").tag("right") }
                Toggle("Close automatically", isOn: $autoClose)
                if autoClose {
                    Picker("After", selection: $seconds) { Text("5 seconds").tag(5); Text("10 seconds").tag(10); Text("30 seconds").tag(30); Text("1 minute").tag(60) }
                }
            }
            Section("Tips") {
                Text("Drag the thumbnail into any app to share the file. Double-click to annotate. Hover for Copy, Save, Pin, OCR and Delete.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct ShortcutSettings: View {
    @State private var refresh = 0
    @AppStorage(K.useSystemShortcuts) var useSystem = true
    var body: some View {
        Form {
            Section {
                Toggle("Use ⌘⇧3, ⌘⇧4 and ⌘⇧5 for Capture", isOn: $useSystem)
                    .onChange(of: useSystem) { _, on in
                        SystemShortcuts.apply(takeOver: on)
                        HotkeyManager.shared.reload()
                        refresh += 1
                    }
                Text("Replaces the built-in macOS screenshot shortcuts. Turn off to give them back to macOS.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Global shortcuts") {
                ForEach(HotkeyAction.allCases) { a in
                    HStack {
                        Text(a.title)
                        Spacer()
                        HotkeyRecorder(action: a, refresh: $refresh)
                    }
                }
            }
            Section {
                Button("Restore Defaults") {
                    HotkeyAction.allCases.forEach { HotkeyManager.shared.reset($0) }
                    refresh += 1
                }
            }
        }
        .formStyle(.grouped)
        .id(refresh)
    }
}

struct HotkeyRecorder: View {
    let action: HotkeyAction
    @Binding var refresh: Int
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 4) {
            Button {
                recording ? stop() : start()
            } label: {
                Text(recording ? "Press shortcut…" : (HotkeyManager.shared.hotkey(for: action)?.display ?? "Record Shortcut"))
                    .frame(minWidth: 120)
                    .foregroundStyle(recording ? Color.accentColor : .primary)
            }
            if HotkeyManager.shared.hotkey(for: action) != nil {
                Button { HotkeyManager.shared.set(nil, for: action); refresh += 1 } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Clear")
            }
        }
    }

    func start() {
        recording = true
        HotkeyManager.shared.unregisterAll()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { stop(); return nil }
            let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
            let isFn = (96...122).contains(Int(e.keyCode))
            guard !mods.isEmpty || isFn else { NSSound.beep(); return nil }
            HotkeyManager.shared.set(HotKeyCombo(keyCode: UInt32(e.keyCode), carbonModifiers: HotKeyCombo.carbonModifiers(from: e.modifierFlags)), for: action)
            stop()
            refresh += 1
            return nil
        }
    }

    func stop() {
        recording = false
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        HotkeyManager.shared.reload()
    }
}
