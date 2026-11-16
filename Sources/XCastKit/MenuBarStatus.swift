import AppKit

public struct MenuBarStatus: Equatable {
    public enum Importance: Int, Comparable, Sendable {
        case info = 10
        case activity = 20
        case timer = 50
        case recording = 100

        public static func < (a: Importance, b: Importance) -> Bool { a.rawValue < b.rawValue }
    }

    public var symbol: String
    public var text: String?
    public var importance: Importance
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
