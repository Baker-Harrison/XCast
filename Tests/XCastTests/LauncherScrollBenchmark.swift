import AppKit
import XCastKit
import Carbon.HIToolbox
import SwiftUI
import Testing
@testable import XCast

@MainActor
final class SyntheticScreen: LauncherScreen {
    let title = "Synthetic"
    let searchPlaceholder = ""
    var onUpdate: (() -> Void)?
    let layout: ResultLayout
    let showsDetailPane: Bool
    private let built: [ResultSection]

    init(sections: [ResultSection], layout: ResultLayout, showsDetailPane: Bool = false) {
        built = sections
        self.layout = layout
        self.showsDetailPane = showsDetailPane
    }

    func sections(for query: String) -> [ResultSection] { built }
}

struct FrameStats {
    let samples: [Double]

    var mean: Double { samples.reduce(0, +) / Double(samples.count) }
    func percentile(_ p: Double) -> Double {
        let sorted = samples.sorted()
        return sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))]
    }
    var hitches: Int { samples.filter { $0 > 8.33 }.count }
    var score: Double { (mean + percentile(0.95) + percentile(0.99)) / 3 }
}

@MainActor
struct LauncherScrollBenchmark {
    static let frames = 240
    static let framesPerKeyRepeat = 4

    private func makeImages(count: Int, in directory: URL) throws -> [String] {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return try (0..<count).map { index in
            let url = directory.appendingPathComponent("capture-\(index).png")
            if !FileManager.default.fileExists(atPath: url.path) {
                let size = NSSize(width: 1600, height: 1000)
                let image = NSImage(size: size, flipped: false) { rect in
                    NSColor(hue: CGFloat(index % 50) / 50, saturation: 0.6, brightness: 0.8, alpha: 1).setFill()
                    rect.fill()
                    NSColor.white.setFill()
                    NSRect(x: 100 + index % 400, y: 100, width: 300, height: 300).fill()
                    return true
                }
                let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
                try rep.representation(using: .png, properties: [:])!.write(to: url)
            }
            return url.path
        }
    }

    private func listItems(count: Int) -> [ResultSection] {
        let items = (0..<count).map { index in
            ResultItem(id: "row-\(index)", title: "Row number \(index)", subtitle: "Subtitle \(index)",
                       icon: .symbol("star.fill", .orange), accessory: "Module",
                       actions: [ItemAction("Open", symbol: "return") { _ in },
                                 ItemAction("Copy", symbol: "doc.on.doc", shortcut: .command("c")) { _ in }])
        }
        return [ResultSection(id: "all", title: nil, items: items)]
    }

    private func gridItems(paths: [String]) -> [ResultSection] {
        let perSection = 30
        return stride(from: 0, to: paths.count, by: perSection).map { start in
            let items = paths[start..<min(start + perSection, paths.count)].enumerated().map { offset, path -> ResultItem in
                var item = ResultItem(id: "tile-\(start + offset)", title: "Capture \(start + offset)", subtitle: "1600 × 1000",
                                      icon: .preview(path),
                                      actions: [ItemAction("Open", symbol: "return") { _ in },
                                                ItemAction("Copy", symbol: "doc.on.doc", showsOnHover: true) { _ in }])
                item.filePath = path
                item.badge = offset % 5 == 0 ? "GIF" : nil
                return item
            }
            return ResultSection(id: "day-\(start)", title: "Day \(start / perSection)", items: items)
        }
    }

    private func scrollView(in root: NSView) -> NSScrollView? {
        root.firstDescendant(ofType: NSScrollView.self)
    }

