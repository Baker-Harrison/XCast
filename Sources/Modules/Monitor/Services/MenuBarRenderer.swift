import AppKit
import Combine
import XCastKit

@MainActor
final class MenuBarRenderer {
    private unowned let services: MonitorServices
    init(services: MonitorServices) { self.services = services }

    enum Tint: Equatable, Hashable, Sendable { case normal, warn, bad }

    enum Cell: Equatable, Sendable {
        case icon(String)
        case captioned(caption: String, value: String, template: String, tint: Tint)
        case rates(up: String, down: String)
        case text(String, template: String?)
        case symbolText(symbol: String, text: String, template: String?, tint: Tint, multicolor: Bool)
    }

    struct Content: Equatable, Sendable {
        var cells: [Cell], style: MenuBarStyle
        var needsColor: Bool {
            cells.contains {
                switch $0 {
                case .captioned(_, _, _, let t): t != .normal
                case .symbolText(_, _, _, let t, let m): t != .normal || m
                default: false
                }
            }
        }
    }

    struct Readings: Sendable {
        var cpu = CPUSample(), memory = MemorySample(), gpu = GPUSample(), disk = DiskSample()
        var network = NetworkSample(), sensors = SensorsSample(), battery = BatterySample()
        var weather: WeatherCurrent? = nil, now = Date()
    }

    private var attached = false, dirty = false, screensAsleep = false
    private var last: Content?
    private var cancellables = Set<AnyCancellable>()
    private var clockTimer: Timer?

    var isLabelVisible: Bool { attached && !screensAsleep && services.context.host.isMenuBarStatusVisible(services.moduleID) }

