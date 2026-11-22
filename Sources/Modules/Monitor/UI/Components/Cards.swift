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
    @ViewBuilder var details: () -> Details

    @EnvironmentObject private var state: DashboardState
    @State private var hovering = false
    @Environment(\.metricRowLayout) private var layout

    var body: some View {
        switch layout {
        case .collapsible: collapsible
        case .detail: detail
        }
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: kind.symbol)
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
                Text(title ?? kind.title)
                    .font(.system(size: 17, weight: .semibold))
                Spacer(minLength: 8)
                if let middle, fraction == nil {
                    Text(middle).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
                HStack(spacing: 4) {
                    if let valueSymbol {
                        Image(systemName: valueSymbol).font(.system(size: 13)).symbolRenderingMode(.multicolor)
                    }
                    Text(value)
                        .font(.system(size: 17, weight: .semibold).monospacedDigit())
                        .foregroundStyle(status == .ok ? Color.primary : status.color)
                        .lineLimit(1)
                }
                .fixedSize()
            }
            if let fraction { UsageBar(fraction: fraction, color: status.color, height: 7) }
            VStack(alignment: .leading, spacing: 5) { details() }
        }
        .padding(14)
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
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 18)
                    Text(title ?? kind.title)
                        .font(.system(size: 13, weight: open ? .medium : .regular))
                        .frame(width: 92, alignment: .leading)
                    if let fraction {
                        UsageBar(fraction: fraction, color: status.color, height: 6)
                    } else {
                        Text(middle ?? "")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    HStack(spacing: 4) {
                        if let valueSymbol {
                            Image(systemName: valueSymbol).font(.system(size: 11)).symbolRenderingMode(.multicolor)
                        }
                        Text(value)
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(status == .ok ? Color.primary : status.color)
                            .lineLimit(1)
                    }
                    .fixedSize()
                    .frame(minWidth: 52, alignment: .trailing)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(open ? 180 : 0))
                        .opacity(open || hovering ? 1 : 0)
                        .frame(width: 8)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(hovering ? 0.06 : 0)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(open ? "Hide details" : "Show details")

            if open {
                VStack(alignment: .leading, spacing: 4) { details() }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.045)))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5))
                    .padding(.horizontal, 4)
                    .padding(.bottom, 6)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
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
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }
        .font(.system(size: 10.5))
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
        HStack(spacing: 6) {
            Text(label).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 8)
            Text(value).monospacedDigit().lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            if copyable { CopyButton(value: value) }
        }
        .font(.system(size: 11))
    }
}

struct CopyButton: View {
    let value: String
    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
        } label: { Image(systemName: "doc.on.doc").font(.system(size: 8.5)) }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Copy \(value)")
    }
}

struct GroupLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .semibold))
            .tracking(0.5)
            .foregroundStyle(.secondary)
            .padding(.top, 3)
    }
}

struct ProcessIcon: View {
    let pid: pid_t
    var body: some View {
        if let icon = NSRunningApplication(processIdentifier: pid)?.icon {
            Image(nsImage: icon).resizable().frame(width: 12, height: 12)
        } else {
            Image(systemName: "gearshape").font(.system(size: 9)).foregroundStyle(.secondary).frame(width: 12, height: 12)
        }
    }
}

struct CompactProcesses: View {
    let rows: [ProcessRow]
    let metric: (ProcessRow) -> String

    var body: some View {
        VStack(spacing: 2) {
            ForEach(rows) { row in
                HStack(spacing: 5) {
                    ProcessIcon(pid: row.pid)
                    Text(row.name).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 6)
                    Text(metric(row)).monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.system(size: 11))
                .contentShape(Rectangle())
                .contextMenu {
                    Button("Quit \(row.name)") { kill(row.pid, SIGTERM) }
                    Button("Force Quit \(row.name)") { kill(row.pid, SIGKILL) }
                }
            }
        }
    }
}
