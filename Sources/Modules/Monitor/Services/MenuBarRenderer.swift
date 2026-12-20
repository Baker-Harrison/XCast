import AppKit
import Combine
import XCastKit

@MainActor
final class MenuBarRenderer {
    private unowned let services: MonitorServices
    init(services: MonitorServices) { self.services = services }

    enum Tint: Equatable, Hashable, Sendable { case normal, warn, bad }
    enum Cell: Equatable, Sendable { case captioned(String, String, Tint = .normal), rates(up: String, down: String), badge(symbol: String?, text: String?, tint: Tint = .normal, multicolor: Bool = false) }
    struct Content: Equatable, Sendable {
        var cells: [Cell], style: MenuBarStyle
        var needsColor: Bool { cells.contains { if case .captioned(_, _, let t) = $0 { t != .normal } else if case .badge(_, _, let t, let m) = $0 { t != .normal || m } else { false } } }
    }

    private var attached = false, dirty = false, screensAsleep = false, last: Content?, cancellables = Set<AnyCancellable>(), clockTimer: Timer?
    var isLabelVisible: Bool { attached && !screensAsleep && services.context.host.isMenuBarStatusVisible(services.moduleID) }

    func attach() {
        detach(); attached = true
        services.settings.$value.removeDuplicates { $0.menuBar == $1.menuBar && $0.time.format == $1.time.format }.receive(on: RunLoop.main).sink { [weak self] _ in MainThread.next { self?.refresh(); self?.scheduleClock() } }.store(in: &cancellables)
        NotificationCenter.default.publisher(for: .xcastMenuBarVisibilityChanged).sink { [weak self] _ in self?.visibilityChanged() }.store(in: &cancellables)
        let ws = NSWorkspace.shared.notificationCenter
        ws.publisher(for: NSWorkspace.screensDidSleepNotification).sink { [weak self] _ in self?.screensAsleep = true; self?.visibilityChanged() }.store(in: &cancellables)
        ws.publisher(for: NSWorkspace.screensDidWakeNotification).sink { [weak self] _ in self?.screensAsleep = false; self?.visibilityChanged() }.store(in: &cancellables)
        refresh(); scheduleClock()
    }

    func detach() {
        let wasAttached = attached; cancellables.removeAll(); clockTimer?.invalidate(); clockTimer = nil; attached = false; last = nil; dirty = false; screensAsleep = false
        if wasAttached { services.context.host.setMenuBarStatus(nil, for: services.moduleID) }
    }

    private func visibilityChanged() { scheduleClock(); if isLabelVisible { services.monitor.labelBecameVisible(); if dirty { refresh() } } }

    func refresh() {
        guard attached else { return }; guard isLabelVisible || last == nil else { dirty = true; return }
        dirty = false; let content = self.content(); guard content != last else { return }; last = content
        services.context.host.setMenuBarStatus(MenuBarStatus(symbol: "gauge.with.dots.needle.67percent", image: Self.image(for: content, height: NSStatusBar.system.thickness), importance: .info), for: services.moduleID)
    }

    private func scheduleClock() {
        clockTimer?.invalidate(); clockTimer = nil
        let cfg = services.config; guard isLabelVisible, cfg.menuBar.metrics.contains(.time) else { return }
        let secs = cfg.time.format.contains("s"), period: TimeInterval = secs ? 1 : 60
        let next = (Date().timeIntervalSinceReferenceDate / period).rounded(.down) * period + period
        clockTimer = MainThread.repeating(every: period, tolerance: secs ? 0.1 : 0.5, firstFire: Date(timeIntervalSinceReferenceDate: next + 0.05)) { [weak self] in self?.refresh() }
    }

    func content() -> Content { Self.render(config: services.config, shadow: services.monitor.shadow, weather: services.weather.current) }
    nonisolated static func sampleCells(config: Config, shadow: MonitorShadow) -> [Cell] { render(config: config, shadow: shadow, includeIcon: false, includeClockAndWeather: false).cells }

    nonisolated static func render(config: Config, shadow: MonitorShadow, weather: WeatherCurrent? = nil, now: Date = Date(), includeIcon: Bool = true, includeClockAndWeather: Bool = true) -> Content {
        let mb = config.menuBar
        var cells: [Cell] = includeIcon && (mb.showIcon || mb.metrics.isEmpty) ? [.badge(symbol: "gauge.with.dots.needle.67percent", text: nil)] : []
        for m in mb.metrics {
            let cap = m.caption
            switch m {
            case .cpu: cells.append(.captioned(cap, Fmt.percent(shadow.cpu.total)))
            case .gpu: cells.append(.captioned(cap, Fmt.percent(shadow.gpu.utilization)))
            case .memory: cells.append(.captioned(cap, Fmt.percent(shadow.memory.usage), shadow.memory.pressureLevel >= 4 ? .bad : (shadow.memory.pressureLevel >= 2 ? .warn : .normal)))
            case .disk: cells.append(.captioned(cap, Fmt.percent(shadow.disk.volume(for: config.disk.volumePath)?.usage ?? 0)))
            case .network: let b = config.network.useBits; cells.append(.rates(up: Fmt.rate(shadow.network.outRate, bits: b, compact: true), down: Fmt.rate(shadow.network.inRate, bits: b, compact: true)))
            case .cpuTemp: cells.append(.captioned(cap, Fmt.temperature(shadow.sensors.cpu, unit: config.tempUnit)))
            case .gpuTemp: cells.append(.captioned(cap, Fmt.temperature(shadow.sensors.gpu, unit: config.tempUnit)))
            case .fan: cells.append(.captioned(cap, shadow.sensors.fans.first.map { String(format: "%.0f", $0.rpm) } ?? "—"))
            case .power: cells.append(.captioned(cap, shadow.sensors.systemPower.map { String(format: "%.0fW", $0) } ?? "—"))
            case .battery: let b = shadow.battery; cells.append(.badge(symbol: b.symbol, text: Fmt.percent(b.percent), tint: b.percent < 0.2 && !b.isPluggedIn ? .bad : .normal))
            case .time where includeClockAndWeather: cells.append(.badge(symbol: nil, text: TimeFormat.string(now, format: config.time.format)))
            case .weather where includeClockAndWeather: cells.append(weather.map { .badge(symbol: WeatherCode.symbol($0.code, isDay: $0.isDay), text: Fmt.temperature($0.temperature, unit: config.tempUnit), multicolor: true) } ?? .badge(symbol: "cloud.sun", text: nil))
            default: break
            }
        }
        return Content(cells: cells, style: mb.style)
    }

