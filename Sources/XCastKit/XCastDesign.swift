import AppKit
import SwiftUI

public enum XCastMetrics {
    public static let launcherSize = CGSize(width: 660, height: 404)
    public static let cornerRadius: CGFloat = 24
    public static let cardRadius: CGFloat = 16
    public static let pillRadius: CGFloat = 12
    public static let headerHeight: CGFloat = 62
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
    private static func dynamic(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
    }

    public static let elevated = dynamic(dark: NSColor(srgbRed: 0.125, green: 0.125, blue: 0.145, alpha: 0.92), light: .white.withAlphaComponent(0.94))
    public static let control = dynamic(dark: NSColor(srgbRed: 0.175, green: 0.175, blue: 0.20, alpha: 0.90), light: NSColor(srgbRed: 0.91, green: 0.91, blue: 0.93, alpha: 0.95))
    public static let invertedFill = dynamic(dark: .white, light: NSColor(srgbRed: 0.04, green: 0.04, blue: 0.05, alpha: 1))
    public static let invertedInk = dynamic(dark: NSColor(srgbRed: 0.04, green: 0.04, blue: 0.05, alpha: 1), light: .white)
    public static let secondaryInk = dynamic(dark: NSColor(srgbRed: 0.62, green: 0.62, blue: 0.66, alpha: 1), light: NSColor(srgbRed: 0.36, green: 0.36, blue: 0.40, alpha: 1))
    public static let mutedInk = dynamic(dark: NSColor(srgbRed: 0.42, green: 0.42, blue: 0.46, alpha: 1), light: NSColor(srgbRed: 0.54, green: 0.54, blue: 0.58, alpha: 1))
    public static let selectionFill = dynamic(dark: .white.withAlphaComponent(0.11), light: .black.withAlphaComponent(0.075))
    public static let hoverFill = dynamic(dark: .white.withAlphaComponent(0.065), light: .black.withAlphaComponent(0.04))
    public static let hairline = dynamic(dark: .white.withAlphaComponent(0.09), light: .black.withAlphaComponent(0.08))
    public static let subtleBorder = dynamic(dark: .white.withAlphaComponent(0.14), light: .black.withAlphaComponent(0.08))

    public static func elevated(for _: ColorScheme) -> Color { elevated }
    public static func control(for _: ColorScheme) -> Color { control }
    public static func invertedFill(for _: ColorScheme) -> Color { invertedFill }
    public static func invertedInk(for _: ColorScheme) -> Color { invertedInk }
    public static func secondaryInk(for _: ColorScheme) -> Color { secondaryInk }
    public static func mutedInk(for _: ColorScheme) -> Color { mutedInk }
    public static func selectionFill(for _: ColorScheme) -> Color { selectionFill }
    public static func hoverFill(for _: ColorScheme) -> Color { hoverFill }
    public static func hairline(for _: ColorScheme) -> Color { hairline }
    public static func subtleBorder(for _: ColorScheme) -> Color { subtleBorder }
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
        }
        updateAppearanceTint()
    }

    public required init?(coder: NSCoder) { nil }
    public override func addSubview(_ view: NSView) { contentContainer.addSubview(view) }
    public override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateAppearanceTint() }

    private func updateAppearanceTint() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if #available(macOS 26.0, *), let glass = glassEffectView as? NSGlassEffectView {
            glass.tintColor = isDark
                ? NSColor(srgbRed: 0.055, green: 0.055, blue: 0.068, alpha: 0.78)
                : NSColor(srgbRed: 0.96, green: 0.96, blue: 0.975, alpha: 0.84)
        }
        fallbackVisualEffect?.layer?.borderColor = (isDark ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.10)).cgColor
    }
}

public struct XCastHairline: View {
    public var axis: Axis = .horizontal
    public init(_ axis: Axis = .horizontal) { self.axis = axis }
    public var body: some View {
        Rectangle().fill(XCastSurface.hairline)
            .frame(width: axis == .vertical ? 0.5 : nil, height: axis == .horizontal ? 0.5 : nil)
    }
}

