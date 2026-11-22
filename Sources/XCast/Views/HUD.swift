import AppKit
import QuartzCore
import SwiftUI
import XCastKit

@MainActor
final class HUD {
    private static var panel: NSPanel?
    private static var hideWork: Task<Void, Never>?

    static func show(_ message: String, symbol: String = "checkmark.circle.fill") {
        hideWork?.cancel()
        panel?.orderOut(nil)

        let view = HUDView(message: message, symbol: symbol)
        let hosting = NSHostingView(rootView: view)
        hosting.wantsLayer = true
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize

        let panel = NSPanel.floating(
            frame: NSRect(origin: .zero, size: size),
            content: hosting,
            collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary, .transient],
            ignoresMouseEvents: true,
            isCaptureChrome: true
        )

        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: (visible.midX - size.width / 2).rounded(), y: (visible.minY + visible.height * 0.14).rounded()))
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        if let layer = hosting.layer {
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 0.94
            scale.toValue = 1.0
            scale.duration = 0.14
            scale.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
            layer.add(scale, forKey: "hudIn")
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
            panel.animator().alphaValue = 1
        }
        self.panel = panel

        hideWork = Task {
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            await NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.2
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 0
            }
            guard !Task.isCancelled else { return }
            panel.orderOut(nil)
        }
    }
}

private struct HUDView: View {
    let message: String
    let symbol: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(symbol.contains("exclamation") ? Color.orange : Color.white.opacity(0.9))
            Text(message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            Capsule()
                .fill(Color(white: 0.10, opacity: 0.92))
                .shadow(color: .black.opacity(0.32), radius: 14, y: 5)
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
        )
        .padding(14)
        .fixedSize()
    }
}