    private static let capFont = NSFont.systemFont(ofSize: 7, weight: .bold), stackedFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    private static let inlineFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), inlineCapFont = NSFont.systemFont(ofSize: 10, weight: .semibold), smallFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold)
    private static func width(_ s: String, _ font: NSFont) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: font]).width) }
    private static func symbol(_ name: String, size: CGFloat, multicolor: Bool = false, color: NSColor? = nil) -> NSImage? {
        var cfg = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
        if multicolor { cfg = cfg.applying(.preferringMulticolor()) } else if let color { cfg = cfg.applying(NSImage.SymbolConfiguration(paletteColors: [color])) }
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
    }

    private static func cellWidth(_ cell: Cell, style: MenuBarStyle) -> CGFloat {
        switch cell {
        case let .captioned(c, v, _): return style == .stacked ? max(width(c, capFont), width(v, stackedFont)) : width(c, inlineCapFont) + 3 + width(v, inlineFont)
        case let .rates(up, down): return style == .stacked ? max(width(up + " ↑", smallFont), width(down + " ↓", smallFont)) : width("↓\(down) ↑\(up)", inlineFont)
        case let .badge(sym, text, _, mc):
            let sw = sym.flatMap { symbol($0, size: text == nil ? 13 : 12, multicolor: mc)?.size.width } ?? 0
            let tw = text.map { width($0, sym == nil ? inlineFont : (style == .stacked ? stackedFont : inlineFont)) } ?? 0
            return sw + (sw > 0 && tw > 0 ? 2 : 0) + tw
        }
    }

    static func image(for content: Content, height: CGFloat) -> NSImage {
        let spacing: CGFloat = content.style == .stacked ? 6 : 8, widths = content.cells.map { cellWidth($0, style: content.style) }
        let size = NSSize(width: max(1, widths.reduce(0, +) + spacing * CGFloat(max(0, widths.count - 1))), height: height), colored = content.needsColor
        let img = NSImage(size: size, flipped: false) { rect in
            let primary: NSColor = colored ? .labelColor : .black, secondary: NSColor = colored ? .secondaryLabelColor : NSColor.black.withAlphaComponent(0.55)
            func tint(_ t: Tint) -> NSColor { t == .bad ? .systemRed : (t == .warn ? .systemOrange : primary) }
            func draw(_ s: String, _ font: NSFont, _ color: NSColor, in r: NSRect, align: NSTextAlignment, y: CGFloat) {
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color], w = (s as NSString).size(withAttributes: attrs).width
                (s as NSString).draw(at: NSPoint(x: align == .center ? r.minX + (r.width - w) / 2 : (align == .right ? r.maxX - w : r.minX), y: y + font.descender), withAttributes: attrs)
            }
            var x: CGFloat = 0; let mid = rect.midY
            for (cell, w) in zip(content.cells, widths) {
                let r = NSRect(x: x, y: 0, width: w, height: rect.height)
                switch cell {
                case let .captioned(c, v, t):
                    if content.style == .stacked { draw(c, capFont, secondary, in: r, align: .center, y: mid + 3); draw(v, stackedFont, tint(t), in: r, align: .center, y: mid - 8) }
                    else { let cw = width(c, inlineCapFont); draw(c, inlineCapFont, secondary, in: r, align: .left, y: mid - 4); draw(v, inlineFont, tint(t), in: NSRect(x: r.minX + cw + 3, y: 0, width: r.width - cw - 3, height: r.height), align: .right, y: mid - 5) }
                case let .rates(up, down):
                    if content.style == .stacked { draw(up + " ↑", smallFont, primary, in: r, align: .right, y: mid + 1); draw(down + " ↓", smallFont, primary, in: r, align: .right, y: mid - 9) }
                    else { draw("↓\(down) ↑\(up)", inlineFont, primary, in: r, align: .right, y: mid - 5) }
                case let .badge(sym, text, t, mc):
                    var sw: CGFloat = 0
                    if let sym, let s = symbol(sym, size: text == nil ? 13 : 12, multicolor: mc, color: mc ? nil : tint(t)) { s.draw(in: NSRect(x: r.minX, y: (r.height - s.size.height) / 2, width: s.size.width, height: s.size.height)); sw = s.size.width }
                    if let text { draw(text, sym == nil ? inlineFont : (content.style == .stacked ? stackedFont : inlineFont), tint(t), in: sw > 0 ? NSRect(x: r.minX + sw + 2, y: 0, width: r.width - sw - 2, height: r.height) : r, align: sw > 0 ? .right : .center, y: mid - 5) }
                }
                x += w + spacing
            }
            return true
        }
        img.isTemplate = !colored
        return img
    }
}
