import SwiftUI
import AppKit
import XCastKit

enum MetricRowLayout: Sendable {
    case collapsible
    case detail
}

private struct MetricRowLayoutKey: EnvironmentKey {
    static let defaultValue = MetricRowLayout.collapsible
}

extension EnvironmentValues {
    var metricRowLayout: MetricRowLayout {
        get { self[MetricRowLayoutKey.self] }
        set { self[MetricRowLayoutKey.self] = newValue }
    }
}

struct MetricRow<Details: View>: View {
    let kind: ModuleKind
    var title: String? = nil
    var fraction: Double? = nil
    var middle: String? = nil
    let value: String
    var valueSymbol: String? = nil
    var status: RowStatus = .ok
    var statusBadge: String? = nil
    @ViewBuilder var details: () -> Details

    @EnvironmentObject private var state: DashboardState
    @State private var hovering = false
    @Environment(\.metricRowLayout) private var layout
    @Environment(\.colorScheme) private var colorScheme

    private var barColor: Color {
        status == .ok ? XCastStatus.telemetry : status.color
    }

    var body: some View {
        switch layout {
        case .collapsible: collapsible
        case .detail: detail
        }
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 9) {
                    Text(title ?? kind.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                    if let badge = statusBadge, !badge.isEmpty {
                        StatusPill(text: badge, status: status)
                    }
                    Spacer(minLength: 8)
                    if let middle, !middle.isEmpty {
                        Text(middle)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                            .lineLimit(1)
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let valueSymbol {
                        Image(systemName: valueSymbol)
                            .font(.system(size: 24, weight: .medium))
                            .symbolRenderingMode(.multicolor)
                    }
                    Text(value)
                        .font(.system(size: 46, weight: .medium))
                        .tracking(-1.4)
                        .monospacedDigit()
                        .foregroundStyle(status == .ok ? Color.primary : status.color)
                        .lineLimit(1)
                }

                if let fraction {
                    UsageBar(fraction: fraction, color: barColor, height: 8)
                        .padding(.top, 6)
                }
            }

            VStack(alignment: .leading, spacing: 14) {
                details()
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var collapsible: some View {
        let open = state.expanded.contains(kind)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy(duration: 0.16, extraBounce: 0)) {
                    state.toggle(kind)
                }
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: kind.symbol)
                        .font(.system(size: 14, weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(open ? Color.primary : XCastSurface.secondaryInk(for: colorScheme))
                        .frame(width: 20)
                    Text(title ?? kind.title)
                        .font(.system(size: 13.5, weight: open ? .semibold : .medium))
                        .foregroundStyle(.primary)
                        .frame(width: 90, alignment: .leading)
                    if let fraction {
                        UsageBar(fraction: fraction, color: barColor, height: 6)
                    } else {
                        Text(middle ?? "")
                            .font(.system(size: 12.5))
                            .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    HStack(spacing: 4) {
                        if let valueSymbol {
                            Image(systemName: valueSymbol)
                                .font(.system(size: 12))
                                .symbolRenderingMode(.multicolor)
                        }
                        Text(value)
                            .font(.system(size: 14, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(status == .ok ? Color.primary : status.color)
                            .lineLimit(1)
                    }
                    .fixedSize()
                    .frame(minWidth: 56, alignment: .trailing)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(XCastSurface.mutedInk(for: colorScheme))
                        .rotationEffect(.degrees(open ? 180 : 0))
                        .opacity(open || hovering ? 1 : 0.45)
                        .frame(width: 10)
                }
                .padding(.horizontal, 12)
                .frame(height: 46)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(hovering ? XCastSurface.hoverFill(for: colorScheme) : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(open ? "Hide details" : "Show details")

            if open {
                VStack(alignment: .leading, spacing: 12) {
                    details()
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .xcastElevated(cornerRadius: 14)
                .padding(.horizontal, 6)
                .padding(.top, 2)
                .padding(.bottom, 8)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

struct StatusPill: View {
    let text: String
    let status: RowStatus
    @Environment(\.colorScheme) private var colorScheme

    private var tint: Color {
        switch status {
        case .ok: return Palette.good
        case .warn: return Palette.warn
        case .bad: return Palette.bad
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            XCastStatusDot(color: tint, size: 5.5)
            Text(text)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(status == .ok ? Color.primary : tint)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(
            Capsule()
                .fill(status == .ok ? XCastSurface.control(for: colorScheme) : tint.opacity(0.16))
        )
    }
}

enum RowStatus: Equatable {
    case ok, warn, bad
    var color: Color {
        switch self {
        case .ok: return Palette.cpuUser
        case .warn: return Palette.warn
        case .bad: return Palette.bad
        }
    }
}
