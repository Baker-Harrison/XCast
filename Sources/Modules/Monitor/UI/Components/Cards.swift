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
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(title ?? kind.title)
                            .font(.system(size: 16, weight: .semibold))
                            .tracking(-0.2)
                            .foregroundStyle(.primary)
                        if let badge = statusBadge, !badge.isEmpty {
                            StatusPill(text: badge, status: status)
                        }
                    }
                    if let middle, !middle.isEmpty {
                        Text(middle)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 12)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let valueSymbol {
                        Image(systemName: valueSymbol)
                            .font(.system(size: 18, weight: .medium))
                            .symbolRenderingMode(.multicolor)
                    }
                    Text(value)
                        .font(.system(size: 34, weight: .semibold))
                        .tracking(-0.8)
                        .monospacedDigit()
                        .foregroundStyle(status == .ok ? Color.primary : status.color)
                        .lineLimit(1)
                }
                .fixedSize()
            }

            if let fraction {
                UsageBar(fraction: fraction, color: barColor, height: 4)
            }

            VStack(alignment: .leading, spacing: 14) {
                details()
            }
        }
        .padding(20)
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
                HStack(spacing: 10) {
                    Image(systemName: kind.symbol)
                        .font(.system(size: 13, weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(open ? .primary : .secondary)
                        .frame(width: 18)
                    Text(title ?? kind.title)
                        .font(.system(size: 13, weight: open ? .semibold : .regular))
                        .foregroundStyle(.primary)
                        .frame(width: 90, alignment: .leading)
                    if let fraction {
                        UsageBar(fraction: fraction, color: barColor, height: 4)
                    } else {
                        Text(middle ?? "")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    HStack(spacing: 4) {
                        if let valueSymbol {
                            Image(systemName: valueSymbol)
                                .font(.system(size: 11))
                                .symbolRenderingMode(.multicolor)
                        }
                        Text(value)
                            .font(.system(size: 13, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(status == .ok ? Color.primary : status.color)
                            .lineLimit(1)
                    }
                    .fixedSize()
                    .frame(minWidth: 54, alignment: .trailing)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(open ? 180 : 0))
                        .opacity(open || hovering ? 1 : 0)
                        .frame(width: 10)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: XCastMetrics.controlRadius, style: .continuous)
                        .fill(hovering ? XCastSurface.hoverFill(for: colorScheme) : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(open ? "Hide details" : "Show details")

            if open {
                VStack(alignment: .leading, spacing: 10) {
                    XCastHairline()
                    details()
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

struct StatusPill: View {
    let text: String
    let status: RowStatus

    private var tint: Color {
        switch status {
        case .ok: return Palette.good
        case .warn: return Palette.warn
        case .bad: return Palette.bad
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            XCastStatusDot(color: tint, size: 5)
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(status == .ok ? .secondary : tint)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2.5)
        .background(Capsule().fill(tint.opacity(status == .ok ? 0.10 : 0.14)))
    }
}

struct StatItem: Identifiable {
    let id: String
    let label: String
    let value: String
    var tint: Color? = nil

    init(_ label: String, _ value: String, tint: Color? = nil) {
        self.id = label
        self.label = label
        self.value = value
        self.tint = tint
    }
}

struct StatStrip: View {
    let items: [StatItem]

    var body: some View {
        if !items.isEmpty {
            HStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 {
                        XCastHairline(.vertical)
                            .frame(height: 28)
                            .padding(.horizontal, 14)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.label)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                        Text(item.value)
                            .font(.system(size: 15, weight: .semibold))
                            .tracking(-0.2)
                            .monospacedDigit()
                            .foregroundStyle(item.tint ?? Color.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.vertical, 2)
        }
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

struct LegendItem: View {
    let color: Color
    let label: String
    let value: String
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 5.5, height: 5.5)
            Text(label).foregroundStyle(.tertiary)
            Text(value).monospacedDigit().foregroundStyle(.primary.opacity(0.86))
        }
        .font(.system(size: 11, weight: .medium))
        .lineLimit(1)
        .fixedSize()
    }
}

struct Row: View {
    let label: String
    let value: String
    var copyable = false

    init(_ label: String, _ value: String, copyable: Bool = false) {
        self.label = label
        self.value = value
        self.copyable = copyable
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(value)
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            if copyable { CopyButton(value: value) }
        }
        .font(.system(size: 12))
        .padding(.vertical, 1)
    }
}

struct CopyButton: View {
    let value: String
    @State private var copied = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
            withAnimation(.easeOut(duration: 0.12)) { copied = true }
            MainThread.after(1.2) { withAnimation(.easeOut(duration: 0.15)) { copied = false } }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(copied ? Palette.good : Color.secondary)
        }
        .buttonStyle(.plain)
        .help("Copy \(value)")
    }
}

struct GroupLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.2)
            .foregroundStyle(.tertiary)
            .padding(.top, 6)
    }
}

struct ProcessIcon: View {
    let pid: pid_t
    var body: some View {
        if let icon = NSRunningApplication(processIdentifier: pid)?.icon {
            Image(nsImage: icon).resizable().interpolation(.high).frame(width: 18, height: 18)
        } else {
            Image(systemName: "app.dashed")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .frame(width: 18, height: 18)
        }
    }
}

struct CompactProcesses: View {
    let rows: [ProcessRow]
    let metric: (ProcessRow) -> String

    var body: some View {
        let visible = Array(rows.prefix(5))
        if visible.isEmpty {
            Text("No active apps")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, row in
                    if index > 0 {
                        XCastHairline()
                    }
                    HStack(spacing: 9) {
                        ProcessIcon(pid: row.pid)
                        Text(row.name)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 8)
                        Text(metric(row))
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button("Quit \(row.name)") { kill(row.pid, SIGTERM) }
                        Button("Force Quit \(row.name)") { kill(row.pid, SIGKILL) }
                    }
                }
            }
        }
    }
}
