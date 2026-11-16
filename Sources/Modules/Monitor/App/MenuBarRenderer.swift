import AppKit
import Combine
import XCastKit

/// Draws System Monitor's menu bar label with Core Graphics and hands it to XCast's menu bar
/// item, which shows it whenever nothing more important (recording, timer, keep-awake) is running.
///
/// Why not SwiftUI: an NSHostingView in the status bar re-lays-out and re-renders on every
/// sample, and AppKit then re-snapshots it for every menu bar replicant (one per display).
/// Here we build a small value-type description of the label each tick and only redraw
/// when it actually changed. Monochrome labels are template images, so AppKit tints them
/// correctly on every display without us redrawing.
@MainActor
final class MenuBarRenderer {
    static let shared = MenuBarRenderer()

    enum Tint: Equatable, Sendable { case normal, warn, bad }

    enum Cell: Equatable, Sendable {
        case icon(String)
        case captioned(caption: String, value: String, template: String, tint: Tint)
        case rates(up: String, down: String)
        case text(String, template: String?)
        case symbolText(symbol: String, text: String, template: String?, tint: Tint, multicolor: Bool)
    }

    struct Content: Equatable, Sendable {
        var cells: [Cell]
        var style: MenuBarStyle
        var needsColor: Bool {
            cells.contains {
                switch $0 {
                case .captioned(_, _, _, let t): return t != .normal
                case .symbolText(_, _, _, let t, let m): return t != .normal || m
                default: return false
                }
            }
        }
    }

    private var attached = false
    private var last: Content?
    private var dirty = false
    private var screensAsleep = false

    /// False when nobody can see the label: displays asleep, stats turned off, or XCast's menu bar
    /// item showing something more important (or hidden). Sampling for the label pauses then.
    var isLabelVisible: Bool { attached && !screensAsleep && XCastHost.isMenuBarStatusVisible("monitor") }

    /// True while the label is turned on, whether or not it's on screen right now.
    var isAttached: Bool { attached }
    private var cancellables = Set<AnyCancellable>()
    private var clockTimer: Timer?

