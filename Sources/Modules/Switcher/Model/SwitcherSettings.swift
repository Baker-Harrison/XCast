import AppKit
import Carbon.HIToolbox
import Combine
import XCastKit

protocol Labeled: CaseIterable, Hashable, Codable, RawRepresentable where RawValue == Int, AllCases: RandomAccessCollection {
    static var labels: [String] { get }
}
extension Labeled { var label: String { Self.labels[rawValue] } }

enum AppsToShow: Int, Labeled, Sendable { case all, activeApp, nonActiveApps; static let labels = ["All apps", "Active app", "Non-active apps"] }
enum SpacesToShow: Int, Labeled, Sendable { case all, visible, nonVisible; static let labels = ["All Spaces", "Visible Spaces", "Non-visible Spaces"] }
enum ScreensToShow: Int, Labeled, Sendable { case all, showingSwitcher; static let labels = ["All screens", "Screen showing the switcher"] }
enum ShowPolicy: Int, Labeled, Sendable { case show, hide, showAtEnd; static let labels = ["Show", "Hide", "Show at the end"] }
enum OrderBy: Int, Labeled, Sendable { case recentlyFocused, recentlyCreated, alphabeticalApp, alphabeticalTitle, spaceOrder; static let labels = ["Recently Focused First", "Recently Created First", "Alphabetical Order (App Name)", "Alphabetical Order (Window Title)", "Space Order"] }
enum TabsPolicy: Int, Labeled, Sendable { case separateWindowPerTab, singleWindowForAllTabs; static let labels = ["Show separate window for each tab", "Show single window for all tabs"] }
enum WindowGrouping: Int, Labeled, Sendable { case allWindows, onePerApp; static let labels = ["Show all windows", "Show one window per app"] }
enum ReleaseAction: Int, Labeled, Sendable { case focusSelected, doNothing; static let labels = ["Focus selected window", "Do nothing (keep open)"] }
enum SwitcherSize: Int, Labeled, Sendable { case small, medium, large, auto; static let labels = ["Small", "Medium", "Large", "Auto Size"] }
enum Theme: Int, Labeled, Sendable { case system, light, dark; static let labels = ["System", "Light", "Dark"] }
enum TitleContent: Int, Labeled, Sendable { case windowTitle, appName, appNameAndWindowTitle; static let labels = ["Window Title", "Application Name", "Application Name - Window Title"] }
enum ShowOnScreen: Int, Labeled, Sendable { case activeScreen, screenWithMouse, screenWithMenuBar; static let labels = ["Active screen", "Screen including mouse", "Screen including menu bar"] }
enum CursorFollowsFocus: Int, Labeled, Sendable { case never, always, differentScreen; static let labels = ["Never", "Always", "Only on different screen"] }
enum ExceptionHide: Int, Labeled, Sendable { case dontHide, always, whenNoOpenWindow; static let labels = ["Don't hide", "Always", "When no open window"] }
enum ExceptionIgnore: Int, Labeled, Sendable { case never, always, whenFullscreen; static let labels = ["Never", "Always", "When fullscreen"] }

enum SwitcherStyle: Int, Labeled, Sendable {
    case thumbnails, appIcons, titles
    static let labels = ["Thumbnails", "App Icons", "Titles"]
    var symbol: String { ["rectangle.grid.2x2", "app.dashed", "list.bullet.rectangle"][rawValue] }
}

enum TitleTruncation: Int, Labeled, Sendable {
    case start, middle, end
    static let labels = ["Start", "Middle", "End"]
    var lineBreak: NSLineBreakMode { [.byTruncatingHead, .byTruncatingMiddle, .byTruncatingTail][rawValue] }
}

enum Gesture: Int, Labeled, Sendable {
    case disabled, threeFingerHorizontal, threeFingerVertical, fourFingerHorizontal, fourFingerVertical
    static let labels = ["Disabled", "3-finger Horizontal Swipe", "3-finger Vertical Swipe", "4-finger Horizontal Swipe", "4-finger Vertical Swipe"]
    var fingers: Int { [0, 3, 3, 4, 4][rawValue] }
    var isVertical: Bool { self == .threeFingerVertical || self == .fourFingerVertical }
}

