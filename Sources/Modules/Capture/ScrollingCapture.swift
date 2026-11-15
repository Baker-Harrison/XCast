import AppKit
import XCastKit
import SwiftUI

@MainActor
final class ScrollingUIState: ObservableObject {
    @Published var started = false
    @Published var autoScroll = false
    @Published var height = 0
    @Published var preview: NSImage?
}

@MainActor
final class ScrollingCapture {
    static var current: ScrollingCapture?

    let screen: NSScreen
    let rect: CGRect // local, top-left
    let ui = ScrollingUIState()
    private var border: BorderWindow?
    private var panel: NSPanel?
    private var timer: Timer?
    private var strips: [CGImage] = []
    private var capturing = false
    private var staleTicks = 0
    private var monitor: Any?
    private let maxHeight = 40000

    static func start(screen: NSScreen, rect: CGRect) {
        current?.cancel()
        let s = ScrollingCapture(screen: screen, rect: rect)
        current = s
        s.show()
    }

    init(screen: NSScreen, rect: CGRect) {
        self.screen = screen
        self.rect = rect
    }

    private func show() {
        let cocoa = screen.cocoaRect(fromLocal: rect)
        border = BorderWindow(rect: cocoa)
        border?.orderFrontRegardless()
        let host = NSHostingView(rootView: ScrollingPanelView(ui: ui, owner: self))
        let size = NSSize(width: 230, height: 330)
        var x = cocoa.maxX + 14
        if x + size.width > screen.visibleFrame.maxX { x = cocoa.minX - size.width - 14 }
        if x < screen.visibleFrame.minX { x = cocoa.maxX - size.width - 14 }
        let y = min(max(cocoa.maxY - size.height, screen.visibleFrame.minY + 10), screen.visibleFrame.maxY - size.height)
        let p = NSPanel(contentRect: NSRect(x: x, y: y, width: size.width, height: size.height), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        host.frame = NSRect(origin: .zero, size: size)
        p.contentView = host
        CaptureChrome.mark(p)
        p.orderFrontRegardless()
        panel = p
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { e in
            MainActor.assumeIsolated {
                if e.keyCode == 53 { ScrollingCapture.current?.cancel() }
                if e.keyCode == 36 { ScrollingCapture.current?.finish() }
            }
        }
    }

    func begin(auto: Bool) {
        if auto && !Permissions.ensureAccessibility(reason: "auto-scrolling") { return }
        ui.autoScroll = auto
        guard !ui.started else { return }
        ui.started = true
        border?.setRecording(true)
        tickSoon()
    }

    private func tickSoon() {
        timer = Timer.scheduledTimer(withTimeInterval: ui.autoScroll ? 0.45 : 0.2, repeats: false) { _ in
            MainActor.assumeIsolated { _ = Task { await ScrollingCapture.current?.tick() } }
        }
    }

    private func tick() async {
        guard ui.started, !capturing else { return }
        capturing = true
        defer { capturing = false }
        if capturer == nil { capturer = try? await ScreenCapture.RegionCapturer(displayID: screen.displayID, rect: rect) }
        if let img = try? await capturer?.capture() {
            process(img)
        }
        if ui.autoScroll {
            if staleTicks >= 3 { finish(); return }
            scroll()
        }
        if ui.height >= maxHeight { finish(); return }
        if ScrollingCapture.current === self, ui.started { tickSoon() }
    }

    private func scroll() {
        let g = screen.cgGlobalRect(fromLocal: rect)
        let center = CGPoint(x: g.midX, y: g.midY)
        CGWarpMouseCursorPosition(center)
        let amount = Int32(-(rect.height * 0.6))
        if let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: amount, wheel2: 0, wheel3: 0) {
            e.location = center
            e.post(tap: .cghidEventTap)
        }
    }

    private var capturer: ScreenCapture.RegionCapturer?
    private var lastSig: Stitcher.Sig?
    private var lastShift = 0
    private var previewStrips: [CGImage] = []
    private var previewHeight = 0
    private static let previewWidth = 220

    func process(_ img: CGImage) {
        guard let sig = Stitcher.signature(img) else { return }
        guard let prev = lastSig, prev.rows == sig.rows, prev.cols == sig.cols else {
            strips = [Stitcher.detached(img) ?? img]
            lastSig = sig
            addPreview(img)
            ui.height = img.height
            return
        }
        let d = Stitcher.offset(prev, sig, hint: lastShift)
        if d <= 0 {
            staleTicks += 1
            return
        }
        staleTicks = 0
        lastShift = d
        // Copy just the new rows so the full frame can be freed immediately.
        if let strip = img.cropping(to: CGRect(x: 0, y: img.height - d, width: img.width, height: d)), let own = Stitcher.detached(strip) {
            strips.append(own)
            addPreview(own)
        }
        lastSig = sig
        ui.height += d
    }

