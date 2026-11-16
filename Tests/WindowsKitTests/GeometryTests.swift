import XCTest
import XCastKit
@testable import WindowsKit

/// The standalone app's --selftest geometry and table checks, without needing a real screen.
@MainActor
final class GeometryTests: XCTestCase {
    private let vis = CGRect(x: 0, y: 25, width: 1728, height: 1059)
    private var horizontal: [Command] { DefaultCommands.horizontal.map(Command.init(def:)) }
    private var vertical: [Command] { DefaultCommands.vertical.map(Command.init(def:)) }

    private func cmd(_ key: String) -> Command { horizontal.first { $0.key == key }! }
    private func rect(_ key: String, padding: CGFloat? = nil, tight: Bool = false) -> CGRect {
        Grid.layout(cmd(key).target, in: vis, axis: .horizontal, padding: padding, fitTightly: tight)
    }
    private func assertNear(_ a: CGRect, _ b: CGRect, _ msg: String, file: StaticString = #filePath, line: UInt = #line) {
        let tol: CGFloat = 1.5
        XCTAssert(abs(a.minX - b.minX) < tol && abs(a.minY - b.minY) < tol && abs(a.width - b.width) < tol && abs(a.height - b.height) < tol,
                  "\(msg): \(a) vs \(b)", file: file, line: line)
    }

    func testCommandTables() {
        XCTAssertEqual(horizontal.filter { $0.kind != .divider }.count, 20)
        XCTAssertEqual(vertical.count, 24)
        XCTAssertEqual(Set(horizontal.compactMap(\.key)).count, horizontal.filter { $0.kind != .divider }.count, "stable ids are unique")
    }

    func testLandscapeLayouts() {
        assertNear(rect("maximize"), vis, "Maximize")
        assertNear(rect("left"), CGRect(x: vis.minX, y: vis.minY, width: vis.width / 2, height: vis.height), "Left half")
        assertNear(rect("right"), CGRect(x: vis.midX, y: vis.minY, width: vis.width / 2, height: vis.height), "Right half")
        assertNear(rect("up"), CGRect(x: vis.minX, y: vis.midY, width: vis.width, height: vis.height / 2), "Top half")
        assertNear(rect("bottomRight"), CGRect(x: vis.midX, y: vis.minY, width: vis.width / 2, height: vis.height / 2), "Bottom right quarter")
        assertNear(rect("leftThird"), CGRect(x: vis.minX, y: vis.minY, width: vis.width / 3, height: vis.height), "Left third")
        assertNear(rect("centerThird"), CGRect(x: vis.minX + vis.width / 3, y: vis.minY, width: vis.width / 3, height: vis.height), "Center third")
        assertNear(rect("rightTwoThirds"), CGRect(x: vis.minX + vis.width / 3, y: vis.minY, width: vis.width * 2 / 3, height: vis.height), "Right two thirds")
        assertNear(rect("centerTwoThirds"), CGRect(x: vis.minX + vis.width / 6, y: vis.minY, width: vis.width * 2 / 3, height: vis.height), "Center two thirds")
    }

    func testPadding() {
        assertNear(rect("left", padding: 10),
                   CGRect(x: vis.minX + 10, y: vis.minY + 10, width: vis.width / 2 - 15, height: vis.height - 20),
                   "10 on screen edges, 5 on the shared edge")
        assertNear(rect("left", padding: 10, tight: true),
                   CGRect(x: vis.minX, y: vis.minY, width: vis.width / 2 - 5, height: vis.height),
                   "fit tightly drops screen-edge margins")
    }

    func testEveryCommandFitsItsGrid() {
        for (axis, cmds) in [(Axis.horizontal, horizontal), (.vertical, vertical)] {
            let (c, r) = Grid.size(axis)
            for cmd in cmds where cmd.kind == .custom {
                XCTAssertFalse(cmd.target.isEmpty, cmd.name)
                for g in cmd.target + cmd.activation {
                    XCTAssert(g.x >= 0 && g.y >= 0 && g.x + g.w <= c && g.y + g.h <= r, "\(axis) \(cmd.name) \(g)")
                }
            }
        }
    }

    func testDefaultShortcuts() {
        XCTAssertEqual(cmd("left").shortcut, Shortcut(keyCode: 123, modifiers: 6144))
        XCTAssertEqual(cmd("left").shortcut?.displayString, "⌃⌥←")
        XCTAssertEqual(cmd("nextDisplay").shortcut?.displayString, "⌃⌥⌘→")
        XCTAssertTrue(cmd("stayOnTop").isHiddenFeature)
    }

    func testGridEditorRoundTrip() {
        let segs = [GridRect(0, 0, 12, 12)]
        XCTAssertEqual(GridEditor.segments(from: GridEditor.cells(segs), cols: 24, rows: 12), segs)
    }

    func testDecodesStandaloneAppCommands() throws {
        let json = """
        [{"id":"6C1C5E43-5D0B-4E2B-9C3B-7E9F3B0C2A11","kind":"custom","name":"Left","shortcut":{"keyCode":123,"modifiers":6144},
          "shortcutEnabled":true,"target":[{"x":0,"y":0,"w":12,"h":12}],"activation":[],"inGreenButtonMenu":true,"inMenuBar":true},
         {"id":"6C1C5E43-5D0B-4E2B-9C3B-7E9F3B0C2A12","kind":"special","name":"Restore","special":"restore",
          "shortcutEnabled":false,"target":[],"activation":[],"inGreenButtonMenu":true,"inMenuBar":false}]
        """
        let cmds = try JSONDecoder().decode([Command].self, from: Data(json.utf8))
        XCTAssertEqual(cmds[0].key, "left")
        XCTAssertEqual(cmds[0].shortcut, HotKeyCombo(keyCode: 123, carbonModifiers: 6144))
        XCTAssertEqual(cmds[1].key, "restore")
        XCTAssertNil(cmds[1].shortcut)
        // And our own format round-trips.
        let back = try JSONDecoder().decode([Command].self, from: JSONEncoder().encode(cmds))
        XCTAssertEqual(back, cmds)
    }

    func testLegacyDefaultsMigrateOnce() {
        let oldName = "windowskit.test.old.\(UUID().uuidString)", newName = "windowskit.test.new.\(UUID().uuidString)"
        let old = UserDefaults(suiteName: oldName)!, new = UserDefaults(suiteName: newName)!
        defer { old.removePersistentDomain(forName: oldName); new.removePersistentDomain(forName: newName) }
        old.set(false, forKey: "snapWindows")
        old.set(["com.apple.Terminal"], forKey: "ignoredApps")
        old.set(true, forKey: "launchAtLogin")
        Store.migrateLegacyDefaults(from: old, to: new)
        XCTAssertEqual(new.object(forKey: "windows.snapWindows") as? Bool, false)
        XCTAssertEqual(new.stringArray(forKey: "windows.ignoredApps"), ["com.apple.Terminal"])
        XCTAssertNil(new.object(forKey: "windows.launchAtLogin"))
        old.set(true, forKey: "snapWindows")
        Store.migrateLegacyDefaults(from: old, to: new)
        XCTAssertEqual(new.object(forKey: "windows.snapWindows") as? Bool, false, "runs only once")
    }
}
