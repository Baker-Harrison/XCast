import SwiftUI
import XCastKit

struct MetricRow<Details: View>: View {
    let kind: ModuleKind
    var title: String? = nil, fraction: Double? = nil, middle: String? = nil
    let value: String
    var valueSymbol: String? = nil, status: RowStatus = .ok, statusBadge: String? = nil
    @ViewBuilder var details: () -> Details
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 9) {
                    Text(title ?? kind.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                    if let badge = statusBadge, !badge.isEmpty { StatusPill(text: badge, status: status) }
                    Spacer(minLength: 8)
                    if let middle, !middle.isEmpty {
                        Text(middle).font(.system(size: 12.5, weight: .medium)).foregroundStyle(XCastSurface.secondaryInk(for: colorScheme)).lineLimit(1)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let valueSymbol { Image(systemName: valueSymbol).font(.system(size: 24, weight: .medium)).symbolRenderingMode(.multicolor) }
                    Text(value).font(.system(size: 46, weight: .medium)).tracking(-1.4).monospacedDigit()
                        .foregroundStyle(status == .ok ? Color.primary : status.color).lineLimit(1)
                }
                if let fraction { UsageBar(fraction: fraction, color: status == .ok ? XCastStatus.telemetry : status.color, height: 8).padding(.top, 6) }
            }
            VStack(alignment: .leading, spacing: 14) { details() }
        }
        .padding(22).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StatusPill: View {
    let text: String, status: RowStatus
    @Environment(\.colorScheme) private var colorScheme
    private var tint: Color { status == .ok ? Palette.good : status.color }

    var body: some View {
        HStack(spacing: 5) {
            XCastStatusDot(color: tint, size: 5.5)
            Text(text).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(status == .ok ? Color.primary : tint)
        }
        .padding(.horizontal, 9).padding(.vertical, 3)
        .background(Capsule().fill(status == .ok ? XCastSurface.control(for: colorScheme) : tint.opacity(0.16)))
    }
}

enum RowStatus: Equatable {
    case ok, warn, bad
    var color: Color { self == .bad ? Palette.bad : (self == .warn ? Palette.warn : Palette.cpuUser) }
}
