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
    var copyToClipboard = true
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

    static var migrations: [SettingsMigration<CaptureSettings>] {
        [SettingsMigration { readFlat(from: $0, prefix: "capture.", defaults: $1) }]
    }

    private static func readFlat(from store: PreferenceStore, prefix: String, defaults: CaptureSettings) -> CaptureSettings? {
        var v = defaults, found = false
        func b(_ k: String, _ set: (Bool) -> Void) { if store.object(forKey: prefix + k) != nil { set(store.bool(forKey: prefix + k)); found = true } }
        func i(_ k: String, _ set: (Int) -> Void) { if store.object(forKey: prefix + k) != nil { set(store.integer(forKey: prefix + k)); found = true } }
        func d(_ k: String, _ set: (Double) -> Void) { if store.object(forKey: prefix + k) != nil { set(store.double(forKey: prefix + k)); found = true } }
        func s(_ k: String, _ set: (String) -> Void) { if let str = store.string(forKey: prefix + k) { set(str); found = true } }
        b("saveToDisk") { v.saveToDisk = $0 }; b("copyToClipboard") { v.copyToClipboard = $0 }
        b("showQuickAccess") { v.showQuickAccess = $0 }; b("openAnnotator") { v.openAnnotator = $0 }
        s("imageFormat") { if let f = ImageFormat(rawValue: $0) { v.imageFormat = f } }
        d("jpgQuality") { v.jpgQuality = $0 }; b("downscaleRetina") { v.downscaleRetina = $0 }
        s("saveDirectory") { v.saveDirectory = $0 }; s("filePrefix") { v.filePrefix = $0 }
        b("freezeScreen") { v.freezeScreen = $0 }; b("showMagnifier") { v.showMagnifier = $0 }
        b("showCrosshair") { v.showCrosshair = $0 }; b("windowShadow") { v.windowShadow = $0 }
        b("windowBackground") { v.windowBackground = $0 }; b("captureCursor") { v.captureCursor = $0 }
        b("playSounds") { v.playSounds = $0 }; b("hideIconsWhileCapturing") { v.hideIconsWhileCapturing = $0 }
        s("qaPosition") { if let p = QAPosition(rawValue: $0) { v.qaPosition = p } }
        b("qaAutoClose") { v.qaAutoClose = $0 }; i("qaAutoCloseSeconds") { v.qaAutoCloseSeconds = $0 }
        i("recFPS") { v.recFPS = $0 }; b("recSystemAudio") { v.recSystemAudio = $0 }
        b("recMic") { v.recMic = $0 }; b("recShowClicks") { v.recShowClicks = $0 }
        b("recShowKeys") { v.recShowKeys = $0 }; b("recShowCursor") { v.recShowCursor = $0 }
        b("recWebcam") { v.recWebcam = $0 }; b("recCountdown") { v.recCountdown = $0 }
        i("recQuality") { v.recQuality = $0 }; i("gifFPS") { v.gifFPS = $0 }
        i("gifMaxWidth") { v.gifMaxWidth = $0 }; b("keepHistory") { v.keepHistory = $0 }
        i("historyDays") { v.historyDays = $0 }; i("timerSeconds") { v.timerSeconds = $0 }
        b("ocrKeepLineBreaks") { v.ocrKeepLineBreaks = $0 }; b("ocrDetectQR") { v.ocrDetectQR = $0 }
        b("scrollAutoScroll") { v.scrollAutoScroll = $0 }; b("useSystemShortcuts") { v.useSystemShortcuts = $0 }
        b("recStatusItem") { v.recStatusItem = $0 }
        return found ? v : nil
    }
}
