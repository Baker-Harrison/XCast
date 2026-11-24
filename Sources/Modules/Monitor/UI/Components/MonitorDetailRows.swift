import AppKit
import SwiftUI
import XCastKit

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
    @Environment(\.metricRowLayout) private var layout
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if !items.isEmpty {
            let content = HStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 {
                        XCastHairline(.vertical)
                            .frame(height: layout == .detail ? 32 : 26)
                            .padding(.horizontal, layout == .detail ? 16 : 10)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.label)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                            .lineLimit(1)
                        Text(item.value)
                            .font(.system(size: layout == .detail ? 17 : 14.5, weight: .semibold))
                            .tracking(-0.3)
                            .monospacedDigit()
                            .foregroundStyle(item.tint ?? Color.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if layout == .detail {
                content
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .xcastElevated(cornerRadius: 14)
            } else {
                content
            }
        }
    }
}

struct LegendItem: View {
    let color: Color
    let label: String
    let value: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
            Text(value).monospacedDigit().foregroundStyle(.primary)
        }
        .font(.system(size: 11.5, weight: .medium))
        .lineLimit(1)
        .fixedSize()
    }
}

struct Row: View {
    let label: String
    let value: String
    var copyable = false
    @Environment(\.colorScheme) private var colorScheme

    init(_ label: String, _ value: String, copyable: Bool = false) {
        self.label = label
        self.value = value
        self.copyable = copyable
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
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
        .font(.system(size: 12.5, weight: .medium))
        .padding(.vertical, 2)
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
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(copied ? Palette.good : Color.secondary)
        }
        .buttonStyle(.plain)
        .help("Copy \(value)")
    }
}

struct GroupLabel: View {
    let text: String
    @Environment(\.colorScheme) private var colorScheme
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
            .padding(.top, 4)
    }
}

struct ProcessIcon: View {
    let pid: pid_t
    var body: some View {
        if let icon = NSRunningApplication(processIdentifier: pid)?.icon {
            Image(nsImage: icon).resizable().interpolation(.high).frame(width: 20, height: 20)
        } else {
            Image(systemName: "app.dashed")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
        }
    }
}

struct CompactProcesses: View {
    let rows: [ProcessRow]
    let metric: (ProcessRow) -> String
    @Environment(\.metricRowLayout) private var layout
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let visible = Array(rows.prefix(5))
        if visible.isEmpty {
            Text("No active apps")
                .font(.system(size: 12.5))
                .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
        } else {
            let list = VStack(spacing: 0) {
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, row in
                    if index > 0 {
                        XCastHairline()
                            .padding(.leading, 30)
                    }
                    HStack(spacing: 10) {
                        ProcessIcon(pid: row.pid)
                        Text(row.name)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 8)
                        Text(metric(row))
                            .font(.system(size: 13, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                    }
                    .padding(.vertical, layout == .detail ? 9 : 6)
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button("Quit \(row.name)") { kill(row.pid, SIGTERM) }
                        Button("Force Quit \(row.name)") { kill(row.pid, SIGKILL) }
                    }
                }
            }

            if layout == .detail {
                list
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                    .xcastElevated(cornerRadius: 14)
            } else {
                list
            }
        }
    }
}
