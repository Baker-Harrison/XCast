import SwiftUI

struct GraphSeries {
    var values: [Double]
    var color: Color
}

/// Right-aligned area chart. `stacked` stacks series on top of each other.
struct AreaGraph: View {
    var series: [GraphSeries]
    var maxValue: Double? = nil
    var capacity: Int = 90
    var stacked = false
    var showGrid = true
    var lineWidth: CGFloat = 1.2

    var body: some View {
        Canvas { ctx, size in
            if showGrid {
                for i in 1..<4 {
                    let y = size.height * CGFloat(i) / 4
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: size.width, y: y))
                    ctx.stroke(p, with: .color(.primary.opacity(0.07)), lineWidth: 0.5)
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
            let step = size.width / CGFloat(max(capacity - 1, 1))
            var baseline = [Double](repeating: 0, count: n)
            for s in series {
                var upper = baseline
                for i in 0..<n { upper[i] += value(s.values, i, n) }
                let pts: [CGPoint] = (0..<n).map { i in
                    CGPoint(x: size.width - CGFloat(n - 1 - i) * step,
                            y: size.height - CGFloat(min(upper[i], top) / top) * size.height)
                }
                var area = Path()
                area.move(to: CGPoint(x: pts[0].x, y: size.height - CGFloat(min(baseline[0], top) / top) * size.height))
                pts.forEach { area.addLine(to: $0) }
                for i in stride(from: n - 1, through: 0, by: -1) {
                    area.addLine(to: CGPoint(x: pts[i].x, y: size.height - CGFloat(min(baseline[i], top) / top) * size.height))
                }
                area.closeSubpath()
                ctx.fill(area, with: .linearGradient(Gradient(colors: [s.color.opacity(0.55), s.color.opacity(0.15)]),
                                                      startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                var line = Path()
                line.addLines(pts)
                ctx.stroke(line, with: .color(s.color), lineWidth: lineWidth)
                if stacked { baseline = upper }
            }
        }
    }

    private func value(_ values: [Double], _ i: Int, _ n: Int) -> Double {
        let offset = n - values.count
        let j = i - offset
        return j >= 0 && j < values.count ? values[j] : 0
    }
}

/// Two series mirrored around a center line (download up, upload down).
struct MirrorGraph: View {
    var top: GraphSeries
    var bottom: GraphSeries
    var capacity = 90

    var body: some View {
        let peak = max(top.values.max() ?? 0, bottom.values.max() ?? 0, 1)
        VStack(spacing: 1) {
            AreaGraph(series: [top], maxValue: peak * 1.1, capacity: capacity, showGrid: false)
            AreaGraph(series: [bottom], maxValue: peak * 1.1, capacity: capacity, showGrid: false)
                .scaleEffect(x: 1, y: -1)
        }
    }
}

struct UsageBar: View {
    var fraction: Double
    var color: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(color).frame(width: max(height, g.size.width * CGFloat(min(1, max(0, fraction)))))
                    .opacity(fraction > 0.001 ? 1 : 0)
            }
        }
        .frame(height: height)
    }
}

/// Horizontal multi-segment bar (memory breakdown).
struct SegmentBar: View {
    var segments: [(Double, Color)]
    var height: CGFloat = 10

    var body: some View {
        GeometryReader { g in
            HStack(spacing: 1) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                    Rectangle().fill(seg.1).frame(width: max(0, g.size.width * CGFloat(seg.0)))
                }
                Spacer(minLength: 0)
            }
            .background(Color.primary.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: height / 3))
        }
        .frame(height: height)
    }
}

struct RingGauge<Label: View>: View {
    var fraction: Double
    var color: Color
    var lineWidth: CGFloat = 8
    @ViewBuilder var label: () -> Label

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.1), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(min(1, max(0, fraction))))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            label()
        }
        .padding(lineWidth / 2)
    }
}

/// Vertical bars, one per core.
struct CoreBars: View {
    var values: [Double]
    var kinds: [CoreKind] = []
    var spacing: CGFloat = 2
    var showLabels = false

    var body: some View {
        HStack(alignment: .bottom, spacing: spacing) {
            ForEach(values.indices, id: \.self) { i in
                VStack(spacing: 2) {
                    GeometryReader { g in
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 1.5).fill(Color.primary.opacity(0.1))
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(Palette.load(values[i]))
                                .frame(height: g.size.height * CGFloat(min(1, values[i])))
                        }
                    }
                    if showLabels {
                        Text(i < kinds.count ? kinds[i].short : "")
                            .font(.system(size: 8, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
