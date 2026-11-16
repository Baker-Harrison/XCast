import AppKit

/// What a module wants shown in XCast's single menu bar item while something is going on
/// (a recording, a focus session, a keep-awake session). XCast shows the most important one.
public struct MenuBarStatus: Equatable {
    public enum Importance: Int, Comparable, Sendable {
        /// Opt-in information, e.g. a CPU reading the user asked to see.
        case info = 10
        /// Something the user started and may forget about (keep-awake).
        case activity = 20
        /// A countdown the user is watching (focus timer).
        case timer = 50
        /// Recording the screen: always wins, shown in red.
        case recording = 100

        public static func < (a: Importance, b: Importance) -> Bool { a.rawValue < b.rawValue }
    }

    /// SF Symbol shown instead of XCast's icon.
    public var symbol: String
    /// Short text after the symbol ("18:42", "23%"). Keep it under ~8 characters.
    public var text: String?
    public var importance: Importance
    /// A drawn label shown instead of `symbol` (System Monitor's stats, Focus Timer's clock face).
    /// Compared by identity, so reuse the same image while it hasn't changed.
    public var image: NSImage?

    public init(symbol: String, text: String? = nil, image: NSImage? = nil, importance: Importance) {
        self.symbol = symbol
        self.text = text
        self.image = image
        self.importance = importance
    }

    public static func == (a: MenuBarStatus, b: MenuBarStatus) -> Bool {
        a.symbol == b.symbol && a.text == b.text && a.importance == b.importance && a.image === b.image
    }
}

/// Posts notifications for every module. Authorization is requested the first time
/// something is actually posted, never at launch.
@MainActor
public enum XCastNotifier {
    private static var asked = false

    public static func post(title: String, body: String, identifier: String = UUID().uuidString) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        if asked {
            deliver(title: title, body: body, identifier: identifier)
            return
        }
        asked = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            if granted { deliver(title: title, body: body, identifier: identifier) }
        }
    }

    private nonisolated static func deliver(title: String, body: String, identifier: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
    }
}

import UserNotifications