    /// Preview is built from tiny pre-scaled strips, so updating it stays O(preview size).
    private func addPreview(_ strip: CGImage) {
        let s = CGFloat(Self.previewWidth) / CGFloat(strip.width)
        let h = max(1, Int((CGFloat(strip.height) * s).rounded()))
        if let small = strip.resized(to: CGSize(width: Self.previewWidth, height: h)) {
            previewStrips.append(small)
            previewHeight += h
        }
        // keep roughly the last 1200 preview pixels (what fits in the panel)
        while previewHeight > 1200, previewStrips.count > 1 {
            previewHeight -= previewStrips.removeFirst().height
        }
        guard let ctx = makeContext(width: Self.previewWidth, height: previewHeight) else { return }
        var y = previewHeight
        for p in previewStrips {
            y -= p.height
            ctx.draw(p, in: CGRect(x: 0, y: y, width: p.width, height: p.height))
        }
        ui.preview = ctx.makeImage()?.nsImage()
    }

    private func compose() -> CGImage? {
        guard let first = strips.first else { return nil }
        let w = first.width
        let total = strips.reduce(0) { $0 + $1.height }
        guard let ctx = makeContext(width: w, height: total) else { return nil }
        var y = total
        // Consume strips as they're drawn so their memory is released while the output is built.
        while !strips.isEmpty {
            autoreleasepool {
                let s = strips.removeFirst()
                y -= s.height
                ctx.draw(s, in: CGRect(x: 0, y: y, width: s.width, height: s.height))
            }
        }
        return ctx.makeImage()
    }

    func composeForBench() -> CGImage? { compose() }

    func finish() {
        let img = compose()
        teardown()
        if let img { Capture.shared.deliver(img, scale: screen.backingScaleFactor) }
    }

    func cancel() { teardown() }

    private func teardown() {
        timer?.invalidate()
        timer = nil
        ui.started = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        border?.orderOut(nil)
        panel?.orderOut(nil)
        if ScrollingCapture.current === self { ScrollingCapture.current = nil }
    }
}

struct ScrollingPanelView: View {
    @ObservedObject var ui: ScrollingUIState
    let owner: ScrollingCapture

    var body: some View {
        VStack(spacing: 10) {
            Text("Scrolling Capture").font(.headline)
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.2))
                if let p = ui.preview {
                    Image(nsImage: p).resizable().aspectRatio(contentMode: .fit).padding(4)
                } else {
                    Text(ui.started ? "Scroll slowly…" : "Press Start, then scroll\nthe selected area")
                        .font(.caption).multilineTextAlignment(.center).foregroundStyle(.secondary)
                }
            }
            .frame(maxHeight: .infinity)
            if ui.started { Text("\(ui.height) px").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            if !ui.started {
                HStack {
                    Button("Start") { owner.begin(auto: false) }.buttonStyle(.borderedProminent)
                    Button("Auto-Scroll") { owner.begin(auto: true) }
                }
            }
            HStack {
                Button("Cancel") { owner.cancel() }
                Button("Done") { owner.finish() }.buttonStyle(.borderedProminent).disabled(!ui.started)
            }
        }
        .padding(14)
        .frame(width: 230, height: 330)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}

enum Stitcher {
    /// Grayscale row signature: `cols` samples per row (full height) plus a 4x vertically averaged copy for coarse search.
    struct Sig {
        let rows: Int
        let cols: Int
        let data: [UInt8]
        let coarse: [UInt16]
        var coarseRows: Int { rows / 4 }
    }

