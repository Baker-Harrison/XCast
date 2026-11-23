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
        if case .card(_, let height, let build) = item.style, !compact {
            build(isSelected)
                .frame(maxWidth: .infinity)
                .frame(height: height)
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityDescription)
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        }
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
                .font(.system(size: 13.5, weight: isSelected ? .medium : .regular))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .layoutPriority(1)
            if let subtitle = item.subtitle, !subtitle.isEmpty, !compact {
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 10)
            if let accessory = item.accessory, !accessory.isEmpty {
                accessoryView(accessory)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: ListMetrics.standardRowHeight)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                    )
            }
        }
    }

    @ViewBuilder
    private func accessoryView(_ accessory: String) -> some View {
        if accessory == "Running" {
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.green.opacity(0.85))
                    .frame(width: 5.5, height: 5.5)
                Text("Running")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        } else {
            Text(accessory)
                .font(.system(size: 11.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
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
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.tertiary)
                .frame(width: 36)
            side(text: result, caption: resultCaption, weight: .semibold, primary: true)
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .frame(height: 100)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? Color.primary.opacity(0.09) : Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? Color.primary.opacity(0.16) : Color.primary.opacity(0.07), lineWidth: 0.75)
        )
        .padding(.vertical, 2)
    }

    private func side(text: String, caption: String, weight: Font.Weight, primary: Bool) -> some View {
        VStack(spacing: 6) {
            Text(text)
                .font(.system(size: 28, weight: weight, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(primary ? Color.primary : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.45)
                .textSelection(.enabled)
            Text(caption)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Color.primary.opacity(0.06)))
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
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
        HStack(spacing: 14) {
            XCastIconBadge(symbol: symbol, color: color, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 2) {
                Text(value)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                Text(caption)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .frame(height: 80)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? Color.primary.opacity(0.09) : Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? color.opacity(0.35) : Color.primary.opacity(0.07), lineWidth: 0.75)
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
            XCastIconBadge(symbol: name, color: color, size: size, monochrome: color == .gray || color == .black)
        case .text(let text):
            Text(text)
                .font(.system(size: size * 0.82))
                .frame(width: size, height: size)
        case .preview(let path):
            FilePreviewView(path: path, size: size, cornerRadius: size * 0.2)
                .frame(width: size, height: size)
        }
    }
}