private extension KeyedDecodingContainer {
    func lenient<T: Decodable>(_ key: Key, _ fallback: T) -> T { (try? decode(T.self, forKey: key)) ?? fallback }
}

struct ShortcutConfig: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var enabled = true
    var holdModifiers: UInt = NSEvent.ModifierFlags.option.rawValue
    var nextKey = KeyCombo(keyCode: UInt16(kVK_Tab), modifiers: 0)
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
        second.nextKey = KeyCombo(keyCode: UInt16(kVK_ANSI_Grave), modifiers: 0)
        second.appsToShow = .activeApp
        return [ShortcutConfig(), second]
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self), d = ShortcutConfig()
        id = c.lenient(.id, UUID()); enabled = c.lenient(.enabled, d.enabled)
        holdModifiers = c.lenient(.holdModifiers, d.holdModifiers); nextKey = c.lenient(.nextKey, d.nextKey)
        appsToShow = c.lenient(.appsToShow, d.appsToShow); spacesToShow = c.lenient(.spacesToShow, d.spacesToShow)
        screensToShow = c.lenient(.screensToShow, d.screensToShow); minimizedWindows = c.lenient(.minimizedWindows, d.minimizedWindows)
        hiddenWindows = c.lenient(.hiddenWindows, d.hiddenWindows); fullscreenWindows = c.lenient(.fullscreenWindows, d.fullscreenWindows)
        windowlessApps = c.lenient(.windowlessApps, d.windowlessApps); orderBy = c.lenient(.orderBy, d.orderBy)
        tabs = c.lenient(.tabs, d.tabs); grouping = c.lenient(.grouping, d.grouping); releaseAction = c.lenient(.releaseAction, d.releaseAction)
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
        let matched = bundleId.hasSuffix("*") ? other.hasPrefix(bundleId.dropLast()) : other == bundleId
        return matched && (titleContains.isEmpty || (title ?? "").localizedCaseInsensitiveContains(titleContains))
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

struct SwitcherSettings: Codable, Equatable, Sendable {
    var shortcuts: [ShortcutConfig] = ShortcutConfig.defaults()
    var previousModifiers: UInt = NSEvent.ModifierFlags.shift.rawValue
    var cancelKey = KeyCombo(keyCode: UInt16(kVK_Escape), modifiers: 0)
    var focusKey = KeyCombo(keyCode: UInt16(kVK_Space), modifiers: 0)
    var closeKey = KeyCombo(keyCode: UInt16(kVK_ANSI_W), modifiers: 0)
    var minimizeKey = KeyCombo(keyCode: UInt16(kVK_ANSI_M), modifiers: 0)
    var fullscreenKey = KeyCombo(keyCode: UInt16(kVK_ANSI_F), modifiers: 0)
    var hideKey = KeyCombo(keyCode: UInt16(kVK_ANSI_H), modifiers: 0)
    var quitKey = KeyCombo(keyCode: UInt16(kVK_ANSI_Q), modifiers: 0)
    var searchKey = KeyCombo(keyCode: UInt16(kVK_ANSI_S), modifiers: 0)
    var arrowKeysEnabled = true, vimKeysEnabled = false, mouseHoverEnabled = true
    var cursorFollowsFocus: CursorFollowsFocus = .never
    var gesture: Gesture = .disabled
    var hapticFeedback = true
    var style: SwitcherStyle = .thumbnails
    var size: SwitcherSize = .medium
    var theme: Theme = .system
    var titleContent: TitleContent = .windowTitle
    var titleTruncation: TitleTruncation = .end
    var appIconsShowTitles = true, hideStatusIcons = false, hideSpaceLabels = false, hideColoredCircles = false, hideAppBadges = false
    var showOnScreen: ShowOnScreen = .activeScreen
    var previewSelectedWindow = false, fadeOutAnimation = false, previewFadeIn = true, showSearchHint = false, captureInBackground = false
    var apparitionDelayMs: Double = 0, maxWidthPercent: Double = 80, maxHeightPercent: Double = 80
    var exceptions: [ExceptionRule] = ExceptionRule.defaults

