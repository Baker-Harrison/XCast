import SwiftUI
import XCastKit

struct GraphSeries {
    var values: [Double]
    var color: Color
}

struct AreaGraph: View {
    var series: [GraphSeries]
    var maxValue: Double? = nil
    var capacity: Int = 90
    var stacked = false
    var showGrid = true
    var showLiveDot = false
    var lineWidth: CGFloat = 1.8

    var body: some View {
        Canvas { ctx, size in
            let insetY: CGFloat = showLiveDot ? 7 : 3
            let drawHeight = max(size.height - insetY * 2, 1)
            let drawWidth = max(size.width - (showLiveDot ? 7 : 0), 1)

            if showGrid {
                for i in 1..<4 {
                    let y = insetY + drawHeight * CGFloat(i) / 4
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: size.width, y: y))
                    ctx.stroke(p, with: .color(.primary.opacity(0.065)), style: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                }
            }

            let top: Double = {
                if let maxValue { return max(maxValue, 0.0001) }
                if stacked {
                    let n = series.map(\.values.count).max() ?? 0
                    var m = 0.0
                    for i in 0..<n { m = max(m, series.reduce(0) { $0 + value($1.values, i, n) }) }
                    return max(m * 1.15, 0.0001)
                }
                return max((series.flatMap(\.values).max() ?? 0) * 1.15, 0.0001)
            }()

            let n = series.map(\.values.count).max() ?? 0
            guard n > 1 else { return }
            let step = drawWidth / CGFloat(max(capacity - 1, 1))
            var baseline = [Double](repeating: 0, count: n)

            for s in series {
                var upper = baseline
                for i in 0..<n { upper[i] += value(s.values, i, n) }
                let pts: [CGPoint] = (0..<n).map { i in
                    CGPoint(
                        x: drawWidth - CGFloat(n - 1 - i) * step,
                        y: insetY + drawHeight - CGFloat(min(upper[i], top) / top) * drawHeight
                    )
                }
                let basePts: [CGPoint] = (0..<n).map { i in
                    CGPoint(
                        x: pts[i].x,
                        y: insetY + drawHeight - CGFloat(min(baseline[i], top) / top) * drawHeight
                    )
                }

                let curve = smoothPath(through: pts)
                var area = curve
                for i in stride(from: n - 1, through: 0, by: -1) {
                    area.addLine(to: basePts[i])
                }
                area.closeSubpath()

                ctx.fill(
                    area,
                    with: .linearGradient(
                        Gradient(colors: [s.color.opacity(0.32), s.color.opacity(0.01)]),
                        startPoint: CGPoint(x: 0, y: insetY),
                        endPoint: CGPoint(x: 0, y: size.height)
                    )
                )
                ctx.stroke(curve, with: .color(s.color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))

                if showLiveDot, let last = pts.last {
                    let halo = CGRect(x: last.x - 6, y: last.y - 6, width: 12, height: 12)
                    ctx.fill(Path(ellipseIn: halo), with: .color(s.color.opacity(0.24)))
                    let dot = CGRect(x: last.x - 3, y: last.y - 3, width: 6, height: 6)
                    ctx.fill(Path(ellipseIn: dot), with: .color(s.color))
                }

                if stacked { baseline = upper }
            }
        }
    }

    private func smoothPath(through points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 2 else {
            if points.count == 2 { path.addLine(to: points[1]) }
            return path
        }
        for i in 1..<points.count - 1 {
            let mid = CGPoint(x: (points[i].x + points[i + 1].x) * 0.5, y: (points[i].y + points[i + 1].y) * 0.5)
            path.addQuadCurve(to: mid, control: points[i])
        }
        if let last = points.last {
            path.addLine(to: last)
        }
        return path
    }

    private func value(_ values: [Double], _ i: Int, _ n: Int) -> Double {
        let offset = n - values.count
        let j = i - offset
        return j >= 0 && j < values.count ? values[j] : 0
    }
}

struct MirrorGraph: View {
    var top: GraphSeries
    var bottom: GraphSeries
    var capacity = 90

    var body: some View {
        let peak = max(top.values.max() ?? 0, bottom.values.max() ?? 0, 1)
        VStack(spacing: 1) {
            AreaGraph(series: [top], maxValue: peak * 1.1, capacity: capacity, showGrid: false, showLiveDot: true)
            AreaGraph(series: [bottom], maxValue: peak * 1.1, capacity: capacity, showGrid: false, showLiveDot: true)
                .scaleEffect(x: 1, y: -1)
        }
    }
}

struct UsageBar: View {
    var fraction: Double
    var color: Color
    var height: CGFloat = 6
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(XCastSurface.control(for: colorScheme))
                Capsule()
                    .fill(color)
                    .frame(width: max(height, g.size.width * CGFloat(min(1, max(0, fraction)))))
                    .opacity(fraction > 0.001 ? 1 : 0)
            }
        }
        .frame(height: height)
    }
}

struct SegmentBar: View {
    var segments: [(Double, Color)]
    var height: CGFloat = 8
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { g in
            HStack(spacing: 2) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                    Rectangle().fill(seg.1).frame(width: max(0, g.size.width * CGFloat(seg.0)))
                }
                Spacer(minLength: 0)
            }
            .background(XCastSurface.control(for: colorScheme))
            .clipShape(Capsule())
        }
        .frame(height: height)
    }
}

struct CoreBars: View {
    var values: [Double]
    var kinds: [CoreKind] = []
    var spacing: CGFloat = 2.5
    var showLabels = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(alignment: .bottom, spacing: spacing) {
            ForEach(values.indices, id: \.self) { i in
                VStack(spacing: 2) {
                    GeometryReader { g in
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 2).fill(XCastSurface.control(for: colorScheme))
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Palette.load(values[i]))
                                .frame(height: g.size.height * CGFloat(min(1, values[i])))
                        }
                    }
                    if showLabels {
                        Text(i < kinds.count ? kinds[i].short : "")
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                    }
                }
            }
        }
    }
}
