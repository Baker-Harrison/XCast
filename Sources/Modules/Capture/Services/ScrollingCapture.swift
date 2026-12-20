import AppKit
import SwiftUI
import XCastKit

@MainActor
final class ScrollingCapture: ObservableObject {
    unowned let services: CaptureServices
    let screen: NSScreen, rect: CGRect
    @Published var started = false
    @Published var autoScroll = false
    @Published var height = 0
    @Published var preview: NSImage?
    private var border: BorderWindow?, panel: NSPanel?, timer: Timer?, captureRegion: (@MainActor () async throws -> CGImage)?
    private var strips: [CGImage] = [], previewStrips: [CGImage] = [], previewHeight = 0, lastSig: Stitcher.Sig?, lastShift = 0, capturing = false, staleTicks = 0, monitor: Any?

    static func start(services: CaptureServices, screen: NSScreen, rect: CGRect) {
        services.activeScrolling?.cancel(); let s = ScrollingCapture(services: services, screen: screen, rect: rect); services.activeScrolling = s; s.show()
    }
    init(services: CaptureServices, screen: NSScreen, rect: CGRect) { self.services = services; self.screen = screen; self.rect = rect }

    private func show() {
        let cocoa = screen.cocoaRect(fromLocal: rect), vf = screen.visibleFrame, size = NSSize(width: 230, height: 330)
        border = BorderWindow(rect: cocoa); border?.orderFrontRegardless()
        var x = cocoa.maxX + 14; if x + size.width > vf.maxX { x = cocoa.minX - size.width - 14 }; if x < vf.minX { x = cocoa.maxX - size.width - 14 }
        let y = min(max(cocoa.maxY - size.height, vf.minY + 10), vf.maxY - size.height)
        let host = NSHostingView(rootView: ScrollingPanelView(owner: self)); host.frame = NSRect(origin: .zero, size: size)
        panel = NSPanel.floating(frame: NSRect(x: x, y: y, width: size.width, height: size.height), content: host, movableByBackground: true, isCaptureChrome: true); panel?.orderFrontRegardless()
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in if e.keyCode == 53 { self?.cancel() } else if e.keyCode == 36 { self?.finish() } }
    }

    func begin(auto: Bool) {
        if auto && !services.context.ensure(.accessibility, for: "Capture") { return }
        autoScroll = auto; guard !started else { return }; started = true; border?.setRecording(true); tickSoon()
    }

    private func tickSoon() { timer = MainThread.once(after: autoScroll ? 0.45 : 0.2) { [weak self] in Task { await self?.tick() } } }

    private func tick() async {
        guard started, !capturing else { return }; capturing = true; defer { capturing = false }
        if captureRegion == nil { captureRegion = try? await services.screenCapture.makeRegionCapturer(displayID: screen.displayID, rect: rect) }
        if let img = try? await captureRegion?() { await process(img) }
        guard services.activeScrolling === self, started else { return }
        if autoScroll {
            if staleTicks >= 3 { finish(); return }
            let g = screen.cgGlobalRect(fromLocal: rect), center = CGPoint(x: g.midX, y: g.midY); CGWarpMouseCursorPosition(center)
            if let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(-(rect.height * 0.6)), wheel2: 0, wheel3: 0) { e.location = center; e.post(tap: .cghidEventTap) }
        }
        if height >= 40000 { finish(); return }; tickSoon()
    }

    private func process(_ img: CGImage) async {
        let prev = lastSig, hint = lastShift
        let result = await Task.detached(priority: .userInitiated) { () -> (Stitcher.Sig, Int, CGImage?)? in
            guard let sig = Stitcher.signature(img) else { return nil }
            guard let prev, prev.rows == sig.rows, prev.cols == sig.cols else { return (sig, -1, img.resized(to: img.size) ?? img) }
            let d = Stitcher.offset(prev, sig, hint: hint); guard d > 0 else { return (sig, 0, nil) }
            return (sig, d, img.cropping(to: CGRect(x: 0, y: img.height - d, width: img.width, height: d)).flatMap { $0.resized(to: $0.size) })
        }.value
        guard services.activeScrolling === self, let (sig, d, strip) = result else { return }
        if d == -1, let first = strip { strips = [first]; lastSig = sig; addPreview(first); height = first.height }
        else if d <= 0 { staleTicks += 1 }
        else { staleTicks = 0; lastShift = d; lastSig = sig; height += d; if let strip { strips.append(strip); addPreview(strip) } }
    }

    private func addPreview(_ strip: CGImage) {
        let h = max(1, Int((CGFloat(strip.height) * 220 / CGFloat(strip.width)).rounded()))
        if let small = strip.resized(to: CGSize(width: 220, height: h)) { previewStrips.append(small); previewHeight += h }
        while previewHeight > 1200, previewStrips.count > 1 { previewHeight -= previewStrips.removeFirst().height }
        preview = Stitcher.compose(previewStrips)?.nsImage()
    }

    func finish() {
        let collected = strips, scale = screen.backingScaleFactor, coordinator = services.coordinator; teardown(); guard !collected.isEmpty else { return }
        Task.detached(priority: .userInitiated) { let img = Stitcher.compose(collected); await MainActor.run { if let img { coordinator.deliver(img, scale: scale) } } }
    }
    func cancel() { teardown() }

    private func teardown() {
        timer?.invalidate(); timer = nil; started = false; preview = nil; if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil
        border?.orderOut(nil); border = nil; panel?.orderOut(nil); panel = nil; captureRegion = nil; lastSig = nil; strips.removeAll(); previewStrips.removeAll(); previewHeight = 0
        if services.activeScrolling === self { services.activeScrolling = nil }
    }
}

