import AppKit
import XCastKit
import Combine

// MARK: - Option enums

protocol Labeled: CaseIterable, Hashable, Codable, RawRepresentable where RawValue == Int, AllCases: RandomAccessCollection {
    var label: String { get }
}

enum AppsToShow: Int, Labeled, Sendable {
    case all, activeApp, nonActiveApps
    var label: String { ["All apps", "Active app", "Non-active apps"][rawValue] }
}

enum SpacesToShow: Int, Labeled, Sendable {
    case all, visible, nonVisible
    var label: String { ["All Spaces", "Visible Spaces", "Non-visible Spaces"][rawValue] }
}

enum ScreensToShow: Int, Labeled, Sendable {
    case all, showingSwitcher
    var label: String { ["All screens", "Screen showing the switcher"][rawValue] }
}

enum ShowPolicy: Int, Labeled, Sendable {
    case show, hide, showAtEnd
    var label: String { ["Show", "Hide", "Show at the end"][rawValue] }
}

enum OrderBy: Int, Labeled, Sendable {
    case recentlyFocused, recentlyCreated, alphabeticalApp, alphabeticalTitle, spaceOrder
    var label: String { ["Recently Focused First", "Recently Created First", "Alphabetical Order (App Name)", "Alphabetical Order (Window Title)", "Space Order"][rawValue] }
}

enum TabsPolicy: Int, Labeled, Sendable {
    case separateWindowPerTab, singleWindowForAllTabs
    var label: String { ["Show separate window for each tab", "Show single window for all tabs"][rawValue] }
}

enum WindowGrouping: Int, Labeled, Sendable {
    case allWindows, onePerApp
    var label: String { ["Show all windows", "Show one window per app"][rawValue] }
}

enum ReleaseAction: Int, Labeled, Sendable {
    case focusSelected, doNothing
    var label: String { ["Focus selected window", "Do nothing (keep open)"][rawValue] }
}

enum SwitcherStyle: Int, Labeled, Sendable {
    case thumbnails, appIcons, titles
    var label: String { ["Thumbnails", "App Icons", "Titles"][rawValue] }
    var symbol: String { ["rectangle.grid.2x2", "app.dashed", "list.bullet.rectangle"][rawValue] }
}

enum SwitcherSize: Int, Labeled, Sendable {
    case small, medium, large, auto
    var label: String { ["Small", "Medium", "Large", "Auto Size"][rawValue] }
}

enum Theme: Int, Labeled, Sendable {
    case system, light, dark
    var label: String { ["System", "Light", "Dark"][rawValue] }
}

enum TitleContent: Int, Labeled, Sendable {
    case windowTitle, appName, appNameAndWindowTitle
    var label: String { ["Window Title", "Application Name", "Application Name - Window Title"][rawValue] }
}

enum TitleTruncation: Int, Labeled, Sendable {
    case start, middle, end
    var label: String { ["Start", "Middle", "End"][rawValue] }
    var lineBreak: NSLineBreakMode { [.byTruncatingHead, .byTruncatingMiddle, .byTruncatingTail][rawValue] }
}

enum ShowOnScreen: Int, Labeled, Sendable {
    case activeScreen, screenWithMouse, screenWithMenuBar
    var label: String { ["Active screen", "Screen including mouse", "Screen including menu bar"][rawValue] }
}

enum CursorFollowsFocus: Int, Labeled, Sendable {
    case never, always, differentScreen
    var label: String { ["Never", "Always", "Only on different screen"][rawValue] }
}

enum Gesture: Int, Labeled, Sendable {
    case disabled, threeFingerHorizontal, threeFingerVertical, fourFingerHorizontal, fourFingerVertical
    var label: String { ["Disabled", "3-finger Horizontal Swipe", "3-finger Vertical Swipe", "4-finger Horizontal Swipe", "4-finger Vertical Swipe"][rawValue] }
    var fingers: Int { [0, 3, 3, 4, 4][rawValue] }
    var isVertical: Bool { self == .threeFingerVertical || self == .fourFingerVertical }
}

