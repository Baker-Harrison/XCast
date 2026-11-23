import AppKit
import SwiftUI

public enum XCastMetrics {
    public static let launcherSize = CGSize(width: 780, height: 520)
    public static let cornerRadius: CGFloat = 16
    public static let cardRadius: CGFloat = 10
    public static let pillRadius: CGFloat = 8
    public static let headerHeight: CGFloat = 50
    public static let footerHeight: CGFloat = 34
}

public enum XCastAccent {
    public static let recording = Color(red: 0.96, green: 0.27, blue: 0.25)
    public static let focus = Color(red: 0.93, green: 0.30, blue: 0.38)
    public static let breakTint = Color(red: 0.14, green: 0.72, blue: 0.58)
    public static let awake = Color(red: 0.95, green: 0.62, blue: 0.14)
    public static let media = Color(red: 0.12, green: 0.78, blue: 0.42)
    public static let monitor = Color(red: 0.24, green: 0.64, blue: 0.96)
    public static let windows = Color(red: 0.22, green: 0.70, blue: 0.86)
}

@MainActor
public final class XCastSurfaceView: NSVisualEffectView {
    public var surfaceCornerRadius: CGFloat

    public init(frame frameRect: NSRect, cornerRadius: CGFloat = XCastMetrics.cornerRadius) {
        self.surfaceCornerRadius = cornerRadius
        super.init(frame: frameRect)
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        updateBorderColor()
    }

    public required init?(coder: NSCoder) { nil }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBorderColor()
    }

    private func updateBorderColor() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.borderColor = (isDark ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.10)).cgColor
    }
}

public struct XCastIconBadge: View {
    public let symbol: String
    public let color: Color
    public var size: CGFloat = 22
    public var monochrome: Bool = false

    public init(symbol: String, color: Color, size: CGFloat = 22, monochrome: Bool = false) {
        self.symbol = symbol
        self.color = color
        self.size = size
        self.monochrome = monochrome
    }

    private var cornerRadius: CGFloat {
        max(5, (size * 0.26).rounded())
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(monochrome ? Color.primary.opacity(0.08) : color.opacity(0.14))
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(monochrome ? Color.primary.opacity(0.12) : color.opacity(0.26), lineWidth: 0.5)
            Image(systemName: symbol)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(monochrome ? Color.primary.opacity(0.85) : color)
        }
        .frame(width: size, height: size)
    }
}

public struct XCastKeyCap: View {
    public let text: String
    public var compact: Bool = false

    public init(_ text: String, compact: Bool = false) {
        self.text = text
        self.compact = compact
    }

    public var body: some View {
        Text(text)
            .font(.system(size: compact ? 10.5 : 11, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .padding(.horizontal, compact ? 5 : 6)
            .padding(.vertical, compact ? 1.5 : 2.5)
            .background(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(Color.primary.opacity(0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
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
                    .strokeBorder(strokeColor, lineWidth: selected ? 0.75 : 0.5)
            )
    }

    private var fillColor: Color {
        if let tint {
            return tint.opacity(selected ? 0.16 : 0.08)
        }
        return Color.primary.opacity(selected ? 0.095 : 0.045)
    }

    private var strokeColor: Color {
        if let tint {
            return tint.opacity(selected ? 0.42 : 0.22)
        }
        return Color.primary.opacity(selected ? 0.16 : 0.08)
    }
}

public extension View {
    func xcastCard(selected: Bool = false, tint: Color? = nil, radius: CGFloat = XCastMetrics.cardRadius) -> some View {
        modifier(XCastCardStyle(selected: selected, tint: tint, radius: radius))
    }
}
