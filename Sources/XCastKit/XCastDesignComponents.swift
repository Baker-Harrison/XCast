import SwiftUI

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

public struct XCastElevatedModifier: ViewModifier {
    public let cornerRadius: CGFloat
    public let highlighted: Bool
    @Environment(\.colorScheme) private var colorScheme

    public init(cornerRadius: CGFloat = XCastMetrics.cardRadius, highlighted: Bool = false) {
        self.cornerRadius = cornerRadius
        self.highlighted = highlighted
    }

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(
                shape
                    .fill(XCastSurface.elevated(for: colorScheme))
                    .shadow(
                        color: .black.opacity(colorScheme == .dark ? 0.24 : 0.055),
                        radius: colorScheme == .dark ? 10 : 8,
                        y: colorScheme == .dark ? 4 : 2
                    )
            )
            .overlay(
                shape.strokeBorder(
                    highlighted ? XCastSurface.subtleBorder(for: colorScheme) : XCastSurface.hairline(for: colorScheme),
                    lineWidth: highlighted ? 0.75 : 0.5
                )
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
    @Environment(\.colorScheme) private var colorScheme

    public init(symbol: String, color: Color, size: CGFloat = 22, monochrome: Bool = true) {
        self.symbol = symbol
        self.color = color
        self.size = size
        self.monochrome = monochrome
    }

    public var body: some View {
        ZStack {
            Circle()
                .fill(monochrome ? XCastSurface.control(for: colorScheme) : color.opacity(0.14))
            Image(systemName: symbol)
                .font(.system(size: size * 0.46, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(monochrome ? Color.primary : color)
        }
        .frame(width: size, height: size)
    }
}

public struct XCastKeyCap: View {
    public let text: String
    public var compact: Bool = false
    public var inverted: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    public init(_ text: String, compact: Bool = false, inverted: Bool = false) {
        self.text = text
        self.compact = compact
        self.inverted = inverted
    }

    public var body: some View {
        Text(text)
            .font(.system(size: compact ? 10 : 10.5, weight: .semibold, design: .rounded))
            .foregroundStyle(inverted ? XCastSurface.invertedInk(for: colorScheme).opacity(0.85) : XCastSurface.secondaryInk(for: colorScheme))
            .padding(.horizontal, compact ? 5.5 : 6.5)
            .padding(.vertical, compact ? 2 : 2.5)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(inverted ? XCastSurface.invertedInk(for: colorScheme).opacity(0.15) : XCastSurface.control(for: colorScheme))
            )
    }
}

public struct XCastSectionHeader: View {
    public let title: String
    public var trailing: String? = nil
    @Environment(\.colorScheme) private var colorScheme

    public init(_ title: String, trailing: String? = nil) {
        self.title = title
        self.trailing = trailing
    }

    public var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                .lineLimit(1)
            if let trailing {
                Text(trailing)
                    .font(.system(size: 11.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(XCastSurface.mutedInk(for: colorScheme))
            }
            Spacer(minLength: 0)
        }
    }
}

public struct XCastStatusDot: View {
    public let color: Color
    public var size: CGFloat = 6.5

    public init(color: Color, size: CGFloat = 6.5) {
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
            return tint.opacity(selected ? 0.16 : 0.08)
        }
        return selected ? XCastSurface.selectionFill(for: colorScheme) : XCastSurface.elevated(for: colorScheme)
    }

    private var strokeColor: Color {
        if let tint {
            return tint.opacity(selected ? 0.36 : 0.18)
        }
        return selected ? XCastSurface.subtleBorder(for: colorScheme) : XCastSurface.hairline(for: colorScheme)
    }
}

public extension View {
    func xcastCard(selected: Bool = false, tint: Color? = nil, radius: CGFloat = XCastMetrics.cardRadius) -> some View {
        modifier(XCastCardStyle(selected: selected, tint: tint, radius: radius))
    }

    func xcastElevated(cornerRadius: CGFloat = XCastMetrics.cardRadius, highlighted: Bool = false) -> some View {
        modifier(XCastElevatedModifier(cornerRadius: cornerRadius, highlighted: highlighted))
    }

    func xcastGlassSurface(cornerRadius: CGFloat = XCastMetrics.cardRadius, interactive: Bool = false) -> some View {
        modifier(XCastGlassModifier(cornerRadius: cornerRadius, interactive: interactive))
    }

    func xcastGlassCapsule(interactive: Bool = false) -> some View {
        modifier(XCastGlassCapsuleModifier(interactive: interactive))
    }
}
