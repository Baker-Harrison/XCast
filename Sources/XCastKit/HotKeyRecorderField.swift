import AppKit
import SwiftUI

public struct HotKeyRecorderField: View {
    @Binding private var combo: HotKeyCombo?
    private let defaultCombo: HotKeyCombo?
    private let isClearable: Bool
    private let recordingChanged: (Bool) -> Void
    @State private var isRecording = false
    @State private var hovering = false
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
                HStack(spacing: 5) {
                    if isRecording {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 6, height: 6)
                    }
                    Text(isRecording ? "Press keys…" : (combo?.displayString ?? "Set Shortcut"))
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(isRecording ? Color.accentColor : (combo == nil ? .secondary : .primary))
                }
                .padding(.horizontal, 10)
                .frame(minWidth: 108, minHeight: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isRecording ? Color.accentColor.opacity(0.14) : Color.primary.opacity(hovering ? 0.1 : 0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(isRecording ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.14), lineWidth: isRecording ? 1 : 0.5)
                )
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: isRecording)
            if isClearable, combo != nil {
                Button { combo = nil } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Clear")
            }
            if let defaultCombo, combo != defaultCombo {
                Button { combo = defaultCombo } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .medium))
                }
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
