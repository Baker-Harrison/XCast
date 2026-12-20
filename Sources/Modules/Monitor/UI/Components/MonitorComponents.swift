import AppKit
import SwiftUI
import XCastKit

enum Palette {
    static let cpuUser = XCastStatus.telemetry, cpuSystem = Color(red: 0.92, green: 0.36, blue: 0.34), gpu = Color(red: 0.55, green: 0.45, blue: 0.95)
    static let memApp = XCastStatus.telemetry, memWired = Color(red: 0.92, green: 0.42, blue: 0.36), memCompressed = Color(red: 0.68, green: 0.48, blue: 0.92), memCached = Color(red: 0.46, green: 0.68, blue: 0.88)
    static let netIn = XCastStatus.telemetry, netOut = Color(red: 0.92, green: 0.56, blue: 0.32), good = XCastStatus.nominal, warn = XCastStatus.elevated, bad = XCastStatus.critical
}

enum RowStatus: Equatable {
    case ok, warn, bad
    var color: Color { self == .bad ? Palette.bad : (self == .warn ? Palette.warn : Palette.cpuUser) }
}

struct MetricRow<Details: View>: View {
    let kind: ModuleKind; var title: String? = nil, fraction: Double? = nil, middle: String? = nil
    let value: String; var valueSymbol: String? = nil, status: RowStatus = .ok, statusBadge: String? = nil
    @ViewBuilder var details: () -> Details

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 9) {
                    Text(title ?? kind.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(XCastSurface.secondaryInk)
                    if let badge = statusBadge, !badge.isEmpty {
                        let tint = status == .ok ? Palette.good : status.color
                        HStack(spacing: 5) {
                            XCastStatusDot(color: tint, size: 5.5)
                            Text(badge).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(status == .ok ? Color.primary : tint)
                        }.padding(.horizontal, 9).padding(.vertical, 3).background(Capsule().fill(status == .ok ? XCastSurface.control : tint.opacity(0.16)))
                    }
                    Spacer(minLength: 8)
                    if let middle, !middle.isEmpty { Text(middle).font(.system(size: 12.5, weight: .medium)).foregroundStyle(XCastSurface.secondaryInk).lineLimit(1) }
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let valueSymbol { Image(systemName: valueSymbol).font(.system(size: 24, weight: .medium)).symbolRenderingMode(.multicolor) }
                    Text(value).font(.system(size: 46, weight: .medium)).tracking(-1.4).monospacedDigit().foregroundStyle(status == .ok ? Color.primary : status.color).lineLimit(1)
                }
                if let fraction { SegmentBar(segments: [(fraction, status == .ok ? XCastStatus.telemetry : status.color)], height: 8).padding(.top, 6) }
            }
            VStack(alignment: .leading, spacing: 14) { details() }
        }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct GraphSeries { var values: [Double]; var color: Color }

struct AreaGraph: View {
    var series: [GraphSeries], maxValue: Double? = nil, capacity = 90, stacked = false, showGrid = true, showLiveDot = false

    var body: some View {
        Canvas { ctx, size in
            let insetY: CGFloat = showLiveDot ? 7 : 3, drawH = max(size.height - insetY * 2, 1), drawW = max(size.width - (showLiveDot ? 7 : 0), 1)
            if showGrid {
                for i in 1..<4 {
                    let y = insetY + drawH * CGFloat(i) / 4
                    var p = Path(); p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
                    ctx.stroke(p, with: .color(.primary.opacity(0.065)), style: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                }
            }
            let n = series.map(\.values.count).max() ?? 0; guard n > 1 else { return }
            func val(_ xs: [Double], _ i: Int) -> Double { let j = i - (n - xs.count); return j >= 0 && j < xs.count ? xs[j] : 0 }
            let peak = stacked ? (0..<n).map { i in series.reduce(0) { $0 + val($1.values, i) } }.max() ?? 0 : (series.flatMap(\.values).max() ?? 0)
            let top = max(maxValue ?? (peak * 1.15), 0.0001), step = drawW / CGFloat(max(capacity - 1, 1))
            var baseline = [Double](repeating: 0, count: n)
            for s in series {
                let upper = (0..<n).map { baseline[$0] + val(s.values, $0) }
                let pts = (0..<n).map { CGPoint(x: drawW - CGFloat(n - 1 - $0) * step, y: insetY + drawH - CGFloat(min(upper[$0], top) / top) * drawH) }
                let basePts = (0..<n).map { CGPoint(x: pts[$0].x, y: insetY + drawH - CGFloat(min(baseline[$0], top) / top) * drawH) }
                var curve = Path(); curve.move(to: pts[0])
                if pts.count == 2 { curve.addLine(to: pts[1]) }
                else {
                    for i in 1..<(pts.count - 1) { curve.addQuadCurve(to: CGPoint(x: (pts[i].x + pts[i + 1].x) * 0.5, y: (pts[i].y + pts[i + 1].y) * 0.5), control: pts[i]) }
                    curve.addLine(to: pts[pts.count - 1])
                }
                var area = curve
                for i in stride(from: n - 1, through: 0, by: -1) { area.addLine(to: basePts[i]) }
                area.closeSubpath()
                ctx.fill(area, with: .linearGradient(Gradient(colors: [s.color.opacity(0.32), s.color.opacity(0.01)]), startPoint: CGPoint(x: 0, y: insetY), endPoint: CGPoint(x: 0, y: size.height)))
                ctx.stroke(curve, with: .color(s.color), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                if showLiveDot, let last = pts.last {
                    ctx.fill(Path(ellipseIn: CGRect(x: last.x - 6, y: last.y - 6, width: 12, height: 12)), with: .color(s.color.opacity(0.24)))
                    ctx.fill(Path(ellipseIn: CGRect(x: last.x - 3, y: last.y - 3, width: 6, height: 6)), with: .color(s.color))
                }
                if stacked { baseline = upper }
            }
        }
    }
}

struct SegmentBar: View {
    var segments: [(Double, Color)], height: CGFloat = 8
    var body: some View {
        GeometryReader { g in
            HStack(spacing: segments.count > 1 ? 2 : 0) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in Rectangle().fill(seg.1).frame(width: max(0, g.size.width * CGFloat(min(1, max(0, seg.0))))) }
                Spacer(minLength: 0)
            }.background(XCastSurface.control).clipShape(Capsule())
        }.frame(height: height)
    }
}

