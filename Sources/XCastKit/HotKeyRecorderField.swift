import AppKit
import SwiftUI

public struct HotKeyRecorderField: View {
    @Binding private var combo: HotKeyCombo?
    private let defaultCombo: HotKeyCombo?
    private let isClearable: Bool
    private let recordingChanged: (Bool) -> Void
    @State private var isRecording = false
    @State private var monitor: Any?

    public init(combo: Binding<HotKeyCombo?>, defaultCombo: HotKeyCombo? = nil, isClearable: Bool = false,
                recordingChanged: @escaping (Bool) -> Void = { _ in }) {
        _combo = combo
        self.defaultCombo = defaultCombo
        self.isClearable = isClearable
        self.recordingChanged = recordingChanged
    }

    public var body: some View {
        HStack(spacing: 6) {
            Button { isRecording ? stop() : start() } label: {
                Text(isRecording ? "Press shortcut…" : (combo?.displayString ?? "Record Shortcut"))
                    .font(.system(size: 12, weight: .medium))
                    .frame(minWidth: 118)
                    .foregroundStyle(isRecording ? Color.accentColor : (combo == nil ? .secondary : .primary))
            }
            .buttonStyle(.bordered)
            .tint(isRecording ? .accentColor : nil)
            if isClearable, combo != nil {
                Button { combo = nil } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Clear")
            }
            if let defaultCombo, combo != defaultCombo {
                Button { combo = defaultCombo } label: { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Reset to \(defaultCombo.displayString)")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
        .onDisappear { stop() }
    }

    private func start() {
        isRecording = true
        recordingChanged(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stop()
                return nil
            }
            if isClearable && event.keyCode == 51
                && event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
                combo = nil
                stop()
                return nil
            }
            guard let recorded = HotKeyCombo(event: event) else {
                NSSound.beep()
                return nil
            }
            combo = recorded
            stop()
            return nil
        }
    }

    private func stop() {
        guard isRecording else { return }
        isRecording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recordingChanged(false)
    }
}
