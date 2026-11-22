import SwiftUI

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
                .fill(monochrome ? Color.primary.opacity(0.08) : color.opacity(0.15))
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(monochrome ? Color.primary.opacity(0.12) : color.opacity(0.28), lineWidth: 0.5)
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