struct StatItem: Identifiable { let id: String, label: String, value: String; var tint: Color? = nil; init(_ l: String, _ v: String, tint: Color? = nil) { id = l; label = l; value = v; self.tint = tint } }

struct StatStrip: View {
    let items: [StatItem]
    var body: some View {
        if !items.isEmpty {
            HStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { XCastHairline(.vertical).frame(height: 32).padding(.horizontal, 16) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.label).font(.system(size: 11.5, weight: .medium)).foregroundStyle(XCastSurface.secondaryInk).lineLimit(1)
                        Text(item.value).font(.system(size: 17, weight: .semibold)).tracking(-0.3).monospacedDigit().foregroundStyle(item.tint ?? Color.primary).lineLimit(1).minimumScaleFactor(0.75)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(.horizontal, 18).padding(.vertical, 14).xcastElevated(cornerRadius: 14)
        }
    }
}

struct Row: View {
    let label: String, value: String, copyable: Bool; @State private var copied = false
    init(_ label: String, _ value: String, copyable: Bool = false) { self.label = label; self.value = value; self.copyable = copyable }
    var body: some View {
        HStack(spacing: 8) {
            Text(label).foregroundStyle(XCastSurface.secondaryInk).lineLimit(1); Spacer(minLength: 8)
            Text(value).monospacedDigit().foregroundStyle(.primary).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            if copyable {
                Button {
                    Pasteboard.copy(value); withAnimation(.easeOut(duration: 0.12)) { copied = true }
                    MainThread.after(1.2) { withAnimation(.easeOut(duration: 0.15)) { copied = false } }
                } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 10.5, weight: .medium)).foregroundStyle(copied ? Palette.good : Color.secondary) }
                .buttonStyle(.plain).help("Copy \(value)")
            }
        }.font(.system(size: 12.5, weight: .medium)).padding(.vertical, 2)
    }
}

struct GroupLabel: View {
    let text: String; init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(XCastSurface.secondaryInk).padding(.top, 4) }
}

struct ProcessDisplayItem: Identifiable { let id: String, pid: pid_t, name: String, value: String }

struct CompactProcesses: View {
    let items: [ProcessDisplayItem]
    var body: some View {
        if items.isEmpty { Text("No active apps").font(.system(size: 12.5)).foregroundStyle(XCastSurface.secondaryInk) }
        else {
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, row in
                    if index > 0 { XCastHairline().padding(.leading, 30) }
                    HStack(spacing: 10) {
                        if let icon = NSRunningApplication(processIdentifier: row.pid)?.icon { Image(nsImage: icon).resizable().interpolation(.high).frame(width: 20, height: 20) }
                        else { Image(systemName: "app.dashed").font(.system(size: 13)).foregroundStyle(.secondary).frame(width: 20, height: 20) }
                        Text(row.name).font(.system(size: 13, weight: .medium)).foregroundStyle(.primary).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 8)
                        Text(row.value).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(XCastSurface.secondaryInk)
                    }.padding(.vertical, 9).contentShape(Rectangle()).contextMenu {
                        Button("Quit \(row.name)") { _ = MonitorModule.quit(pid: row.pid, name: row.name, force: false) }
                        Button("Force Quit \(row.name)") { _ = MonitorModule.quit(pid: row.pid, name: row.name, force: true) }
                    }
                }
            }.padding(.horizontal, 16).padding(.vertical, 4).xcastElevated(cornerRadius: 14)
        }
    }
}
