import AppKit

/// Snapshot of Mission Control Spaces, refreshed on demand.
@MainActor
enum Spaces {
    static let cid = CGSMainConnectionID()

    /// All user spaces in Mission Control order, grouped by display UUID.
    private(set) static var orderedSpaceIds: [CGSSpaceID] = []
    /// Space currently visible on each display (UUID -> space id).
    private(set) static var visibleSpaceIds: Set<CGSSpaceID> = []
    private(set) static var currentSpaceId: CGSSpaceID = 0
    private(set) static var spaceIndex: [CGSSpaceID: Int] = [:]
    private(set) static var displayForSpace: [CGSSpaceID: String] = [:]

    static func refresh() {
        currentSpaceId = CGSGetActiveSpace(cid)
        guard let displays = CGSCopyManagedDisplaySpaces(cid) as? [[String: Any]] else { return }
        var ordered: [CGSSpaceID] = []
        var visible: Set<CGSSpaceID> = []
        var forDisplay: [CGSSpaceID: String] = [:]
        for display in displays {
            let uuid = display["Display Identifier"] as? String ?? ""
            if let current = display["Current Space"] as? [String: Any], let id = (current["ManagedSpaceID"] as? NSNumber)?.uint64Value {
                visible.insert(id)
            }
            for space in display["Spaces"] as? [[String: Any]] ?? [] {
                if let id = (space["ManagedSpaceID"] as? NSNumber)?.uint64Value {
                    ordered.append(id)
                    forDisplay[id] = uuid
                }
            }
        }
        orderedSpaceIds = ordered
        visibleSpaceIds = visible
        displayForSpace = forDisplay
        spaceIndex = Dictionary(uniqueKeysWithValues: ordered.enumerated().map { ($1, $0 + 1) })
    }

    static func spaces(for windowId: CGWindowID) -> [CGSSpaceID] {
        let arr = CGSCopySpacesForWindows(cid, kCGSAllSpacesMask, [NSNumber(value: windowId)] as CFArray)
        return (arr as? [NSNumber])?.map(\.uint64Value) ?? []
    }

    static var isSingleSpace: Bool { orderedSpaceIds.count <= 1 }
}

@MainActor
enum Screens {
    /// Screen whose frame contains the given AX (top-left origin) rect's center.
    static func screen(forAXRect rect: CGRect) -> NSScreen? {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.first { axFrame(of: $0).contains(center) }
    }

    /// Screen frame converted to top-left-origin coordinates (AX/CG space).
    static func axFrame(of screen: NSScreen) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let f = screen.frame
        return CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)
    }

    /// Convert AX (top-left) rect to AppKit (bottom-left) rect.
    static func toAppKit(_ rect: CGRect) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    static var withMouse: NSScreen? {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main
    }

    static var withMenuBar: NSScreen? { NSScreen.screens.first }

    static var withActiveWindow: NSScreen? {
        if let w = WindowManager.shared.frontmostWindow, let s = screen(forAXRect: w.frame) { return s }
        return NSScreen.main
    }

    static func uuid(of screen: NSScreen) -> String? {
        guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(num.uint32Value)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