enum MenubarIcon: Int, Labeled, Sendable {
    case standard, outlined, filled, hidden
    var label: String { ["Standard", "Outlined", "Filled", "Hidden (use XCast’s menu)"][rawValue] }
    var symbol: String? { ["rectangle.on.rectangle", "square.on.square.dashed", "rectangle.on.rectangle.fill", nil][rawValue] }
}

enum ExceptionHide: Int, Labeled, Sendable {
    case dontHide, always, whenNoOpenWindow
    var label: String { ["Don't hide", "Always", "When no open window"][rawValue] }
}

enum ExceptionIgnore: Int, Labeled, Sendable {
    case never, always, whenFullscreen
    var label: String { ["Never", "Always", "When fullscreen"][rawValue] }
}

// MARK: - Shortcut config

struct ShortcutConfig: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var enabled = true
    var holdModifiers: UInt = NSEvent.ModifierFlags.option.rawValue
    var nextKey = KeyCombo(keyCode: KeyCode.tab, modifiers: 0)
    var appsToShow: AppsToShow = .all
    var spacesToShow: SpacesToShow = .all
    var screensToShow: ScreensToShow = .all
    var minimizedWindows: ShowPolicy = .show
    var hiddenWindows: ShowPolicy = .show
    var fullscreenWindows: ShowPolicy = .show
    var windowlessApps: ShowPolicy = .showAtEnd
    var orderBy: OrderBy = .recentlyFocused
    var tabs: TabsPolicy = .separateWindowPerTab
    var grouping: WindowGrouping = .allWindows
    var releaseAction: ReleaseAction = .focusSelected

    var holdFlags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: holdModifiers).intersection(KeyCombo.relevantModifiers) }

    static func defaults() -> [ShortcutConfig] {
        var second = ShortcutConfig()
        second.nextKey = KeyCombo(keyCode: KeyCode.grave, modifiers: 0)
        second.appsToShow = .activeApp
        return [ShortcutConfig(), second]
    }

    init() {}

    init(from decoder: Decoder) throws {
        // Tolerant decoding: unknown/missing keys fall back to defaults so settings survive upgrades.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ShortcutConfig()
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        enabled = (try? c.decode(Bool.self, forKey: .enabled)) ?? d.enabled
        holdModifiers = (try? c.decode(UInt.self, forKey: .holdModifiers)) ?? d.holdModifiers
        nextKey = (try? c.decode(KeyCombo.self, forKey: .nextKey)) ?? d.nextKey
        appsToShow = (try? c.decode(AppsToShow.self, forKey: .appsToShow)) ?? d.appsToShow
        spacesToShow = (try? c.decode(SpacesToShow.self, forKey: .spacesToShow)) ?? d.spacesToShow
        screensToShow = (try? c.decode(ScreensToShow.self, forKey: .screensToShow)) ?? d.screensToShow
        minimizedWindows = (try? c.decode(ShowPolicy.self, forKey: .minimizedWindows)) ?? d.minimizedWindows
        hiddenWindows = (try? c.decode(ShowPolicy.self, forKey: .hiddenWindows)) ?? d.hiddenWindows
        fullscreenWindows = (try? c.decode(ShowPolicy.self, forKey: .fullscreenWindows)) ?? d.fullscreenWindows
        windowlessApps = (try? c.decode(ShowPolicy.self, forKey: .windowlessApps)) ?? d.windowlessApps
        orderBy = (try? c.decode(OrderBy.self, forKey: .orderBy)) ?? d.orderBy
        tabs = (try? c.decode(TabsPolicy.self, forKey: .tabs)) ?? d.tabs
        grouping = (try? c.decode(WindowGrouping.self, forKey: .grouping)) ?? d.grouping
        releaseAction = (try? c.decode(ReleaseAction.self, forKey: .releaseAction)) ?? d.releaseAction
    }
}