public struct XCastIconBadge: View {
    public let symbol: String
    public let color: Color
    public var size: CGFloat = 22
    public var monochrome: Bool = true
    public init(symbol: String, color: Color, size: CGFloat = 22, monochrome: Bool = true) {
        self.symbol = symbol; self.color = color; self.size = size; self.monochrome = monochrome
    }
    public var body: some View {
        ZStack {
            Circle().fill(monochrome ? XCastSurface.control : color.opacity(0.14))
            Image(systemName: symbol).font(.system(size: size * 0.46, weight: .medium))
                .symbolRenderingMode(.hierarchical).foregroundStyle(monochrome ? Color.primary : color)
        }
        .frame(width: size, height: size)
    }
}

public struct XCastKeyCap: View {
    public let text: String
    public var compact: Bool = false
    public var inverted: Bool = false
    public init(_ text: String, compact: Bool = false, inverted: Bool = false) {
        self.text = text; self.compact = compact; self.inverted = inverted
    }
    public var body: some View {
        Text(text)
            .font(.system(size: compact ? 10 : 10.5, weight: .semibold, design: .rounded))
            .foregroundStyle(inverted ? XCastSurface.invertedInk.opacity(0.85) : XCastSurface.secondaryInk)
            .padding(.horizontal, compact ? 5.5 : 6.5).padding(.vertical, compact ? 2 : 2.5)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(inverted ? XCastSurface.invertedInk.opacity(0.15) : XCastSurface.control))
    }
}

public struct XCastSectionHeader: View {
    public let title: String
    public var trailing: String? = nil
    public init(_ title: String, trailing: String? = nil) { self.title = title; self.trailing = trailing }
    public var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(XCastSurface.secondaryInk).lineLimit(1)
            if let trailing {
                Text(trailing).font(.system(size: 11.5, weight: .medium)).monospacedDigit().foregroundStyle(XCastSurface.mutedInk)
            }
            Spacer(minLength: 0)
        }
    }
}

public struct XCastStatusDot: View {
    public let color: Color
    public var size: CGFloat = 6.5
    public init(color: Color, size: CGFloat = 6.5) { self.color = color; self.size = size }
    public var body: some View { Circle().fill(color).frame(width: size, height: size) }
}

public struct XCastCardStyle: ViewModifier {
    public var selected: Bool
    public var tint: Color?
    public var radius: CGFloat
    public var elevated: Bool
    @Environment(\.colorScheme) private var colorScheme

    public init(selected: Bool = false, tint: Color? = nil, radius: CGFloat = XCastMetrics.cardRadius, elevated: Bool = false) {
        self.selected = selected; self.tint = tint; self.radius = radius; self.elevated = elevated
    }

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let fill = tint.map { $0.opacity(selected ? 0.16 : 0.08) } ?? (selected && !elevated ? XCastSurface.selectionFill : XCastSurface.elevated)
        let stroke = tint.map { $0.opacity(selected ? 0.36 : 0.18) } ?? (selected ? XCastSurface.subtleBorder : XCastSurface.hairline)
        let dark = colorScheme == .dark
        content
            .background(shape.fill(fill).shadow(color: elevated ? .black.opacity(dark ? 0.24 : 0.055) : .clear, radius: dark ? 10 : 8, y: dark ? 4 : 2))
            .overlay(shape.strokeBorder(stroke, lineWidth: elevated && selected ? 0.75 : 0.5))
    }
}

public extension View {
    func xcastCard(selected: Bool = false, tint: Color? = nil, radius: CGFloat = XCastMetrics.cardRadius) -> some View {
        modifier(XCastCardStyle(selected: selected, tint: tint, radius: radius))
    }
    func xcastElevated(cornerRadius: CGFloat = XCastMetrics.cardRadius, highlighted: Bool = false) -> some View {
        modifier(XCastCardStyle(selected: highlighted, radius: cornerRadius, elevated: true))
    }
}
