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
    @Environment(\.colorScheme) private var colorScheme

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
        HStack(spacing: 12) {
            IconView(icon: item.icon, size: 24)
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
        .padding(.horizontal, 12)
        .frame(height: ListMetrics.standardRowHeight)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: XCastMetrics.pillRadius, style: .continuous)
                    .fill(XCastSurface.selectionFill(for: colorScheme))
                    .overlay(
                        RoundedRectangle(cornerRadius: XCastMetrics.pillRadius, style: .continuous)
                            .strokeBorder(XCastSurface.hairline(for: colorScheme), lineWidth: 0.5)
                    )
            }
        }
    }

    @ViewBuilder
    private func accessoryView(_ accessory: String) -> some View {
        if accessory == "Running" {
            HStack(spacing: 6) {
                XCastStatusDot(color: XCastStatus.nominal, size: 5.5)
                Text("Running")
                    .font(.system(size: 11.5, weight: .medium))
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
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 0) {
            side(text: expression, caption: expressionCaption, weight: .regular, primary: false)
            XCastHairline(.vertical)
                .padding(.vertical, 18)
            side(text: result, caption: resultCaption, weight: .semibold, primary: true)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 102)
        .background(
            RoundedRectangle(cornerRadius: XCastMetrics.cardRadius, style: .continuous)
                .fill(isSelected ? XCastSurface.selectionFill(for: colorScheme) : XCastSurface.wellFill(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: XCastMetrics.cardRadius, style: .continuous)
                .strokeBorder(isSelected ? XCastSurface.subtleBorder(for: colorScheme) : XCastSurface.hairline(for: colorScheme), lineWidth: 0.5)
        )
        .padding(.vertical, 3)
    }

    private func side(text: String, caption: String, weight: Font.Weight, primary: Bool) -> some View {
        VStack(spacing: 5) {
            Text(text)
                .font(.system(size: 30, weight: weight))
                .tracking(-0.6)
                .monospacedDigit()
                .foregroundStyle(primary ? Color.primary : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.45)
                .textSelection(.enabled)
            Text(caption)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 18)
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
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 2) {
                Text(value)
                    .font(.system(size: 28, weight: .semibold))
                    .tracking(-0.6)
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                Text(caption)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .frame(height: 82)
        .background(
            RoundedRectangle(cornerRadius: XCastMetrics.cardRadius, style: .continuous)
                .fill(isSelected ? XCastSurface.selectionFill(for: colorScheme) : XCastSurface.wellFill(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: XCastMetrics.cardRadius, style: .continuous)
                .strokeBorder(isSelected ? XCastSurface.subtleBorder(for: colorScheme) : XCastSurface.hairline(for: colorScheme), lineWidth: 0.5)
        )
        .padding(.vertical, 3)
    }
}

struct IconView: View {
    let icon: ItemIcon
    var size: CGFloat = 24

    var body: some View {
        switch icon {
        case .file(let path):
            Image(nsImage: IconCache.icon(forPath: path))
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        case .symbol(let name, _):
            Image(systemName: name)
                .font(.system(size: size * 0.62, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
        case .text(let text):
            Text(text)
                .font(.system(size: size * 0.82))
                .frame(width: size, height: size)
        case .preview(let path):
            FilePreviewView(path: path, size: size, cornerRadius: size * 0.22)
                .frame(width: size, height: size)
        }
    }
}
