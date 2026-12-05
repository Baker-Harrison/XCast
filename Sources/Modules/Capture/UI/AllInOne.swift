import AppKit
import SwiftUI
import XCastKit

@MainActor
final class AllInOne {
    unowned let services: CaptureServices
    private var panel: NSPanel?
    private var monitor: Any?

    init(services: CaptureServices) { self.services = services }

    func toggle() {
        if panel != nil { close(); return }
        guard let s = NSScreen.under() else { return }
        let host = NSHostingView(rootView: AllInOneView(services: services, owner: self))
        let size = host.fittingSize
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

    func run(_ action: HotkeyAction) {
        close()
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            services.perform(action)
        }
    }
}

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

struct AllInOneView: View {
    let services: CaptureServices
    let owner: AllInOne

    private static let captureItems: [(String, HotkeyAction)] = [
        ("Area", .captureArea), ("Window", .captureWindow), ("Fullscreen", .captureFullscreen),
        ("Previous", .capturePrevious), ("Timer", .selfTimer), ("Scrolling", .scrolling), ("Text", .ocr),
    ]
    private static let recordItems: [(String, HotkeyAction)] = [("Video", .recordVideo), ("GIF", .recordGIF)]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Self.captureItems, id: \.1) { item($0.0, $0.1) }
            Divider().frame(height: 40)
            ForEach(Self.recordItems, id: \.1) { item($0.0, $0.1) }
            Divider().frame(height: 40)
            Button { owner.close() } label: { Image(systemName: "xmark").frame(width: 24, height: 24) }
                .buttonStyle(.plain).foregroundStyle(.secondary)
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.primary.opacity(0.1)))
        .fixedSize()
    }

    private func item(_ title: String, _ action: HotkeyAction) -> some View {
        Button { owner.run(action) } label: {
            VStack(spacing: 4) {
                Image(systemName: action.symbol).font(.system(size: 20))
                Text(title).font(.system(size: 10, weight: .medium))
            }
            .frame(width: 64, height: 52)
        }
        .buttonStyle(CaptureHoverButtonStyle(radius: 10))
    }
}
