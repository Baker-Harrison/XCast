import Foundation
import UniformTypeIdentifiers
import XCastKit

enum ImageFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case png, jpg, heic, tiff
    var id: String { rawValue }
    var ext: String { rawValue }
    var title: String { rawValue.uppercased() }
    var utType: UTType {
        switch self {
        case .png: return .png
        case .jpg: return .jpeg
        case .heic: return .heic
        case .tiff: return .tiff
        }
    }
}

enum QAPosition: String, CaseIterable, Identifiable, Codable, Sendable {
    case left, right
    var id: String { rawValue }
}

struct CaptureSettings: Codable, Equatable, Sendable {
    var saveToDisk = true
    var copyToClipboard = false
    var showQuickAccess = true
    var openAnnotator = false
    var imageFormat: ImageFormat = .png
    var jpgQuality = 0.9
    var downscaleRetina = false
    var saveDirectory = ""
    var filePrefix = "XCast"
    var freezeScreen = false
    var showMagnifier = false
    var showCrosshair = false
    var windowShadow = true
    var windowBackground = false
    var captureCursor = false
    var playSounds = true
    var hideIconsWhileCapturing = false
    var qaPosition: QAPosition = .left
    var qaAutoClose = false
    var qaAutoCloseSeconds = 10
    var recFPS = 60
    var recSystemAudio = false
    var recMic = false
    var recShowClicks = true
    var recShowKeys = false
    var recShowCursor = true
    var recWebcam = false
    var recCountdown = true
    var recQuality = 1
    var gifFPS = 15
    var gifMaxWidth = 960
    var keepHistory = true
    var historyDays = 30
    var timerSeconds = 5
    var ocrKeepLineBreaks = true
    var ocrDetectQR = true
    var scrollAutoScroll = false
    var useSystemShortcuts = true
    var recStatusItem = true

    var clampedRecFPS: Int { max(10, recFPS) }
    var clampedGifFPS: Int { max(5, gifFPS) }
    var clampedGifMaxWidth: Int { max(200, gifMaxWidth) }
    var clampedTimerSeconds: Int { max(1, timerSeconds) }

    var saveDirectoryURL: URL {
        if !saveDirectory.isEmpty {
            return URL(fileURLWithPath: (saveDirectory as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    }

    static let storeKey = "capture.settings"
    static let legacyDomain = "com.xshot.app"

    static var migrations: [SettingsMigration<CaptureSettings>] {
        [
            SettingsMigration { preferences, defaults in
                readFlat(from: preferences, prefix: "capture.", defaults: defaults)
            },
            SettingsMigration { preferences, defaults in
                guard preferences.isStandard, let legacy = PreferenceStore.suite(named: legacyDomain) else { return nil }
                return readFlat(from: legacy, prefix: "", defaults: defaults)
            },
        ]
    }

    private static func readFlat(from store: PreferenceStore, prefix: String, defaults: CaptureSettings) -> CaptureSettings? {
        var value = defaults
        var found = false
        func bool(_ key: String, _ assign: (Bool) -> Void) {
            guard store.object(forKey: prefix + key) != nil else { return }
            assign(store.bool(forKey: prefix + key))
            found = true
        }
        func int(_ key: String, _ assign: (Int) -> Void) {
            guard store.object(forKey: prefix + key) != nil else { return }
            assign(store.integer(forKey: prefix + key))
            found = true
        }
        func double(_ key: String, _ assign: (Double) -> Void) {
            guard store.object(forKey: prefix + key) != nil else { return }
            assign(store.double(forKey: prefix + key))
            found = true
        }
        func string(_ key: String, _ assign: (String) -> Void) {
            guard let s = store.string(forKey: prefix + key) else { return }
            assign(s)
            found = true
        }

        bool("saveToDisk") { value.saveToDisk = $0 }
        bool("copyToClipboard") { value.copyToClipboard = $0 }
        bool("showQuickAccess") { value.showQuickAccess = $0 }
        bool("openAnnotator") { value.openAnnotator = $0 }
        string("imageFormat") { if let f = ImageFormat(rawValue: $0) { value.imageFormat = f } }
        double("jpgQuality") { value.jpgQuality = $0 }
        bool("downscaleRetina") { value.downscaleRetina = $0 }
        string("saveDirectory") { value.saveDirectory = $0 }
        string("filePrefix") { value.filePrefix = $0 }
        bool("freezeScreen") { value.freezeScreen = $0 }
        bool("showMagnifier") { value.showMagnifier = $0 }
        bool("showCrosshair") { value.showCrosshair = $0 }
        bool("windowShadow") { value.windowShadow = $0 }
        bool("windowBackground") { value.windowBackground = $0 }
        bool("captureCursor") { value.captureCursor = $0 }
        bool("playSounds") { value.playSounds = $0 }
        bool("hideIconsWhileCapturing") { value.hideIconsWhileCapturing = $0 }
        string("qaPosition") { if let p = QAPosition(rawValue: $0) { value.qaPosition = p } }
        bool("qaAutoClose") { value.qaAutoClose = $0 }
        int("qaAutoCloseSeconds") { value.qaAutoCloseSeconds = $0 }
        int("recFPS") { value.recFPS = $0 }
        bool("recSystemAudio") { value.recSystemAudio = $0 }
        bool("recMic") { value.recMic = $0 }
        bool("recShowClicks") { value.recShowClicks = $0 }
        bool("recShowKeys") { value.recShowKeys = $0 }
        bool("recShowCursor") { value.recShowCursor = $0 }
        bool("recWebcam") { value.recWebcam = $0 }
        bool("recCountdown") { value.recCountdown = $0 }
        int("recQuality") { value.recQuality = $0 }
        int("gifFPS") { value.gifFPS = $0 }
        int("gifMaxWidth") { value.gifMaxWidth = $0 }
        bool("keepHistory") { value.keepHistory = $0 }
        int("historyDays") { value.historyDays = $0 }
        int("timerSeconds") { value.timerSeconds = $0 }
        bool("ocrKeepLineBreaks") { value.ocrKeepLineBreaks = $0 }
        bool("ocrDetectQR") { value.ocrDetectQR = $0 }
        bool("scrollAutoScroll") { value.scrollAutoScroll = $0 }
        bool("useSystemShortcuts") { value.useSystemShortcuts = $0 }
        bool("recStatusItem") { value.recStatusItem = $0 }

        return found ? value : nil
    }
}
