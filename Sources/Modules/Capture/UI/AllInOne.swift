import AppKit
import SwiftUI
import XCastKit

@MainActor
final class AllInOne {
    unowned let services: CaptureServices
    private var panel: NSPanel?, monitors: [Any] = []
    init(services: CaptureServices) { self.services = services }

    func toggle() {
        if panel != nil { close(); return }
        guard let s = NSScreen.underCursor else { return }
        let host = NSHostingView(rootView: AllInOneView(owner: self)), size = host.fittingSize
        panel = NSPanel.floating(frame: NSRect(x: s.frame.midX - size.width / 2, y: s.visibleFrame.maxY - size.height - 60, width: size.width, height: size.height), content: host, movableByBackground: true, isCaptureChrome: true)
        panel?.orderFrontRegardless()
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in if e.keyCode == 53 { self?.close(); return nil }; return e }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in if e.keyCode == 53 { self?.close() } }) { monitors.append(m) }
    }
    func close() { panel?.orderOut(nil); panel = nil; monitors.forEach(NSEvent.removeMonitor); monitors.removeAll() }
    func run(_ action: HotkeyAction) { close(); Task { try? await Task.sleep(for: .milliseconds(150)); services.perform(action) } }
}

private struct AllInOneView: View {
    let owner: AllInOne
    private static let capture: [(String, HotkeyAction)] = [("Area", .captureArea), ("Window", .captureWindow), ("Fullscreen", .captureFullscreen), ("Previous", .capturePrevious), ("Timer", .selfTimer), ("Scrolling", .scrolling), ("Text", .ocr)]
    private static let record: [(String, HotkeyAction)] = [("Video", .recordVideo), ("GIF", .recordGIF)]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Self.capture, id: \.1) { item($0.0, $0.1) }
            Divider().frame(height: 40)
            ForEach(Self.record, id: \.1) { item($0.0, $0.1) }
            Divider().frame(height: 40)
            Button { owner.close() } label: { Image(systemName: "xmark").frame(width: 24, height: 24) }.buttonStyle(.plain).foregroundStyle(.secondary)
        }.padding(10).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.primary.opacity(0.1))).fixedSize()
    }

    private func item(_ title: String, _ action: HotkeyAction) -> some View {
        Button { owner.run(action) } label: {
            VStack(spacing: 4) { Image(systemName: action.symbol).font(.system(size: 20)); Text(title).font(.system(size: 10, weight: .medium)) }.frame(width: 64, height: 52)
        }.buttonStyle(CaptureHoverButtonStyle(radius: 10))
    }
}