struct ExceptionRule: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var bundleId: String
    var titleContains: String = ""
    var hide: ExceptionHide = .dontHide
    var ignoreShortcuts: ExceptionIgnore = .never

    func matches(bundleId other: String?, title: String?) -> Bool {
        guard let other, !bundleId.isEmpty else { return false }
        let pattern = bundleId.hasSuffix("*") ? String(bundleId.dropLast()) : bundleId
        let bundleMatch = bundleId.hasSuffix("*") ? other.hasPrefix(pattern) : other == pattern
        guard bundleMatch else { return false }
        if titleContains.isEmpty { return true }
        return (title ?? "").localizedCaseInsensitiveContains(titleContains)
    }

    static let defaults: [ExceptionRule] = [
        ExceptionRule(bundleId: "com.apple.finder", hide: .whenNoOpenWindow),
        ExceptionRule(bundleId: "com.apple.ActivityMonitor", hide: .whenNoOpenWindow),
        ExceptionRule(bundleId: "com.apple.SystemProfiler", hide: .whenNoOpenWindow),
        ExceptionRule(bundleId: "com.microsoft.rdc.macos", ignoreShortcuts: .whenFullscreen),
        ExceptionRule(bundleId: "com.teamviewer.TeamViewer", ignoreShortcuts: .whenFullscreen),
        ExceptionRule(bundleId: "org.virtualbox.app.VirtualBoxVM", ignoreShortcuts: .whenFullscreen),
        ExceptionRule(bundleId: "com.parallels.*", ignoreShortcuts: .whenFullscreen),
        ExceptionRule(bundleId: "com.citrix.XenAppViewer", ignoreShortcuts: .whenFullscreen),
        ExceptionRule(bundleId: "com.vmware.fusion", ignoreShortcuts: .whenFullscreen),
        ExceptionRule(bundleId: "com.utmapp.UTM", ignoreShortcuts: .whenFullscreen),
    ]
}

// MARK: - Settings

struct Settings: Codable, Equatable, Sendable {
    // Controls
    var shortcuts: [ShortcutConfig] = ShortcutConfig.defaults()
    var previousModifiers: UInt = NSEvent.ModifierFlags.shift.rawValue
    var cancelKey = KeyCombo(keyCode: KeyCode.escape, modifiers: 0)
    var focusKey = KeyCombo(keyCode: KeyCode.space, modifiers: 0)
    var closeKey = KeyCombo(keyCode: KeyCode.w, modifiers: 0)
    var minimizeKey = KeyCombo(keyCode: KeyCode.m, modifiers: 0)
    var fullscreenKey = KeyCombo(keyCode: KeyCode.f, modifiers: 0)
    var hideKey = KeyCombo(keyCode: KeyCode.h, modifiers: 0)
    var quitKey = KeyCombo(keyCode: KeyCode.q, modifiers: 0)
    var searchKey = KeyCombo(keyCode: KeyCode.s, modifiers: 0)
    var arrowKeysEnabled = true
    var vimKeysEnabled = false
    var mouseHoverEnabled = true
    var cursorFollowsFocus: CursorFollowsFocus = .never
    var gesture: Gesture = .disabled
    var hapticFeedback = true

    // Appearance
    var style: SwitcherStyle = .thumbnails
    var size: SwitcherSize = .medium
    var theme: Theme = .system
    var titleContent: TitleContent = .windowTitle
    var titleTruncation: TitleTruncation = .end
    var appIconsShowTitles = true
    var hideStatusIcons = false
    var hideSpaceLabels = false
    var hideColoredCircles = false
    var hideAppBadges = false
    var showOnScreen: ShowOnScreen = .activeScreen
    var previewSelectedWindow = false
    var apparitionDelayMs: Double = 0
    var fadeOutAnimation = false
    var previewFadeIn = true
    var maxWidthPercent: Double = 80
    var maxHeightPercent: Double = 80
    var showSearchHint = true

    // General
    /// Its own menu bar icon; off by default since Window Switcher lives in XCast's menu.
    var menubarIcon: MenubarIcon = .hidden
    var captureInBackground = false
    var exceptions: [ExceptionRule] = ExceptionRule.defaults
    var hasShownPermissionsOnce = false

