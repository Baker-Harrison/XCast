import SwiftUI
import AppKit
import XCastKit

struct CaptureSettingsView: View {
    @ObservedObject var settings: SettingsStore<CaptureSettings>
    let hotkeys: HotkeyManager

    var body: some View {
        SettingsTabs([
            SettingsPane("General") { GeneralSettings(settings: settings) },
            SettingsPane("Screenshots") { ScreenshotSettings(settings: settings) },
            SettingsPane("Recording") { RecordingSettings(settings: settings) },
            SettingsPane("Shortcuts") { ShortcutSettings(settings: settings, hotkeys: hotkeys) },
            SettingsPane("Quick Access") { QuickAccessSettings(settings: settings) },
        ])
    }
}

struct GeneralSettings: View {
    @ObservedObject var settings: SettingsStore<CaptureSettings>

    var body: some View {
        Form {
            Section("After capture") { AfterCaptureToggles(settings: settings) }
            Section("Files") {
                LabeledContent("Save to") {
                    HStack(spacing: 8) {
                        Text(settings.value.saveDirectoryURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button("Choose…") {
                            let p = NSOpenPanel()
                            p.canChooseDirectories = true
                            p.canChooseFiles = false
                            p.canCreateDirectories = true
                            if p.runModal() == .OK, let u = p.url { settings.value.saveDirectory = u.path }
                        }
                    }
                }
                TextField("File name prefix", text: $settings.value.filePrefix)
            }
            Section("Behavior") {
                Toggle("Play sounds", isOn: $settings.value.playSounds)
                Toggle("Hide desktop icons while capturing", isOn: $settings.value.hideIconsWhileCapturing)
            }
            Section("History") {
                Toggle("Keep capture history", isOn: $settings.value.keepHistory)
                Picker("Delete history after", selection: $settings.value.historyDays) {
                    Text("1 day").tag(1); Text("1 week").tag(7); Text("1 month").tag(30); Text("1 year").tag(365); Text("Never").tag(0)
                }
                .disabled(!settings.value.keepHistory)
            }
        }
        .formStyle(.grouped)
    }
}

struct AfterCaptureToggles: View {
    @ObservedObject var settings: SettingsStore<CaptureSettings>

    var body: some View {
        Toggle("Show Quick Access Overlay", isOn: $settings.value.showQuickAccess)
        Toggle("Save to disk", isOn: $settings.value.saveToDisk)
        Toggle("Copy to clipboard", isOn: $settings.value.copyToClipboard)
        Toggle("Open annotation editor", isOn: $settings.value.openAnnotator)
    }
}

struct ScreenshotSettings: View {
    @ObservedObject var settings: SettingsStore<CaptureSettings>

    var body: some View {
        Form {
            Section("Format") {
                Picker("File format", selection: $settings.value.imageFormat) {
                    ForEach(ImageFormat.allCases) { Text($0.title).tag($0) }
                }
                if settings.value.imageFormat == .jpg || settings.value.imageFormat == .heic {
                    HStack {
                        Text("Quality")
                        Slider(value: $settings.value.jpgQuality, in: 0.3...1)
                        Text("\(Int(settings.value.jpgQuality * 100))%").monospacedDigit()
                    }
                }
                Toggle("Downscale Retina screenshots to 1x", isOn: $settings.value.downscaleRetina)
            }
            Section("Area selection") {
                Toggle("Freeze screen while selecting", isOn: $settings.value.freezeScreen)
                Toggle("Show magnifier", isOn: $settings.value.showMagnifier)
                Toggle("Show full-screen crosshair lines", isOn: $settings.value.showCrosshair)
                Toggle("Capture mouse cursor", isOn: $settings.value.captureCursor)
            }
            Section("Window capture") {
                Toggle("Include window shadow", isOn: $settings.value.windowShadow)
                Toggle("Add background automatically", isOn: $settings.value.windowBackground)
            }
            Section("Self-timer & OCR") {
                Picker("Self-timer delay", selection: $settings.value.timerSeconds) {
                    Text("3 seconds").tag(3); Text("5 seconds").tag(5); Text("10 seconds").tag(10)
                }
                Toggle("Keep line breaks in recognized text", isOn: $settings.value.ocrKeepLineBreaks)
                Toggle("Detect QR codes & barcodes", isOn: $settings.value.ocrDetectQR)
            }
        }
        .formStyle(.grouped)
    }
}

struct RecordingSettings: View {
    @ObservedObject var settings: SettingsStore<CaptureSettings>

