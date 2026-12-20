import Foundation
import UniformTypeIdentifiers
import XCastKit

enum ImageFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case png, jpg, heic, tiff
    var id: String { rawValue }
    var ext: String { rawValue }
    var title: String { rawValue.uppercased() }
    var utType: UTType { switch self { case .png: .png; case .jpg: .jpeg; case .heic: .heic; case .tiff: .tiff } }
    static func from(_ url: URL, fallback: ImageFormat = .png) -> ImageFormat {
        let e = url.pathExtension.lowercased(); return ImageFormat(rawValue: e) ?? (e == "jpeg" ? .jpg : fallback)
    }
}

enum QAPosition: String, CaseIterable, Identifiable, Codable, Sendable { case left, right; var id: String { rawValue } }

struct CaptureSettings: Codable, Equatable, Sendable {
    var saveToDisk = true, copyToClipboard = true, showQuickAccess = true, openAnnotator = false
    var imageFormat: ImageFormat = .png, jpgQuality = 0.9, downscaleRetina = false, saveDirectory = "", filePrefix = "XCast"
    var freezeScreen = false, showMagnifier = false, showCrosshair = false, windowShadow = true, windowBackground = false
    var captureCursor = false, playSounds = true, hideIconsWhileCapturing = false
    var qaPosition: QAPosition = .left, qaAutoClose = false, qaAutoCloseSeconds = 10
    var recFPS = 60, recSystemAudio = false, recMic = false, recShowClicks = true, recShowKeys = false
    var recShowCursor = true, recWebcam = false, recCountdown = true, recQuality = 1, gifFPS = 15, gifMaxWidth = 960
    var keepHistory = true, historyDays = 30, timerSeconds = 5, ocrKeepLineBreaks = true, ocrDetectQR = true
    var useSystemShortcuts = true, recStatusItem = true

    var clampedRecFPS: Int { max(10, recFPS) }
    var clampedGifFPS: Int { max(5, gifFPS) }
    var clampedGifMaxWidth: Int { max(200, gifMaxWidth) }
    var clampedTimerSeconds: Int { max(1, timerSeconds) }
    var saveDirectoryURL: URL {
        if !saveDirectory.isEmpty { return URL(fileURLWithPath: (saveDirectory as NSString).expandingTildeInPath, isDirectory: true) }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    }

    static let storeKey = "capture.settings"
    static var migrations: [SettingsMigration<CaptureSettings>] { [SettingsMigration { readFlat(from: $0, prefix: "capture.", defaults: $1) }] }

    private static func readFlat(from store: PreferenceStore, prefix: String, defaults: CaptureSettings) -> CaptureSettings? {
        var v = defaults, found = false
        let bools: [(String, WritableKeyPath<CaptureSettings, Bool>)] = [
            ("saveToDisk", \.saveToDisk), ("copyToClipboard", \.copyToClipboard), ("showQuickAccess", \.showQuickAccess),
            ("openAnnotator", \.openAnnotator), ("downscaleRetina", \.downscaleRetina), ("freezeScreen", \.freezeScreen),
            ("showMagnifier", \.showMagnifier), ("showCrosshair", \.showCrosshair), ("windowShadow", \.windowShadow),
            ("windowBackground", \.windowBackground), ("captureCursor", \.captureCursor), ("playSounds", \.playSounds),
            ("hideIconsWhileCapturing", \.hideIconsWhileCapturing), ("qaAutoClose", \.qaAutoClose),
            ("recSystemAudio", \.recSystemAudio), ("recMic", \.recMic), ("recShowClicks", \.recShowClicks),
            ("recShowKeys", \.recShowKeys), ("recShowCursor", \.recShowCursor), ("recWebcam", \.recWebcam),
            ("recCountdown", \.recCountdown), ("keepHistory", \.keepHistory), ("ocrKeepLineBreaks", \.ocrKeepLineBreaks),
            ("ocrDetectQR", \.ocrDetectQR), ("useSystemShortcuts", \.useSystemShortcuts), ("recStatusItem", \.recStatusItem),
        ]
        let ints: [(String, WritableKeyPath<CaptureSettings, Int>)] = [
            ("qaAutoCloseSeconds", \.qaAutoCloseSeconds), ("recFPS", \.recFPS), ("recQuality", \.recQuality),
            ("gifFPS", \.gifFPS), ("gifMaxWidth", \.gifMaxWidth), ("historyDays", \.historyDays), ("timerSeconds", \.timerSeconds),
        ]
        for (k, kp) in bools where store.object(forKey: prefix + k) != nil { v[keyPath: kp] = store.bool(forKey: prefix + k); found = true }
        for (k, kp) in ints where store.object(forKey: prefix + k) != nil { v[keyPath: kp] = store.integer(forKey: prefix + k); found = true }
        if store.object(forKey: prefix + "jpgQuality") != nil { v.jpgQuality = store.double(forKey: prefix + "jpgQuality"); found = true }
        if let s = store.string(forKey: prefix + "saveDirectory") { v.saveDirectory = s; found = true }
        if let s = store.string(forKey: prefix + "filePrefix") { v.filePrefix = s; found = true }
        if let s = store.string(forKey: prefix + "imageFormat"), let f = ImageFormat(rawValue: s) { v.imageFormat = f; found = true }
        if let s = store.string(forKey: prefix + "qaPosition"), let p = QAPosition(rawValue: s) { v.qaPosition = p; found = true }
        return found ? v : nil
    }
}