    var previousFlags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: previousModifiers).intersection(KeyCombo.relevantModifiers) }
    var firstActiveShortcut: ShortcutConfig? { shortcuts.first { $0.enabled && $0.nextKey.isSet } }

    static let maxShortcuts = 9
    static let key = "switcher.settings.v1"

    @MainActor
    static func store(in preferences: PreferenceStore) -> SwitcherPreferences {
        SettingsStore(key: key, defaults: SwitcherSettings(), preferences: preferences)
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self), d = SwitcherSettings()
        shortcuts = c.lenient(.shortcuts, d.shortcuts)
        if shortcuts.isEmpty { shortcuts = d.shortcuts }
        previousModifiers = c.lenient(.previousModifiers, d.previousModifiers)
        cancelKey = c.lenient(.cancelKey, d.cancelKey); focusKey = c.lenient(.focusKey, d.focusKey)
        closeKey = c.lenient(.closeKey, d.closeKey); minimizeKey = c.lenient(.minimizeKey, d.minimizeKey)
        fullscreenKey = c.lenient(.fullscreenKey, d.fullscreenKey); hideKey = c.lenient(.hideKey, d.hideKey)
        quitKey = c.lenient(.quitKey, d.quitKey); searchKey = c.lenient(.searchKey, d.searchKey)
        arrowKeysEnabled = c.lenient(.arrowKeysEnabled, d.arrowKeysEnabled); vimKeysEnabled = c.lenient(.vimKeysEnabled, d.vimKeysEnabled)
        mouseHoverEnabled = c.lenient(.mouseHoverEnabled, d.mouseHoverEnabled); cursorFollowsFocus = c.lenient(.cursorFollowsFocus, d.cursorFollowsFocus)
        gesture = c.lenient(.gesture, d.gesture); hapticFeedback = c.lenient(.hapticFeedback, d.hapticFeedback)
        style = c.lenient(.style, d.style); size = c.lenient(.size, d.size); theme = c.lenient(.theme, d.theme)
        titleContent = c.lenient(.titleContent, d.titleContent); titleTruncation = c.lenient(.titleTruncation, d.titleTruncation)
        appIconsShowTitles = c.lenient(.appIconsShowTitles, d.appIconsShowTitles); hideStatusIcons = c.lenient(.hideStatusIcons, d.hideStatusIcons)
        hideSpaceLabels = c.lenient(.hideSpaceLabels, d.hideSpaceLabels); hideColoredCircles = c.lenient(.hideColoredCircles, d.hideColoredCircles)
        hideAppBadges = c.lenient(.hideAppBadges, d.hideAppBadges); showOnScreen = c.lenient(.showOnScreen, d.showOnScreen)
        previewSelectedWindow = c.lenient(.previewSelectedWindow, d.previewSelectedWindow); apparitionDelayMs = c.lenient(.apparitionDelayMs, d.apparitionDelayMs)
        fadeOutAnimation = c.lenient(.fadeOutAnimation, d.fadeOutAnimation); previewFadeIn = c.lenient(.previewFadeIn, d.previewFadeIn)
        maxWidthPercent = c.lenient(.maxWidthPercent, d.maxWidthPercent); maxHeightPercent = c.lenient(.maxHeightPercent, d.maxHeightPercent)
        showSearchHint = c.lenient(.showSearchHint, d.showSearchHint); captureInBackground = c.lenient(.captureInBackground, d.captureInBackground)
        exceptions = c.lenient(.exceptions, d.exceptions)
    }
}

typealias SwitcherPreferences = SettingsStore<SwitcherSettings>