    private func settle(_ window: NSWindow, seconds: Double = 0.4) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
            window.displayIfNeeded()
        }
    }

    private static let frameInterval = 1.0 / 120

    private func drive(_ window: NSWindow, frames: Int, _ work: (Int) -> Void) -> FrameStats {
        var samples: [Double] = []
        var deadline = Date().addingTimeInterval(Self.frameInterval)
        for index in 0..<frames {
            let start = DispatchTime.now().uptimeNanoseconds
            work(index)
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            CATransaction.flush()
            RunLoop.current.run(mode: .default, before: Date())
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            samples.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
            while Date() < deadline {
                RunLoop.current.run(mode: .default, before: min(deadline, Date().addingTimeInterval(0.002)))
            }
            deadline = deadline.addingTimeInterval(Self.frameInterval)
        }
        return FrameStats(samples: samples)
    }

    private func mount(_ screen: LauncherScreen) -> (LauncherViewModel, NSWindow) {
        let env = AppEnvironment(host: DetachedHost(), preferences: .isolated(named: "bench-\(UUID().uuidString)"),
                                 supportDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("xcast-bench-\(UUID().uuidString)", isDirectory: true),
                                 modules: [])
        let viewModel = LauncherViewModel(environment: env)
        viewModel.push(screen)
        let size = LauncherWindowController.size
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: size.width, height: size.height),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = LauncherHostingView(rootView: LauncherView(viewModel: viewModel))
        window.orderFrontRegardless()
        settle(window)
        return (viewModel, window)
    }

    private func wheelScroll(screen: LauncherScreen, pointsPerFrame: CGFloat) -> FrameStats {
        let (_, window) = mount(screen)
        guard let scroll = scrollView(in: window.contentView!) else { return FrameStats(samples: [0]) }
        let clip = scroll.contentView
        var offset: CGFloat = 0
        let stats = drive(window, frames: Self.frames) { _ in
            offset += pointsPerFrame
            clip.scroll(to: NSPoint(x: 0, y: offset))
            scroll.reflectScrolledClipView(clip)
        }
        #expect(clip.bounds.origin.y > 100)
        window.orderOut(nil)
        return stats
    }

    private func keyboardScroll(screen: LauncherScreen, key: Int) -> FrameStats {
        let (viewModel, window) = mount(screen)
        let stats = drive(window, frames: Self.frames) { index in
            guard index % Self.framesPerKeyRepeat == 0 else { return }
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                         windowNumber: window.windowNumber, context: nil, characters: "",
                                         charactersIgnoringModifiers: "", isARepeat: true, keyCode: UInt16(key))!
            _ = viewModel.handleKeyDown(event)
        }
        #expect(viewModel.selectedID != nil)
        window.orderOut(nil)
        return stats
    }

    private func snapshot(_ window: NSWindow) -> NSBitmapImageRep {
        let view = window.contentView!
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    private func highlightedBand(in window: NSWindow) -> ClosedRange<Double>? {
        let rep = snapshot(window)
        let scale = Double(rep.pixelsHigh) / Double(window.contentView!.bounds.height)
        let x = Int(400 * scale)
        var rows: [Int] = []
        let minY = Int((XCastMetrics.headerHeight + 4) * scale)
        let maxY = Int((LauncherWindowController.size.height - XCastMetrics.footerHeight - 2) * scale)
        for y in minY..<maxY {
            guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
            if color.alphaComponent > 0.05 { rows.append(y) }
        }
        guard let first = rows.first, let last = rows.last else { return nil }
        return (Double(first) / scale)...(Double(last + 1) / scale)
    }

    private func pressDown(_ viewModel: LauncherViewModel, _ window: NSWindow) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                     windowNumber: window.windowNumber, context: nil, characters: "",
                                     charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(kVK_DownArrow))!
        _ = viewModel.handleKeyDown(event)
        settle(window, seconds: 0.08)
    }

    @Test func keyboardSelectionStaysFullyVisibleInTheList() {
        let sections = (0..<4).map { index in
            ResultSection(id: "s\(index)", title: "Section \(index)", items: (0..<15).map { row in
                ResultItem(id: "r\(index)-\(row)", title: "Row \(row)", icon: .text("x"), actions: [])
            })
        }
        let (viewModel, window) = mount(SyntheticScreen(sections: sections, layout: .list))
        for step in 0..<59 {
            pressDown(viewModel, window)
            guard let band = highlightedBand(in: window) else {
                Issue.record("no highlighted row at step \(step)")
                continue
            }
            #expect(band.lowerBound >= Double(XCastMetrics.headerHeight) && band.upperBound <= Double(LauncherWindowController.size.height - XCastMetrics.footerHeight), "step \(step) band \(band)")
            #expect(abs((band.upperBound - band.lowerBound) - ListMetrics.standardRowHeight) < 1.5, "step \(step) band \(band)")
        }
        window.orderOut(nil)
    }

    @Test func measureScrolling() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("xcast-bench-images")
        let paths = try makeImages(count: 240, in: directory)
        let grid = { SyntheticScreen(sections: self.gridItems(paths: paths), layout: .grid(columns: 3)) }
        let list = { SyntheticScreen(sections: self.listItems(count: 3000), layout: .list) }

        func best(_ run: () -> FrameStats) -> FrameStats {
            _ = run()
            return (0..<3).map { _ in run() }.min { $0.score < $1.score }!
        }
        let scenarios: [(String, FrameStats)] = [
            ("list-wheel", best { wheelScroll(screen: list(), pointsPerFrame: 24) }),
            ("list-keyboard", best { keyboardScroll(screen: list(), key: kVK_DownArrow) }),
            ("grid-wheel", best { wheelScroll(screen: grid(), pointsPerFrame: 24) }),
            ("grid-keyboard", best { keyboardScroll(screen: grid(), key: kVK_DownArrow) }),
        ]
        var lines: [String] = []
        for (name, stats) in scenarios {
            lines.append(String(format: "%@ mean=%.2f p95=%.2f p99=%.2f max=%.2f hitches=%d/%d score=%.2f", name, stats.mean,
                                stats.percentile(0.95), stats.percentile(0.99), stats.samples.max() ?? 0,
                                stats.hitches, stats.samples.count, stats.score))
        }
        let total = scenarios.map(\.1.score).reduce(0, +) / Double(scenarios.count)
        lines.append(String(format: "OBJECTIVE %.3f", total))
        let report = lines.joined(separator: "\n")
        print(report)
        if let path = ProcessInfo.processInfo.environment["SCROLL_BENCH_OUT"] {
            try report.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }
}
