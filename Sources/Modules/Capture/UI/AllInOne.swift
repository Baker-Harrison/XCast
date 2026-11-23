import AppKit
import XCastKit
import SwiftUI

@MainActor
final class AllInOne {
    unowned let services: CaptureServices
    private var panel: NSPanel?
    private var monitor: Any?

    init(services: CaptureServices) {
        self.services = services
    }

    func toggle() {
        if panel != nil { close(); return }
        let host = NSHostingView(rootView: AllInOneView(services: services, owner: self))
        let size = host.fittingSize
        let s = NSScreen.under()
        let p = KeyPanel(contentRect: NSRect(x: s.frame.midX - size.width / 2, y: s.visibleFrame.maxY - size.height - 60, width: size.width, height: size.height),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = host
        CaptureChrome.mark(p)
        p.makeKeyAndOrderFront(nil)
        panel = p
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if e.keyCode == 53 { self?.close(); return nil }
            return e
        }
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
    }

    func run(_ action: @escaping @MainActor @Sendable () -> Void) {
        close()
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            action()
        }
    }
}

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

struct AllInOneView: View {
    let services: CaptureServices
    let owner: AllInOne

    var body: some View {
        HStack(spacing: 4) {
            item("rectangle.dashed", "Area") { services.coordinator.captureArea() }
            item("macwindow", "Window") { services.coordinator.captureWindow() }
            item("display", "Fullscreen") { services.coordinator.captureFullscreen() }
            item("arrow.clockwise.square", "Previous") { services.coordinator.capturePrevious() }
            item("timer", "Timer") { services.coordinator.selfTimer() }
            item("arrow.up.and.down.text.horizontal", "Scrolling") { services.coordinator.scrollingCapture() }
            item("text.viewfinder", "Text") { services.coordinator.captureText() }
            Divider().frame(height: 40)
            item("record.circle", "Video") { services.recordingFlow.toggle(gif: false) }
            item("photo.stack", "GIF") { services.recordingFlow.toggle(gif: true) }
            Divider().frame(height: 40)
            Button { owner.close() } label: { Image(systemName: "xmark").frame(width: 24, height: 24) }
                .buttonStyle(.plain).foregroundStyle(.secondary)
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.primary.opacity(0.1)))
        .fixedSize()
    }

    func item(_ symbol: String, _ title: String, _ action: @escaping @MainActor @Sendable () -> Void) -> some View {
        Button { owner.run(action) } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 20))
                Text(title).font(.system(size: 10, weight: .medium))
            }
            .frame(width: 64, height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(AIOButtonStyle())
    }
}

struct AIOButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        AIOButtonBody(label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct AIOButtonBody: View {
    let label: ButtonStyleConfiguration.Label
    let isPressed: Bool
    @State private var hovering = false

    var body: some View {
        label
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(isPressed ? 0.16 : (hovering ? 0.09 : 0.0001)))
            )
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.1), value: hovering)
    }
}