    static func signature(_ img: CGImage, cols: Int = 32) -> Sig? {
        let h = img.height
        guard h >= 8 else { return nil }
        if let fast = directSignature(img, cols: cols) { return fast }
        guard let ctx = CGContext(data: nil, width: cols, height: h, bitsPerComponent: 8, bytesPerRow: cols,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: cols, height: h))
        guard let p = ctx.data else { return nil }
        let data = Array(UnsafeBufferPointer(start: p.assumingMemoryBound(to: UInt8.self), count: cols * h))
        return makeSig(data, rows: h, cols: cols)
    }

    /// Samples `cols` evenly spaced pixels per row straight from a standalone 32-bit buffer (screen frames),
    /// avoiding a full-image resample. Values are the mean of the 4 bytes; alpha is constant for screen
    /// content, so differences are unaffected by channel order.
    private static func directSignature(_ img: CGImage, cols: Int) -> Sig? {
        let w = img.width, h = img.height, bpr = img.bytesPerRow
        guard img.bitsPerPixel == 32, img.bitsPerComponent == 8, bpr >= w * 4, bpr < w * 4 + 256,
              let cf = img.dataProvider?.data, CFDataGetLength(cf) == bpr * h,
              let base = CFDataGetBytePtr(cf) else { return nil }
        var data = [UInt8](repeating: 0, count: cols * h)
        let xs = (0..<cols).map { (($0 * 2 + 1) * w / (cols * 2)) * 4 }
        data.withUnsafeMutableBufferPointer { out in
            for r in 0..<h {
                let row = base + r * bpr
                let o = r * cols
                for c in 0..<cols {
                    let px = row + xs[c]
                    out[o + c] = UInt8((Int(px[0]) + Int(px[1]) + Int(px[2]) + Int(px[3])) >> 2)
                }
            }
        }
        return makeSig(data, rows: h, cols: cols)
    }

    private static func makeSig(_ data: [UInt8], rows h: Int, cols: Int) -> Sig {
        let cr = h / 4
        var coarse = [UInt16](repeating: 0, count: cr * cols)
        data.withUnsafeBufferPointer { d in
            for r in 0..<cr {
                let b = r * 4 * cols
                for c in 0..<cols {
                    coarse[r * cols + c] = UInt16(d[b + c]) + UInt16(d[b + cols + c]) + UInt16(d[b + 2 * cols + c]) + UInt16(d[b + 3 * cols + c])
                }
            }
        }
        return Sig(rows: h, cols: cols, data: data, coarse: coarse)
    }

    /// Copies an image into its own buffer (a cropped CGImage otherwise keeps its whole parent alive).
    static func detached(_ img: CGImage) -> CGImage? {
        guard let ctx = makeContext(width: img.width, height: img.height) else { return nil }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        return ctx.makeImage()
    }

    /// Mean absolute difference of prev rows [d..h) vs next rows [0..h-d).
    private static func cost(_ a: UnsafeBufferPointer<UInt8>, _ b: UnsafeBufferPointer<UInt8>, rows h: Int, cols: Int, d: Int, rowStep: Int) -> Double {
        var total = 0, n = 0, r = 0
        while r < h - d {
            let ra = (r + d) * cols, rb = r * cols
            for c in 0..<cols { total &+= abs(Int(a[ra + c]) - Int(b[rb + c])) }
            n += cols
            r += rowStep
        }
        return n == 0 ? .greatestFiniteMagnitude : Double(total) / Double(n)
    }

    /// Returns how many pixels the content moved up between frames (0 = unchanged, -1 = no reliable match).
    static func offset(prev: CGImage, next: CGImage) -> Int {
        guard prev.width == next.width, prev.height == next.height, let a = signature(prev), let b = signature(next) else { return -1 }
        return offset(a, b, hint: 0)
    }

    static func offset(_ a: Sig, _ b: Sig, hint: Int) -> Int {
        let h = a.rows, cols = a.cols
        let minOverlap = max(20, h / 6)
        let maxD = h - minOverlap
        return a.data.withUnsafeBufferPointer { pa in
            b.data.withUnsafeBufferPointer { pb in
                func refine(around c: Int, radius: Int) -> (Int, Double) {
                    var best = -1, bestCost = Double.greatestFiniteMagnitude
                    for d in max(0, c - radius)...max(0, min(maxD, c + radius)) {
                        let v = cost(pa, pb, rows: h, cols: cols, d: d, rowStep: 1)
                        if v < bestCost - 0.001 { bestCost = v; best = d }
                    }
                    return (best, bestCost)
                }
                // 1. Unchanged frame is the most common case while the user pauses.
                if cost(pa, pb, rows: h, cols: cols, d: 0, rowStep: 2) < 0.5 { return 0 }
                // 2. Users scroll at a fairly steady speed: try near the previous shift first.
                if hint > 0 {
                    let (d, c) = refine(around: hint, radius: 6)
                    if d > 0 && c < 2 { return d }
                }
                // 3. Coarse search on 4x-averaged rows, then refine at full resolution.
                let cr = a.coarseRows, maxC = maxD / 4
                var bestC = -1, bestCost = Double.greatestFiniteMagnitude
                a.coarse.withUnsafeBufferPointer { ca in
                    b.coarse.withUnsafeBufferPointer { cb in
                        for d in 0...max(0, maxC) {
                            var total = 0, n = 0, r = 0
                            while r < cr - d {
                                let ra = (r + d) * cols, rb = r * cols
                                var c = 0
                                while c < cols { total &+= abs(Int(ca[ra + c]) - Int(cb[rb + c])); c += 2 }
                                n += cols / 2
                                r += 2
                            }
                            let v = n == 0 ? .greatestFiniteMagnitude : Double(total) / Double(n)
                            if v < bestCost - 0.001 { bestCost = v; bestC = d }
                        }
                    }
                }
                guard bestC >= 0 else { return -1 }
                let (d, c) = refine(around: bestC * 4, radius: 6)
                return c > 10 ? -1 : d
            }
        }
    }
}
