import AppKit
import SwiftUI

public enum XCastMetrics {
    public static let launcherSize = CGSize(width: 780, height: 540)
    public static let cornerRadius: CGFloat = 22
    public static let popoverRadius: CGFloat = 20
    public static let cardRadius: CGFloat = 14
    public static let pillRadius: CGFloat = 10
    public static let controlRadius: CGFloat = 8
    public static let headerHeight: CGFloat = 56
    public static let footerHeight: CGFloat = 38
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
    public static func selectionFill(for scheme: ColorScheme) -> Color {
        Color.primary.opacity(scheme == .dark ? 0.10 : 0.075)
    }

    public static func hoverFill(for scheme: ColorScheme) -> Color {
        Color.primary.opacity(scheme == .dark ? 0.065 : 0.045)
    }

    public static func wellFill(for scheme: ColorScheme) -> Color {
        Color.primary.opacity(scheme == .dark ? 0.045 : 0.032)
    }

    public static func hairline(for scheme: ColorScheme) -> Color {
        Color.primary.opacity(scheme == .dark ? 0.10 : 0.085)
    }

    public static func subtleBorder(for scheme: ColorScheme) -> Color {
        Color.primary.opacity(scheme == .dark ? 0.13 : 0.095)
    }
}

@MainActor
public final class XCastSurfaceView: NSView {
    public var surfaceCornerRadius: CGFloat
    private let contentContainer = NSView()
    private weak var fallbackVisualEffect: NSVisualEffectView?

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
            updateFallbackBorder()
        }
    }

    public required init?(coder: NSCoder) { nil }

    public override func addSubview(_ view: NSView) {
        contentContainer.addSubview(view)
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateFallbackBorder()
    }

    private func updateFallbackBorder() {
        guard let fallbackVisualEffect else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        fallbackVisualEffect.layer?.borderColor = (isDark ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.10)).cgColor
    }
}

public struct XCastHairline: View {
    public var axis: Axis = .horizontal
    @Environment(\.colorScheme) private var colorScheme

    public init(_ axis: Axis = .horizontal) {
        self.axis = axis
    }

    public var body: some View {
        Rectangle()
            .fill(XCastSurface.hairline(for: colorScheme))
            .frame(
                width: axis == .vertical ? 0.5 : nil,
                height: axis == .horizontal ? 0.5 : nil
            )
    }
}

public struct XCastGlassModifier: ViewModifier {
    public let cornerRadius: CGFloat
    public let interactive: Bool
    @Environment(\.colorScheme) private var colorScheme

    public init(cornerRadius: CGFloat = XCastMetrics.cardRadius, interactive: Bool = false) {
        self.cornerRadius = cornerRadius
        self.interactive = interactive
    }

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            if interactive {
                content.glassEffect(.regular.interactive(), in: shape)
            } else {
                content.glassEffect(.regular, in: shape)
            }
        } else {
            content
                .background(shape.fill(.regularMaterial))
                .overlay(shape.strokeBorder(XCastSurface.subtleBorder(for: colorScheme), lineWidth: 0.5))
        }
    }
}

public struct XCastGlassCapsuleModifier: ViewModifier {
    public let interactive: Bool
    @Environment(\.colorScheme) private var colorScheme

    public init(interactive: Bool = false) {
        self.interactive = interactive
    }

    public func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            if interactive {
                content.glassEffect(.regular.interactive(), in: Capsule())
            } else {
                content.glassEffect(.regular, in: Capsule())
            }
        } else {
            content
                .background(Capsule().fill(.regularMaterial))
                .overlay(Capsule().strokeBorder(XCastSurface.subtleBorder(for: colorScheme), lineWidth: 0.5))
        }
    }
}

public struct XCastIconBadge: View {
    public let symbol: String
    public let color: Color
    public var size: CGFloat = 22
    public var monochrome: Bool = true

    public init(symbol: String, color: Color, size: CGFloat = 22, monochrome: Bool = true) {
        self.symbol = symbol
        self.color = color
        self.size = size
        self.monochrome = monochrome
    }

    private var cornerRadius: CGFloat {
        max(6, (size * 0.28).rounded())
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(monochrome ? Color.primary.opacity(0.06) : color.opacity(0.12))
            Image(systemName: symbol)
                .font(.system(size: size * 0.48, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(monochrome ? Color.primary.opacity(0.82) : color)
        }
        .frame(width: size, height: size)
    }
}

public struct XCastKeyCap: View {
    public let text: String
    public var compact: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    public init(_ text: String, compact: Bool = false) {
        self.text = text
        self.compact = compact
    }

    public var body: some View {
        Text(text)
            .font(.system(size: compact ? 10 : 10.5, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .padding(.horizontal, compact ? 5.5 : 6.5)
            .padding(.vertical, compact ? 2 : 2.5)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(XCastSurface.hoverFill(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(XCastSurface.hairline(for: colorScheme), lineWidth: 0.5)
            )
    }
}

public struct XCastSectionHeader: View {
    public let title: String
    public var trailing: String? = nil

    public init(_ title: String, trailing: String? = nil) {
        self.title = title
        self.trailing = trailing
    }

    public var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
            if let trailing {
                Text(trailing)
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.quaternary)
            }
            Spacer(minLength: 0)
        }
    }
}

public struct XCastStatusDot: View {
    public let color: Color
    public var size: CGFloat = 6

    public init(color: Color, size: CGFloat = 6) {
        self.color = color
        self.size = size
    }

    public var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
    }
}

public struct XCastCardStyle: ViewModifier {
    public var selected: Bool
    public var tint: Color?
    public var radius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    public init(selected: Bool = false, tint: Color? = nil, radius: CGFloat = XCastMetrics.cardRadius) {
        self.selected = selected
        self.tint = tint
        self.radius = radius
    }

    public func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(fillColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(strokeColor, lineWidth: 0.5)
            )
    }

    private var fillColor: Color {
        if let tint {
            return tint.opacity(selected ? 0.14 : 0.07)
        }
        return selected ? XCastSurface.selectionFill(for: colorScheme) : XCastSurface.wellFill(for: colorScheme)
    }

    private var strokeColor: Color {
        if let tint {
            return tint.opacity(selected ? 0.34 : 0.16)
        }
        return selected ? XCastSurface.subtleBorder(for: colorScheme) : XCastSurface.hairline(for: colorScheme)
    }
}

public extension View {
    func xcastCard(selected: Bool = false, tint: Color? = nil, radius: CGFloat = XCastMetrics.cardRadius) -> some View {
        modifier(XCastCardStyle(selected: selected, tint: tint, radius: radius))
    }

    func xcastGlassSurface(cornerRadius: CGFloat = XCastMetrics.cardRadius, interactive: Bool = false) -> some View {
        modifier(XCastGlassModifier(cornerRadius: cornerRadius, interactive: interactive))
    }

    func xcastGlassCapsule(interactive: Bool = false) -> some View {
        modifier(XCastGlassCapsuleModifier(interactive: interactive))
    }
}