    var body: some View {
        Form {
            Section("Video") {
                Picker("Frame rate", selection: $settings.value.recFPS) { Text("24 fps").tag(24); Text("30 fps").tag(30); Text("60 fps").tag(60) }
                Picker("Quality", selection: $settings.value.recQuality) { Text("Low (small files)").tag(0); Text("High").tag(1); Text("Maximum").tag(2) }
                Toggle("Show 3-second countdown", isOn: $settings.value.recCountdown)
                Toggle("Show the elapsed time in the menu bar while recording", isOn: $settings.value.recStatusItem)
                Text("XCast’s menu bar icon turns red while recording. Stop the recording from XCast’s menu.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Defaults (can be changed before each recording)") {
                Toggle("Show cursor", isOn: $settings.value.recShowCursor)
                Toggle("Highlight mouse clicks", isOn: $settings.value.recShowClicks)
                Toggle("Show keystrokes (requires Accessibility)", isOn: $settings.value.recShowKeys)
                Toggle("Record system audio", isOn: $settings.value.recSystemAudio)
                Toggle("Record microphone", isOn: $settings.value.recMic)
                Toggle("Show webcam overlay", isOn: $settings.value.recWebcam)
            }
            Section("GIF") {
                Picker("Frame rate", selection: $settings.value.gifFPS) { Text("10 fps").tag(10); Text("15 fps").tag(15); Text("20 fps").tag(20); Text("30 fps").tag(30) }
                Picker("Max width", selection: $settings.value.gifMaxWidth) { Text("480 px").tag(480); Text("640 px").tag(640); Text("960 px").tag(960); Text("1280 px").tag(1280); Text("1920 px").tag(1920) }
            }
        }
        .formStyle(.grouped)
    }
}

struct QuickAccessSettings: View {
    @ObservedObject var settings: SettingsStore<CaptureSettings>

    var body: some View {
        Form {
            Section("Overlay") {
                Picker("Position", selection: $settings.value.qaPosition) {
                    Text("Bottom left").tag(QAPosition.left)
                    Text("Bottom right").tag(QAPosition.right)
                }
                Toggle("Close automatically", isOn: $settings.value.qaAutoClose)
                if settings.value.qaAutoClose {
                    Picker("After", selection: $settings.value.qaAutoCloseSeconds) {
                        Text("5 seconds").tag(5); Text("10 seconds").tag(10); Text("30 seconds").tag(30); Text("1 minute").tag(60)
                    }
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
    @ObservedObject var settings: SettingsStore<CaptureSettings>
    @ObservedObject var hotkeys: HotkeyManager

    var body: some View {
        let _ = hotkeys.revision
        Form {
            Section {
                Toggle("Use ⌘⇧3, ⌘⇧4 and ⌘⇧5 for Capture", isOn: $settings.value.useSystemShortcuts)
                    .onChange(of: settings.value.useSystemShortcuts) { _, on in
                        SystemShortcuts.apply(takeOver: on)
                        hotkeys.notifyDefaultsChanged()
                    }
                Text("Replaces the built-in macOS screenshot shortcuts. Turn off to give them back to macOS.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Global shortcuts") {
                ForEach(HotkeyAction.allCases) { a in
                    LabeledContent(a.title) {
                        HotKeyRecorderField(
                            combo: Binding(
                                get: { hotkeys.hotkey(for: a) },
                                set: { hotkeys.set($0, for: a) }),
                            isClearable: true,
                            recordingChanged: { $0 ? hotkeys.unregisterAll() : hotkeys.reload() })
                    }
                }
            }
            Section {
                Button("Restore Defaults") {
                    HotkeyAction.allCases.forEach { hotkeys.reset($0) }
                }
            }
        }
        .formStyle(.grouped)
    }
}
