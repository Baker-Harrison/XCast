import AppKit
import SwiftUI

public enum XCastMetrics {
    public static let launcherSize = CGSize(width: 800, height: 560)
    public static let cornerRadius: CGFloat = 24
    public static let popoverRadius: CGFloat = 22
    public static let cardRadius: CGFloat = 16
    public static let pillRadius: CGFloat = 12
    public static let controlRadius: CGFloat = 10
    public static let headerHeight: CGFloat = 68
    public static let footerHeight: CGFloat = 42
}

public enum XCastStatus {
    public static let nominal = Color(red: 0.16, green: 0.78, blue: 0.39)
    public static let elevated = Color(red: 0.96, green: 0.65, blue: 0.14)
    public static let critical = Color(red: 0.94, green: 0.27, blue: 0.22)
    public static let telemetry = Color(red: 0.23, green: 0.51, blue: 0.96)
}

public enum XCastAccent {
    public static let recording = XCastStatus.critical
    public static let focus = Color(red: 0.91, green: 0.31, blue: 0.38)
    public static let breakTint = Color(red: 0.14, green: 0.72, blue: 0.58)
    public static let awake = XCastStatus.elevated
    public static let media = XCastStatus.nominal
    public static let monitor = XCastStatus.telemetry
    public static let windows = Color(red: 0.24, green: 0.64, blue: 0.86)
}

public enum XCastSurface {
    public static func elevated(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.125, green: 0.125, blue: 0.145).opacity(0.92)
            : Color.white.opacity(0.94)
    }

    public static func control(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.175, green: 0.175, blue: 0.20).opacity(0.90)
            : Color(red: 0.91, green: 0.91, blue: 0.93).opacity(0.95)
    }

    public static func invertedFill(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white : Color(red: 0.04, green: 0.04, blue: 0.05)
    }

    public static func invertedInk(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.04, green: 0.04, blue: 0.05) : Color.white
    }

    public static func secondaryInk(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.62, green: 0.62, blue: 0.66)
            : Color(red: 0.36, green: 0.36, blue: 0.40)
    }

    public static func mutedInk(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.42, green: 0.42, blue: 0.46)
            : Color(red: 0.54, green: 0.54, blue: 0.58)
    }

    public static func selectionFill(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.065)
    }

    public static func hoverFill(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.065) : Color.black.opacity(0.04)
    }

    public static func wellFill(for scheme: ColorScheme) -> Color {
        elevated(for: scheme)
    }

    public static func hairline(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.08)
    }

    public static func subtleBorder(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08)
    }

    public static func specularBorder(for scheme: ColorScheme) -> LinearGradient {
        if scheme == .dark {
            return LinearGradient(
                colors: [Color.white.opacity(0.16), Color.white.opacity(0.05)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        return LinearGradient(
            colors: [Color.black.opacity(0.06), Color.black.opacity(0.09)],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

@MainActor
public final class XCastSurfaceView: NSView {
    public var surfaceCornerRadius: CGFloat
    private let contentContainer = NSView()
    private weak var fallbackVisualEffect: NSVisualEffectView?
    private weak var glassEffectView: NSView?

    public init(frame frameRect: NSRect, cornerRadius: CGFloat = XCastMetrics.cornerRadius) {
        self.surfaceCornerRadius = cornerRadius
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        contentContainer.frame = bounds
        contentContainer.autoresizingMask = [.width, .height]

        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: bounds)
            glass.autoresizingMask = [.width, .height]
            glass.cornerRadius = cornerRadius
            glass.style = .regular
            glass.contentView = contentContainer
            glassEffectView = glass
            super.addSubview(glass)
            updateAppearanceTint()
        } else {
            let effect = NSVisualEffectView(frame: bounds)
            effect.autoresizingMask = [.width, .height]
            effect.material = .hudWindow
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.wantsLayer = true
            effect.layer?.cornerRadius = cornerRadius
            effect.layer?.cornerCurve = .continuous
            effect.layer?.masksToBounds = true
            effect.layer?.borderWidth = 0.75
            effect.addSubview(contentContainer)
            fallbackVisualEffect = effect
            super.addSubview(effect)
            updateAppearanceTint()
        }
    }

    public required init?(coder: NSCoder) { nil }

    public override func addSubview(_ view: NSView) {
        contentContainer.addSubview(view)
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearanceTint()
    }

    private func updateAppearanceTint() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if #available(macOS 26.0, *), let glass = glassEffectView as? NSGlassEffectView {
            glass.tintColor = isDark
                ? NSColor(srgbRed: 0.055, green: 0.055, blue: 0.068, alpha: 0.78)
                : NSColor(srgbRed: 0.96, green: 0.96, blue: 0.975, alpha: 0.84)
        }
        if let fallbackVisualEffect {
            fallbackVisualEffect.layer?.borderColor = (isDark ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.10)).cgColor
        }
    }
}