    var previousFlags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: previousModifiers).intersection(KeyCombo.relevantModifiers) }

    init() {}

    init(from decoder: Decoder) throws {
        // Decode leniently so old/partial settings files still load.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        func v<T: Decodable>(_ k: CodingKeys, _ def: T) -> T { (try? c.decode(T.self, forKey: k)) ?? def }
        shortcuts = v(.shortcuts, d.shortcuts)
        previousModifiers = v(.previousModifiers, d.previousModifiers)
        cancelKey = v(.cancelKey, d.cancelKey)
        focusKey = v(.focusKey, d.focusKey)
        closeKey = v(.closeKey, d.closeKey)
        minimizeKey = v(.minimizeKey, d.minimizeKey)
        fullscreenKey = v(.fullscreenKey, d.fullscreenKey)
        hideKey = v(.hideKey, d.hideKey)
        quitKey = v(.quitKey, d.quitKey)
        searchKey = v(.searchKey, d.searchKey)
        arrowKeysEnabled = v(.arrowKeysEnabled, d.arrowKeysEnabled)
        vimKeysEnabled = v(.vimKeysEnabled, d.vimKeysEnabled)
        mouseHoverEnabled = v(.mouseHoverEnabled, d.mouseHoverEnabled)
        cursorFollowsFocus = v(.cursorFollowsFocus, d.cursorFollowsFocus)
        gesture = v(.gesture, d.gesture)
        hapticFeedback = v(.hapticFeedback, d.hapticFeedback)
        style = v(.style, d.style)
        size = v(.size, d.size)
        theme = v(.theme, d.theme)
        titleContent = v(.titleContent, d.titleContent)
        titleTruncation = v(.titleTruncation, d.titleTruncation)
        appIconsShowTitles = v(.appIconsShowTitles, d.appIconsShowTitles)
        hideStatusIcons = v(.hideStatusIcons, d.hideStatusIcons)
        hideSpaceLabels = v(.hideSpaceLabels, d.hideSpaceLabels)
        hideColoredCircles = v(.hideColoredCircles, d.hideColoredCircles)
        hideAppBadges = v(.hideAppBadges, d.hideAppBadges)
        showOnScreen = v(.showOnScreen, d.showOnScreen)
        previewSelectedWindow = v(.previewSelectedWindow, d.previewSelectedWindow)
        apparitionDelayMs = v(.apparitionDelayMs, d.apparitionDelayMs)
        fadeOutAnimation = v(.fadeOutAnimation, d.fadeOutAnimation)
        previewFadeIn = v(.previewFadeIn, d.previewFadeIn)
        maxWidthPercent = v(.maxWidthPercent, d.maxWidthPercent)
        maxHeightPercent = v(.maxHeightPercent, d.maxHeightPercent)
        showSearchHint = v(.showSearchHint, d.showSearchHint)
        menubarIcon = v(.menubarIcon, d.menubarIcon)
        captureInBackground = v(.captureInBackground, d.captureInBackground)
        exceptions = v(.exceptions, d.exceptions)
        hasShownPermissionsOnce = v(.hasShownPermissionsOnce, d.hasShownPermissionsOnce)
        if shortcuts.isEmpty { shortcuts = d.shortcuts }
    }
}

@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()
    static let maxShortcuts = 9
    private static let key = "switcher.settings.v1"
    /// Where the standalone app kept its settings.
    static let legacyDomain = "dev.local.AltTabClone"
    private static let legacyKey = "settings.v1"

    @Published var s: Settings {
        didSet {
            guard s != oldValue else { return }
            save()
            changes.send((oldValue, s))
        }
    }

    /// Emits (old, new) on every change; used to apply side-effects (menubar icon, hotkeys…).
    let changes = PassthroughSubject<(Settings, Settings), Never>()

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key), let decoded = try? JSONDecoder().decode(Settings.self, from: data) {
            s = decoded
        } else if let data = UserDefaults(suiteName: Self.legacyDomain)?.data(forKey: Self.legacyKey),
                  var migrated = try? JSONDecoder().decode(Settings.self, from: data) {
            // First run inside XCast: bring the old settings over once. The switcher now lives in
            // XCast's menu, so its separate icon starts hidden.
            migrated.menubarIcon = .hidden
            s = migrated
            save()
        } else {
            s = Settings()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(s) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    func reset() { s = Settings() }

    func export(to url: URL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(s).write(to: url)
    }

    func importSettings(from url: URL) throws {
        s = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: url))
    }
}