    func attach() {
        detach()
        attached = true
        AppSettings.shared.$config
            .map(\.menuBar)
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.refresh(); self?.scheduleClock() } }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: XCastHost.menuBarVisibilityChanged)
            .sink { [weak self] _ in self?.visibilityChanged() }
            .store(in: &cancellables)
        let ws = NSWorkspace.shared.notificationCenter
        ws.publisher(for: NSWorkspace.screensDidSleepNotification)
            .sink { [weak self] _ in self?.screensAsleep = true; self?.visibilityChanged() }
            .store(in: &cancellables)
        ws.publisher(for: NSWorkspace.screensDidWakeNotification)
            .sink { [weak self] _ in self?.screensAsleep = false; self?.visibilityChanged() }
            .store(in: &cancellables)
        WeatherStore.shared.$current
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.refresh() } }
            .store(in: &cancellables)
        refresh()
    }

    /// Called when the stats are turned off: stops the clock and every observer.
    func detach() {
        let wasAttached = attached
        cancellables.removeAll()
        clockTimer?.invalidate()
        clockTimer = nil
        attached = false
        if wasAttached { XCastHost.setMenuBarStatus("monitor", nil) }
        last = nil
        dirty = false
        screensAsleep = false
    }

    private func visibilityChanged() {
        if isLabelVisible {
            Monitor.shared.labelBecameVisible()
            if dirty { refresh() }
        }
    }

    /// Rebuilds the label description; redraws only if it changed and someone can see it.
    func refresh() {
        guard attached else { return }
        // Until XCast has shown the label once, publish it so it can become the visible status.
        guard isLabelVisible || last == nil else { dirty = true; return }
        dirty = false
        let content = Self.content()
        guard content != last else { return }
        last = content
        let image = Self.image(for: content, height: NSStatusBar.system.thickness)
        XCastHost.setMenuBarStatus("monitor", MenuBarStatus(symbol: "gauge.with.dots.needle.67percent", image: image,
                                                            importance: .info))
    }

    /// The clock only needs to tick when it's in the menu bar, aligned to the minute (or second).
    private func scheduleClock() {
        clockTimer?.invalidate()
        clockTimer = nil
        let cfg = AppSettings.shared.config
        guard cfg.menuBar.metrics.contains(.time) else { return }
        let seconds = cfg.time.format.contains("s")
        let now = Date()
        let period: TimeInterval = seconds ? 1 : 60
        let next = (now.timeIntervalSinceReferenceDate / period).rounded(.down) * period + period
        clockTimer = MainThread.repeating(every: period, tolerance: seconds ? 0.1 : 0.5,
                                          firstFire: Date(timeIntervalSinceReferenceDate: next + 0.05)) { [weak self] in
            self?.refresh()
        }
    }

    // MARK: - Content

    struct Readings: Sendable {
        var cpu: CPUSample
        var memory: MemorySample
        var gpu: GPUSample
        var disk: DiskSample
        var network: NetworkSample
        var sensors: SensorsSample
        var battery: BatterySample
        var weather: WeatherCurrent?
        var now: Date

        init(cpu: CPUSample = CPUSample(), memory: MemorySample = MemorySample(), gpu: GPUSample = GPUSample(),
             disk: DiskSample = DiskSample(), network: NetworkSample = NetworkSample(), sensors: SensorsSample = SensorsSample(),
             battery: BatterySample = BatterySample(), weather: WeatherCurrent? = nil, now: Date = Date()) {
            self.cpu = cpu
            self.memory = memory
            self.gpu = gpu
            self.disk = disk
            self.network = network
            self.sensors = sensors
            self.battery = battery
            self.weather = weather
            self.now = now
        }
    }

    static func content() -> Content {
        let m = Monitor.shared
        return render(config: AppSettings.shared.config, readings: Readings(
            cpu: m.cpu.sample, memory: m.memory.sample, gpu: m.gpu.sample, disk: m.disk.sample,
            network: m.network.sample, sensors: m.sensors.sample, battery: m.battery.sample,
            weather: WeatherStore.shared.current, now: Date()
        ))
    }

    /// Menu-bar cells that come from the sampler. The clock and weather have their own timers,
    /// so a sample whose cells match the previous one does not need a main-thread redraw.
    nonisolated static func sampleCells(config: Config, readings: Readings) -> [Cell] {
        render(config: config, readings: readings, includeIcon: false, includeClockAndWeather: false).cells
    }

    nonisolated static func render(config: Config, readings: Readings, includeIcon: Bool = true, includeClockAndWeather: Bool = true) -> Content {
        let mb = config.menuBar
        var cells: [Cell] = []
        if includeIcon, mb.showIcon || mb.metrics.isEmpty { cells.append(.icon("gauge.with.dots.needle.67percent")) }
        for metric in mb.metrics {
            switch metric {
            case .cpu:
                cells.append(.captioned(caption: "CPU", value: Fmt.percent(readings.cpu.total), template: "100%", tint: .normal))
            case .gpu:
                cells.append(.captioned(caption: "GPU", value: Fmt.percent(readings.gpu.utilization), template: "100%", tint: .normal))
            case .memory:
                let s = readings.memory
                let tint: Tint = s.pressureLevel >= 4 ? .bad : (s.pressureLevel >= 2 ? .warn : .normal)
                cells.append(.captioned(caption: "MEM", value: Fmt.percent(s.usage), template: "100%", tint: tint))
            case .disk:
                let v = readings.disk.volume(for: config.disk.volumePath)
                cells.append(.captioned(caption: "SSD", value: Fmt.percent(v?.usage ?? 0), template: "100%", tint: .normal))
            case .network:
                let bits = config.network.useBits
                cells.append(.rates(up: Fmt.rate(readings.network.outRate, bits: bits, compact: true),
                                    down: Fmt.rate(readings.network.inRate, bits: bits, compact: true)))
            case .cpuTemp:
                cells.append(.captioned(caption: "CPU", value: Fmt.temperature(readings.sensors.cpu, unit: config.tempUnit), template: "000°", tint: .normal))
            case .gpuTemp:
                cells.append(.captioned(caption: "GPU", value: Fmt.temperature(readings.sensors.gpu, unit: config.tempUnit), template: "000°", tint: .normal))
            case .fan:
                cells.append(.captioned(caption: "FAN", value: readings.sensors.fans.first.map { String(format: "%.0f", $0.rpm) } ?? "—", template: "0000", tint: .normal))
            case .power:
                cells.append(.captioned(caption: "PWR", value: readings.sensors.systemPower.map { String(format: "%.0fW", $0) } ?? "—", template: "000W", tint: .normal))
            case .battery:
                let b = readings.battery
                cells.append(.symbolText(symbol: b.symbol, text: Fmt.percent(b.percent), template: "100%",
                                         tint: b.percent < 0.2 && !b.isPluggedIn ? .bad : .normal, multicolor: false))
            case .time:
                if includeClockAndWeather {
                    cells.append(.text(TimeFormat.string(readings.now, format: config.time.format), template: nil))
                }
            case .weather:
                if includeClockAndWeather {
                    if let c = readings.weather {
                        cells.append(.symbolText(symbol: WeatherCode.symbol(c.code, isDay: c.isDay),
                                                 text: Fmt.temperature(c.temperature, unit: config.tempUnit),
                                                 template: nil, tint: .normal, multicolor: true))
                    } else {
                        cells.append(.icon("cloud.sun"))
                    }
                }
            }
        }
        return Content(cells: cells, style: mb.style)
    }

    // MARK: - Drawing

    private static let captionFont = NSFont.systemFont(ofSize: 7, weight: .bold)
    private static let stackedValueFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    private static let inlineValueFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    private static let inlineCaptionFont = NSFont.systemFont(ofSize: 10, weight: .semibold)
    private static let smallFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold)

    private struct Palette {
        let primary: NSColor
        let secondary: NSColor
        func tint(_ t: Tint) -> NSColor {
            switch t {
            case .normal: return primary
            case .warn: return .systemOrange
            case .bad: return .systemRed
            }
        }
    }

    /// Text widths and symbol images repeat every update (templates, captions, the icon), so
    /// they are measured / loaded once. Only touched on the main thread; both stay tiny.
    private struct WidthKey: Hashable { let text: String; let font: NSFont }
    private static var widthCache: [WidthKey: CGFloat] = [:]
    private struct SymbolKey: Hashable { let name: String; let size: CGFloat; let multicolor: Bool }
    private static var symbolCache: [SymbolKey: NSImage] = [:]

    private static func width(_ s: String, _ font: NSFont) -> CGFloat {
        let key = WidthKey(text: s, font: font)
        if let w = widthCache[key] { return w }
        let w = ceil((s as NSString).size(withAttributes: [.font: font]).width)
        if widthCache.count > 256 { widthCache.removeAll() }
        widthCache[key] = w
        return w
    }

    private static func symbol(_ name: String, size: CGFloat, multicolor: Bool = false) -> NSImage? {
        let key = SymbolKey(name: name, size: size, multicolor: multicolor)
        if let img = symbolCache[key] { return img }
        var config = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
        if multicolor { config = config.applying(.preferringMulticolor()) }
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return nil }
        if symbolCache.count > 32 { symbolCache.removeAll() }
        symbolCache[key] = img
        return img
    }

    /// Width of each cell, so the item doesn't jitter as numbers change.
    private static func cellWidth(_ cell: Cell, style: MenuBarStyle) -> CGFloat {
        switch cell {
        case .icon(let name):
            return symbol(name, size: 13)?.size.width ?? 16
        case let .captioned(caption, value, template, _):
            if style == .stacked {
                return max(width(caption, captionFont), width(template, stackedValueFont), width(value, stackedValueFont))
            }
            return width(caption, inlineCaptionFont) + 3 + max(width(template, inlineValueFont), width(value, inlineValueFont))
        case let .rates(up, down):
            if style == .stacked {
                return max(width("000.0 KB ↑", smallFont), width(up + " ↑", smallFont), width(down + " ↓", smallFont))
            }
            return max(width("↓000.0 KB ↑000.0 KB", inlineValueFont), width("↓\(down) ↑\(up)", inlineValueFont))
        case let .text(text, template):
            return max(width(text, inlineValueFont), template.map { width($0, inlineValueFont) } ?? 0)
        case let .symbolText(name, text, template, _, multicolor):
            let font = style == .stacked ? stackedValueFont : inlineValueFont
            let sym = symbol(name, size: 12, multicolor: multicolor)?.size.width ?? 14
            return sym + 2 + max(width(text, font), template.map { width($0, font) } ?? 0)
        }
    }

    static func image(for content: Content, height: CGFloat) -> NSImage {
        let spacing: CGFloat = content.style == .stacked ? 6 : 8
        let widths = content.cells.map { cellWidth($0, style: content.style) }
        let total = max(1, widths.reduce(0, +) + spacing * CGFloat(max(0, widths.count - 1)))
        let colored = content.needsColor

        let size = NSSize(width: total, height: height)
        func render(_ rect: NSRect) {
            // Template images are drawn in black and tinted by AppKit per display.
            let palette = colored
                ? Palette(primary: .labelColor, secondary: .secondaryLabelColor)
                : Palette(primary: .black, secondary: NSColor.black.withAlphaComponent(0.55))
            var x: CGFloat = 0
            for (cell, w) in zip(content.cells, widths) {
                draw(cell, in: NSRect(x: x, y: 0, width: w, height: rect.height), style: content.style, palette: palette)
                x += w + spacing
            }
        }

        if colored {
            // Colors depend on the appearance of each display, so draw lazily per appearance.
            return NSImage(size: size, flipped: false) { rect in render(rect); return true }
        }

        // Monochrome: rasterize once. AppKit draws (and re-snapshots) the status item several
        // times per update; blitting a bitmap is far cheaper than re-laying-out text each time.
        let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ceil(size.width * scale)),
                                         pixelsHigh: Int(ceil(size.height * scale)), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            let img = NSImage(size: size, flipped: false) { rect in render(rect); return true }
            img.isTemplate = true
            return img
        }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        render(NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        image.isTemplate = true
        return image
    }

    private static func drawText(_ s: String, font: NSFont, color: NSColor, in r: NSRect, align: NSTextAlignment, baselineY: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let w = (s as NSString).size(withAttributes: attrs).width
        let x: CGFloat
        switch align {
        case .center: x = r.minX + (r.width - w) / 2
        case .right: x = r.maxX - w
        default: x = r.minX
        }
        (s as NSString).draw(at: NSPoint(x: x, y: baselineY + font.descender), withAttributes: attrs)
    }

    private static func drawSymbol(_ name: String, size: CGFloat, color: NSColor?, multicolor: Bool, at x: CGFloat, height: CGFloat) -> CGFloat {
        guard let img = symbol(name, size: size, multicolor: multicolor) else { return 0 }
        let r = NSRect(x: x, y: (height - img.size.height) / 2, width: img.size.width, height: img.size.height)
        if multicolor || color == nil {
            img.draw(in: r)
        } else if let color {
            let tinted = NSImage(size: img.size, flipped: false) { b in
                img.draw(in: b)
                color.set()
                b.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: r)
        }
        return img.size.width
    }

    private static func draw(_ cell: Cell, in r: NSRect, style: MenuBarStyle, palette: Palette) {
        let mid = r.midY
        switch cell {
        case .icon(let name):
            _ = drawSymbol(name, size: 13, color: palette.primary, multicolor: false, at: r.minX, height: r.height)

        case let .captioned(caption, value, _, tint):
            if style == .stacked {
                drawText(caption, font: captionFont, color: palette.secondary, in: r, align: .center, baselineY: mid + 3)
                drawText(value, font: stackedValueFont, color: palette.tint(tint), in: r, align: .center, baselineY: mid - 8)
            } else {
                let cw = width(caption, inlineCaptionFont)
                drawText(caption, font: inlineCaptionFont, color: palette.secondary, in: r, align: .left, baselineY: mid - 4)
                let vr = NSRect(x: r.minX + cw + 3, y: r.minY, width: r.width - cw - 3, height: r.height)
                drawText(value, font: inlineValueFont, color: palette.tint(tint), in: vr, align: .right, baselineY: mid - 5)
            }

        case let .rates(up, down):
            if style == .stacked {
                drawText(up + " ↑", font: smallFont, color: palette.primary, in: r, align: .right, baselineY: mid + 1)
                drawText(down + " ↓", font: smallFont, color: palette.primary, in: r, align: .right, baselineY: mid - 9)
            } else {
                drawText("↓\(down) ↑\(up)", font: inlineValueFont, color: palette.primary, in: r, align: .right, baselineY: mid - 5)
            }

        case let .text(text, _):
            drawText(text, font: inlineValueFont, color: palette.primary, in: r, align: .center, baselineY: mid - 5)

        case let .symbolText(name, text, _, tint, multicolor):
            let font = style == .stacked ? stackedValueFont : inlineValueFont
            let sw = drawSymbol(name, size: 12, color: multicolor ? nil : palette.tint(tint), multicolor: multicolor,
                                at: r.minX, height: r.height)
            let tr = NSRect(x: r.minX + sw + 2, y: r.minY, width: r.width - sw - 2, height: r.height)
            drawText(text, font: font, color: palette.tint(tint), in: tr, align: .right, baselineY: mid - 5)
        }
    }
}
