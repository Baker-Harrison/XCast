import AppKit
import SwiftUI
import XCastKit

extension ResultRow: @MainActor Equatable {
    static func == (lhs: ResultRow, rhs: ResultRow) -> Bool {
        lhs.isSelected == rhs.isSelected && lhs.compact == rhs.compact
            && lhs.item.id == rhs.item.id && lhs.item.title == rhs.item.title
            && lhs.item.subtitle == rhs.item.subtitle && lhs.item.accessory == rhs.item.accessory
            && lhs.item.icon == rhs.item.icon && lhs.item.style == rhs.item.style
    }
}

struct ResultRow: View {
    let item: ResultItem
    let isSelected: Bool
    var compact = false

    var accessibilityDescription: String {
        [item.title, item.subtitle, item.accessory].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var body: some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityDescription)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private var content: some View {
        switch item.style {
        case let .calculation(expression, expressionCaption, resultCaption) where !compact:
            CalculationCard(expression: expression, result: item.title,
                            expressionCaption: expressionCaption, resultCaption: resultCaption,
                            isSelected: isSelected)
        case let .metric(value, caption, symbol, color) where !compact:
            MetricCard(value: value, caption: caption, title: item.title, subtitle: item.subtitle,
                       symbol: symbol, color: color, isSelected: isSelected)
        default:
            standardRow
        }
    }

    private var standardRow: some View {
        HStack(spacing: 10) {
            IconView(icon: item.icon, size: 22)
            Text(item.title)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .layoutPriority(1)
            if let subtitle = item.subtitle, !compact {
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let accessory = item.accessory {
                Text(accessory)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 40)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.primary.opacity(0.11) : Color.clear)
        )
    }
}

struct CalculationCard: View {
    let expression: String
    let result: String
    let expressionCaption: String
    let resultCaption: String
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 0) {
            side(text: expression, caption: expressionCaption, weight: .regular, primary: false)
            Image(systemName: "arrow.right")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 44)
            side(text: result, caption: resultCaption, weight: .semibold, primary: true)
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .frame(height: 104)
        .background(cardBackground)
        .overlay(cardBorder)
        .padding(.vertical, 2)
    }

    private func side(text: String, caption: String, weight: Font.Weight, primary: Bool) -> some View {
        VStack(spacing: 8) {
            Text(text)
                .font(.system(size: 30, weight: weight, design: .rounded))
                .foregroundStyle(primary ? Color.primary : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .textSelection(.enabled)
            Text(caption)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
    }

    private var cardBackground: some View {
        let fill: Color = isSelected ? Color.orange.opacity(0.16) : Color.primary.opacity(0.05)
        return RoundedRectangle(cornerRadius: 10, style: .continuous).fill(fill)
    }

    private var cardBorder: some View {
        let stroke: Color = isSelected ? Color.orange.opacity(0.55) : Color.primary.opacity(0.08)
        return RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(stroke, lineWidth: 1)
    }
}

struct MetricCard: View {
    let value: String
    let caption: String
    let title: String
    let subtitle: String?
    let symbol: String
    let color: Color
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 16) {
            IconView(icon: .symbol(symbol, color), size: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 4) {
                Text(value)
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(caption)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .frame(height: 84)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? color.opacity(0.16) : Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? color.opacity(0.55) : Color.primary.opacity(0.08), lineWidth: 1)
        )
        .padding(.vertical, 2)
    }
}

struct IconView: View {
    let icon: ItemIcon
    var size: CGFloat = 22

    var body: some View {
        switch icon {
        case .file(let path):
            Image(nsImage: IconCache.icon(forPath: path))
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        case .symbol(let name, let color):
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .fill(color.gradient)
                Image(systemName: name)
                    .font(.system(size: size * 0.52, weight: .semibold))
                    .foregroundColor(.white)
            }
            .frame(width: size, height: size)
        case .text(let text):
            Text(text)
                .font(.system(size: size * 0.82))
                .frame(width: size, height: size)
        case .preview(let path):
            FilePreviewView(path: path, size: size, cornerRadius: size * 0.18)
                .frame(width: size, height: size)
        }
    }
}
