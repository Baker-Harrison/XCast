import Foundation

enum LeftClickAction: String, Codable, CaseIterable, Identifiable {
    case showMenu, toggleSession
    var id: String { rawValue }
    var label: String { self == .showMenu ? "Show menu" : "Start / end default session" }
}

enum IconStyle: String, Codable, CaseIterable, Identifiable {
    case bolt, cup, eye, sun, pill, flame
    var id: String { rawValue }

    var label: String {
        switch self {
        case .bolt: return "Bolt"
        case .cup: return "Coffee"
        case .eye: return "Eye"
        case .sun: return "Sun / Moon"
        case .pill: return "Capsule"
        case .flame: return "Flame"
        }
    }

    var activeSymbol: String {
        switch self {
        case .bolt: return "bolt.fill"
        case .cup: return "cup.and.saucer.fill"
        case .eye: return "eye.fill"
        case .sun: return "sun.max.fill"
        case .pill: return "capsule.fill"
        case .flame: return "flame.fill"
        }
    }

    var inactiveSymbol: String {
        switch self {
        case .bolt: return "bolt"
        case .cup: return "cup.and.saucer"
        case .eye: return "eye.slash"
        case .sun: return "moon.zzz"
        case .pill: return "capsule"
        case .flame: return "flame"
        }
    }
}

enum MenuBarIconMode: String, Codable, CaseIterable, Identifiable {
    case always, whileActive, never
    var id: String { rawValue }
    var label: String {
        switch self {
        case .always: return "Always"
        case .whileActive: return "Only during a session"
        case .never: return "Never (use XCast’s menu)"
        }
    }
}

struct Prefs: Codable, Equatable {
    var menuBarIcon = MenuBarIconMode.whileActive
    var defaultDurationMinutes = 0          // 0 = indefinitely
    var leftClickAction = LeftClickAction.showMenu
    var iconStyle = IconStyle.bolt
    var showRemainingTime = true
    var startSessionAtLaunch = false
    var endSessionOnSleep = false
    var notifyOnStart = false
    var notifyOnEnd = true
    var notifyBeforeEndMinutes = 0          // 0 = off
    var hotkeyEnabled = true
    var defaultOptions = SessionOptions()
    var triggersEnabled = false
    var triggers: [Trigger] = []
    var driveAliveEnabled = false
    var driveAliveVolumes: [String] = []
    var driveAliveIntervalSeconds = 60
    var stats = Stats()
}

@MainActor
final class Settings: ObservableObject {
    static let shared = Settings()
    private static let key = "awake.prefs.v1"
    /// Where the standalone XAmphetamine app kept its settings.
    private static let legacyDomain = "com.xamphetamine.app"
    private static let legacyKey = "prefs.v1"

    @Published var prefs: Prefs {
        didSet { if prefs != oldValue { save() } }
    }

    private init() { prefs = Settings.load() }

    private func save() {
        if let data = try? JSONEncoder().encode(prefs) {
            UserDefaults.standard.set(data, forKey: Settings.key)
        }
    }

    /// Merges stored values over defaults so new settings keys never wipe existing preferences.
    private static func load() -> Prefs {
        guard let stored = UserDefaults.standard.data(forKey: key)
                ?? UserDefaults(suiteName: legacyDomain)?.data(forKey: legacyKey),
              let storedDict = try? JSONSerialization.jsonObject(with: stored) as? [String: Any],
              let defaultsData = try? JSONEncoder().encode(Prefs()),
              var merged = try? JSONSerialization.jsonObject(with: defaultsData) as? [String: Any]
        else { return Prefs() }
        merged.merge(storedDict) { _, new in new }
        guard let data = try? JSONSerialization.data(withJSONObject: merged),
              let prefs = try? JSONDecoder().decode(Prefs.self, from: data)
        else { return Prefs() }
        return prefs
    }

    var defaultSessionKind: SessionKind {
        prefs.defaultDurationMinutes == 0 ? .indefinite : .duration(Double(prefs.defaultDurationMinutes) * 60)
    }
}