    func attach() {
        detach()
        attached = true
        services.settings.$value
            .removeDuplicates { $0.menuBar == $1.menuBar && $0.time.format == $1.time.format }
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in MainThread.next { self?.refresh(); self?.scheduleClock() } }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .xcastMenuBarVisibilityChanged)
            .sink { [weak self] _ in self?.visibilityChanged() }
            .store(in: &cancellables)
        let ws = NSWorkspace.shared.notificationCenter
        ws.publisher(for: NSWorkspace.screensDidSleepNotification)
            .sink { [weak self] _ in self?.screensAsleep = true; self?.visibilityChanged() }
            .store(in: &cancellables)
        ws.publisher(for: NSWorkspace.screensDidWakeNotification)
            .sink { [weak self] _ in self?.screensAsleep = false; self?.visibilityChanged() }
            .store(in: &cancellables)
        services.weather.$current
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in MainThread.next { self?.refresh() } }
            .store(in: &cancellables)
        refresh(); scheduleClock()
    }

    func detach() {
        let wasAttached = attached
        cancellables.removeAll()
        clockTimer?.invalidate(); clockTimer = nil
        attached = false; last = nil; dirty = false; screensAsleep = false
        if wasAttached { services.context.host.setMenuBarStatus(nil, for: services.moduleID) }
    }

    private func visibilityChanged() {
        scheduleClock()
        if isLabelVisible {
            services.monitor.labelBecameVisible()
            if dirty { refresh() }
        }
    }

    func refresh() {
        guard attached else { return }
        guard isLabelVisible || last == nil else { dirty = true; return }
        dirty = false
        let content = self.content()
        guard content != last else { return }
        last = content
        let image = Self.image(for: content, height: NSStatusBar.system.thickness)
        services.context.host.setMenuBarStatus(MenuBarStatus(symbol: "gauge.with.dots.needle.67percent", image: image, importance: .info),
                                               for: services.moduleID)
    }

    private func scheduleClock() {
        clockTimer?.invalidate(); clockTimer = nil
        let cfg = services.config
        guard isLabelVisible, cfg.menuBar.metrics.contains(.time) else { return }
        let seconds = cfg.time.format.contains("s")
        let period: TimeInterval = seconds ? 1 : 60
        let next = (Date().timeIntervalSinceReferenceDate / period).rounded(.down) * period + period
        clockTimer = MainThread.repeating(every: period, tolerance: seconds ? 0.1 : 0.5,
                                          firstFire: Date(timeIntervalSinceReferenceDate: next + 0.05)) { [weak self] in self?.refresh() }
    }

    func content() -> Content {
        let m = services.monitor
        return Self.render(config: services.config, readings: Readings(
            cpu: m.cpu.sample, memory: m.memory.sample, gpu: m.gpu.sample, disk: m.disk.sample,
            network: m.network.sample, sensors: m.sensors.sample, battery: m.battery.sample, weather: services.weather.current
        ))
    }

    nonisolated static func sampleCells(config: Config, readings: Readings) -> [Cell] {
        render(config: config, readings: readings, includeIcon: false, includeClockAndWeather: false).cells
    }

    nonisolated static func render(config: Config, readings: Readings, includeIcon: Bool = true, includeClockAndWeather: Bool = true) -> Content {
        let mb = config.menuBar
        var cells: [Cell] = includeIcon && (mb.showIcon || mb.metrics.isEmpty) ? [.icon("gauge.with.dots.needle.67percent")] : []
        for m in mb.metrics {
            let cap = m.caption
            switch m {
            case .cpu: cells.append(.captioned(caption: cap, value: Fmt.percent(readings.cpu.total), template: "100%", tint: .normal))
            case .gpu: cells.append(.captioned(caption: cap, value: Fmt.percent(readings.gpu.utilization), template: "100%", tint: .normal))
            case .memory:
                let s = readings.memory
                let tint: Tint = s.pressureLevel >= 4 ? .bad : (s.pressureLevel >= 2 ? .warn : .normal)
                cells.append(.captioned(caption: cap, value: Fmt.percent(s.usage), template: "100%", tint: tint))
            case .disk:
                cells.append(.captioned(caption: cap, value: Fmt.percent(readings.disk.volume(for: config.disk.volumePath)?.usage ?? 0), template: "100%", tint: .normal))
            case .network:
                let b = config.network.useBits
                cells.append(.rates(up: Fmt.rate(readings.network.outRate, bits: b, compact: true), down: Fmt.rate(readings.network.inRate, bits: b, compact: true)))
            case .cpuTemp: cells.append(.captioned(caption: cap, value: Fmt.temperature(readings.sensors.cpu, unit: config.tempUnit), template: "000°", tint: .normal))
            case .gpuTemp: cells.append(.captioned(caption: cap, value: Fmt.temperature(readings.sensors.gpu, unit: config.tempUnit), template: "000°", tint: .normal))
            case .fan: cells.append(.captioned(caption: cap, value: readings.sensors.fans.first.map { String(format: "%.0f", $0.rpm) } ?? "—", template: "0000", tint: .normal))
            case .power: cells.append(.captioned(caption: cap, value: readings.sensors.systemPower.map { String(format: "%.0fW", $0) } ?? "—", template: "000W", tint: .normal))
            case .battery:
                let b = readings.battery
                cells.append(.symbolText(symbol: b.symbol, text: Fmt.percent(b.percent), template: "100%", tint: b.percent < 0.2 && !b.isPluggedIn ? .bad : .normal, multicolor: false))
            case .time where includeClockAndWeather:
                cells.append(.text(TimeFormat.string(readings.now, format: config.time.format), template: nil))
            case .weather where includeClockAndWeather:
                if let c = readings.weather {
                    cells.append(.symbolText(symbol: WeatherCode.symbol(c.code, isDay: c.isDay), text: Fmt.temperature(c.temperature, unit: config.tempUnit), template: nil, tint: .normal, multicolor: true))
                } else {
                    cells.append(.icon("cloud.sun"))
                }
            default: break
            }
        }
        return Content(cells: cells, style: mb.style)
    }

    private static let captionFont = NSFont.systemFont(ofSize: 7, weight: .bold)
    private static let stackedValueFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    private static let inlineValueFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    private static let inlineCaptionFont = NSFont.systemFont(ofSize: 10, weight: .semibold)
    private static let smallFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold)

    private struct Palette {
        let primary: NSColor, secondary: NSColor, colored: Bool
        func tint(_ t: Tint) -> NSColor { t == .bad ? .systemRed : (t == .warn ? .systemOrange : primary) }
    }

    private struct WidthKey: Hashable { let text: String; let font: NSFont }
    private static var widthCache: [WidthKey: CGFloat] = [:]
    private struct SymbolKey: Hashable { let name: String; let size: CGFloat; let multicolor: Bool; let tint: Tint?; let colored: Bool }
    private static var symbolCache: [SymbolKey: NSImage] = [:]

    private static func width(_ s: String, _ font: NSFont) -> CGFloat {
        let key = WidthKey(text: s, font: font)
        if let w = widthCache[key] { return w }
        let w = ceil((s as NSString).size(withAttributes: [.font: font]).width)
        if widthCache.count > 256 { widthCache.removeAll() }
        widthCache[key] = w
        return w
    }

    private static func symbol(_ name: String, size: CGFloat, multicolor: Bool = false, tint: Tint? = nil, palette: Palette? = nil) -> NSImage? {
        let key = SymbolKey(name: name, size: size, multicolor: multicolor, tint: tint, colored: palette?.colored ?? false)
        if let img = symbolCache[key] { return img }
        var config = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
        if multicolor { config = config.applying(.preferringMulticolor()) }
        else if let tint, let palette { config = config.applying(NSImage.SymbolConfiguration(paletteColors: [palette.tint(tint)])) }
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return nil }
        if symbolCache.count > 48 { symbolCache.removeAll() }
        symbolCache[key] = img
        return img
    }

    private static func cellWidth(_ cell: Cell, style: MenuBarStyle) -> CGFloat {
        switch cell {
        case .icon(let name): symbol(name, size: 13)?.size.width ?? 16
        case let .captioned(c, v, t, _):
            style == .stacked
                ? max(width(c, captionFont), width(t, stackedValueFont), width(v, stackedValueFont))
                : width(c, inlineCaptionFont) + 3 + max(width(t, inlineValueFont), width(v, inlineValueFont))
        case let .rates(up, down):
            style == .stacked
                ? max(width("000.0 KB ↑", smallFont), width(up + " ↑", smallFont), width(down + " ↓", smallFont))
                : max(width("↓000.0 KB ↑000.0 KB", inlineValueFont), width("↓\(down) ↑\(up)", inlineValueFont))
        case let .text(text, template):
            max(width(text, inlineValueFont), template.map { width($0, inlineValueFont) } ?? 0)
        case let .symbolText(name, text, template, _, multicolor):
            (symbol(name, size: 12, multicolor: multicolor)?.size.width ?? 14) + 2
                + max(width(text, style == .stacked ? stackedValueFont : inlineValueFont),
                      template.map { width($0, style == .stacked ? stackedValueFont : inlineValueFont) } ?? 0)
        }
    }

    static func image(for content: Content, height: CGFloat) -> NSImage {
        let spacing: CGFloat = content.style == .stacked ? 6 : 8
        let widths = content.cells.map { cellWidth($0, style: content.style) }
        let total = max(1, widths.reduce(0, +) + spacing * CGFloat(max(0, widths.count - 1)))
        let colored = content.needsColor
        let size = NSSize(width: total, height: height)

        func render(_ rect: NSRect) {
            let palette = colored
                ? Palette(primary: .labelColor, secondary: .secondaryLabelColor, colored: true)
                : Palette(primary: .black, secondary: NSColor.black.withAlphaComponent(0.55), colored: false)
            var x: CGFloat = 0
            for (cell, w) in zip(content.cells, widths) {
                draw(cell, in: NSRect(x: x, y: 0, width: w, height: rect.height), style: content.style, palette: palette)
                x += w + spacing
            }
        }

        if colored { return NSImage(size: size, flipped: false) { render($0); return true } }
        let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ceil(size.width * scale)),
                                         pixelsHigh: Int(ceil(size.height * scale)), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            let img = NSImage(size: size, flipped: false) { render($0); return true }; img.isTemplate = true; return img
        }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        render(NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size); image.addRepresentation(rep); image.isTemplate = true
        return image
    }

    private static func drawText(_ s: String, font: NSFont, color: NSColor, in r: NSRect, align: NSTextAlignment, baselineY: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let w = (s as NSString).size(withAttributes: attrs).width
        let x = align == .center ? r.minX + (r.width - w) / 2 : (align == .right ? r.maxX - w : r.minX)
        (s as NSString).draw(at: NSPoint(x: x, y: baselineY + font.descender), withAttributes: attrs)
    }

    private static func drawSymbol(_ name: String, size: CGFloat, tint: Tint?, multicolor: Bool, palette: Palette, at x: CGFloat, height: CGFloat) -> CGFloat {
        guard let img = symbol(name, size: size, multicolor: multicolor, tint: multicolor ? nil : tint, palette: palette) else { return 0 }
        img.draw(in: NSRect(x: x, y: (height - img.size.height) / 2, width: img.size.width, height: img.size.height))
        return img.size.width
    }

    private static func draw(_ cell: Cell, in r: NSRect, style: MenuBarStyle, palette: Palette) {
        let mid = r.midY
        switch cell {
        case .icon(let name):
            _ = drawSymbol(name, size: 13, tint: .normal, multicolor: false, palette: palette, at: r.minX, height: r.height)
        case let .captioned(c, v, _, tint):
            if style == .stacked {
                drawText(c, font: captionFont, color: palette.secondary, in: r, align: .center, baselineY: mid + 3)
                drawText(v, font: stackedValueFont, color: palette.tint(tint), in: r, align: .center, baselineY: mid - 8)
            } else {
                let cw = width(c, inlineCaptionFont)
                drawText(c, font: inlineCaptionFont, color: palette.secondary, in: r, align: .left, baselineY: mid - 4)
                drawText(v, font: inlineValueFont, color: palette.tint(tint), in: NSRect(x: r.minX + cw + 3, y: r.minY, width: r.width - cw - 3, height: r.height), align: .right, baselineY: mid - 5)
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
            let sw = drawSymbol(name, size: 12, tint: tint, multicolor: multicolor, palette: palette, at: r.minX, height: r.height)
            drawText(text, font: style == .stacked ? stackedValueFont : inlineValueFont, color: palette.tint(tint),
                     in: NSRect(x: r.minX + sw + 2, y: r.minY, width: r.width - sw - 2, height: r.height), align: .right, baselineY: mid - 5)
        }
    }
}