private struct ScrollingPanelView: View {
    @ObservedObject var owner: ScrollingCapture
    var body: some View {
        VStack(spacing: 10) {
            Text("Scrolling Capture").font(.headline)
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.2))
                if let p = owner.preview { Image(nsImage: p).resizable().aspectRatio(contentMode: .fit).padding(4) }
                else { Text(owner.started ? "Scroll slowly…" : "Press Start, then scroll\nthe selected area").font(.caption).multilineTextAlignment(.center).foregroundStyle(.secondary) }
            }.frame(maxHeight: .infinity)
            if owner.started { Text("\(owner.height) px").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            if !owner.started { HStack { Button("Start") { owner.begin(auto: false) }.buttonStyle(.borderedProminent); Button("Auto-Scroll") { owner.begin(auto: true) } } }
            HStack { Button("Cancel") { owner.cancel() }; Button("Done") { owner.finish() }.buttonStyle(.borderedProminent).disabled(!owner.started) }
        }.padding(14).frame(width: 230, height: 330).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}

enum Stitcher {
    struct Sig: Sendable { let rows: Int, cols: Int, data: [UInt8], coarse: [UInt16]; var coarseRows: Int { rows / 4 } }

    static func signature(_ img: CGImage, cols: Int = 32) -> Sig? {
        let h = img.height
        guard h >= 8, let ctx = CGContext(data: nil, width: cols, height: h, bitsPerComponent: 8, bytesPerRow: cols, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.interpolationQuality = .low; ctx.draw(img, in: CGRect(x: 0, y: 0, width: cols, height: h))
        guard let p = ctx.data else { return nil }
        let data = Array(UnsafeBufferPointer(start: p.assumingMemoryBound(to: UInt8.self), count: cols * h)), cr = h / 4
        var coarse = [UInt16](repeating: 0, count: cr * cols)
        for r in 0..<cr { let b = r * 4 * cols; for c in 0..<cols { coarse[r * cols + c] = UInt16(data[b + c]) + UInt16(data[b + cols + c]) + UInt16(data[b + 2 * cols + c]) + UInt16(data[b + 3 * cols + c]) } }
        return Sig(rows: h, cols: cols, data: data, coarse: coarse)
    }

    static func compose(_ strips: [CGImage]) -> CGImage? {
        let totalH = strips.reduce(0) { $0 + $1.height }
        guard let first = strips.first, totalH > 0, let ctx = makeContext(width: first.width, height: totalH) else { return nil }
        var y = totalH; for s in strips { autoreleasepool { y -= s.height; ctx.draw(s, in: CGRect(x: 0, y: y, width: s.width, height: s.height)) } }
        return ctx.makeImage()
    }

    private static func cost<T: BinaryInteger>(_ a: [T], _ b: [T], rows h: Int, cols: Int, d: Int, rowStep: Int, colStep: Int = 1) -> Double {
        var total = 0, n = 0, r = 0
        while r < h - d {
            let ra = (r + d) * cols, rb = r * cols
            var c = 0; while c < cols { total &+= abs(Int(a[ra + c]) - Int(b[rb + c])); c += colStep }
            n += cols / colStep; r += rowStep
        }
        return n == 0 ? .greatestFiniteMagnitude : Double(total) / Double(n)
    }

    static func offset(prev: CGImage, next: CGImage) -> Int {
        guard prev.width == next.width, prev.height == next.height, let a = signature(prev), let b = signature(next) else { return -1 }
        return offset(a, b, hint: 0)
    }

    static func offset(_ a: Sig, _ b: Sig, hint: Int) -> Int {
        let h = a.rows, cols = a.cols, maxD = h - max(20, h / 6)
        func refine(_ c: Int, _ r: Int) -> (Int, Double) {
            var best = -1, bestCost = Double.greatestFiniteMagnitude
            for d in max(0, c - r)...max(0, min(maxD, c + r)) { let v = cost(a.data, b.data, rows: h, cols: cols, d: d, rowStep: 1); if v < bestCost - 0.001 { bestCost = v; best = d } }
            return (best, bestCost)
        }
        if cost(a.data, b.data, rows: h, cols: cols, d: 0, rowStep: 2) < 0.5 { return 0 }
        if hint > 0 { let (d, c) = refine(hint, 6); if d > 0 && c < 2 { return d } }
        var bestC = -1, bestCost = Double.greatestFiniteMagnitude
        for d in 0...max(0, maxD / 4) { let v = cost(a.coarse, b.coarse, rows: a.coarseRows, cols: cols, d: d, rowStep: 2, colStep: 2); if v < bestCost - 0.001 { bestCost = v; bestC = d } }
        guard bestC >= 0 else { return -1 }
        let (d, c) = refine(bestC * 4, 6); return c > 10 ? -1 : d
    }
}
