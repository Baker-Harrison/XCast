import AppKit
import UniformTypeIdentifiers

enum ImageFormat: String, CaseIterable, Identifiable, Sendable {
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

enum QAPosition: String, CaseIterable, Identifiable, Sendable {
    case left, right
    var id: String { rawValue }
}

enum K {
    static let all = [saveToDisk, copyToClipboard, showQuickAccess, openAnnotator, imageFormat, jpgQuality, downscaleRetina, saveDirectory, filePrefix, freezeScreen, showMagnifier, showCrosshair, windowShadow, windowBackground, captureCursor, playSounds, hideIconsWhileCapturing, qaPosition, qaAutoClose, qaAutoCloseSeconds, recFPS, recSystemAudio, recMic, recShowClicks, recShowKeys, recShowCursor, recWebcam, recCountdown, recQuality, gifFPS, gifMaxWidth, keepHistory, historyDays, timerSeconds, ocrKeepLineBreaks, ocrDetectQR, scrollAutoScroll, useSystemShortcuts, recStatusItem]
    static let saveToDisk = "capture.saveToDisk"
    static let copyToClipboard = "capture.copyToClipboard"
    static let showQuickAccess = "capture.showQuickAccess"
    static let openAnnotator = "capture.openAnnotator"
    static let imageFormat = "capture.imageFormat"
    static let jpgQuality = "capture.jpgQuality"
    static let downscaleRetina = "capture.downscaleRetina"
    static let saveDirectory = "capture.saveDirectory"
    static let filePrefix = "capture.filePrefix"
    static let freezeScreen = "capture.freezeScreen"
    static let showMagnifier = "capture.showMagnifier"
    static let showCrosshair = "capture.showCrosshair"
    static let windowShadow = "capture.windowShadow"
    static let windowBackground = "capture.windowBackground"
    static let captureCursor = "capture.captureCursor"
    static let playSounds = "capture.playSounds"
    static let hideIconsWhileCapturing = "capture.hideIconsWhileCapturing"
    static let qaPosition = "capture.qaPosition"
    static let qaAutoClose = "capture.qaAutoClose"
    static let qaAutoCloseSeconds = "capture.qaAutoCloseSeconds"
    static let recFPS = "capture.recFPS"
    static let recSystemAudio = "capture.recSystemAudio"
    static let recMic = "capture.recMic"
    static let recShowClicks = "capture.recShowClicks"
    static let recShowKeys = "capture.recShowKeys"
    static let recShowCursor = "capture.recShowCursor"
    static let recWebcam = "capture.recWebcam"
    static let recCountdown = "capture.recCountdown"
    static let recQuality = "capture.recQuality"
    static let gifFPS = "capture.gifFPS"
    static let gifMaxWidth = "capture.gifMaxWidth"
    static let keepHistory = "capture.keepHistory"
    static let historyDays = "capture.historyDays"
    static let timerSeconds = "capture.timerSeconds"
    static let ocrKeepLineBreaks = "capture.ocrKeepLineBreaks"
    static let ocrDetectQR = "capture.ocrDetectQR"
    static let scrollAutoScroll = "capture.scrollAutoScroll"
    static let useSystemShortcuts = "capture.useSystemShortcuts"
    static let recStatusItem = "capture.recStatusItem"
}

enum Prefs {
    static var d: UserDefaults { .standard }

    /// Where the standalone app kept its settings (bundle id of the old app).
    static let legacyDomain = "com.xshot.app"
    private static let migratedKey = "capture.migratedLegacyDefaults"

    /// Copies settings and shortcuts from the old app's defaults domain, once.
    static func migrateLegacyDefaults() {
        guard !d.bool(forKey: migratedKey) else { return }
        d.set(true, forKey: migratedKey)
        guard let old = UserDefaults(suiteName: legacyDomain)?.dictionaryRepresentation() else { return }
        let prefixed = Set(K.all)
        for (key, value) in old {
            if prefixed.contains("capture." + key) || key.hasPrefix("hotkey.") {
                if d.object(forKey: "capture." + key) == nil { d.set(value, forKey: "capture." + key) }
            }
        }
    }

    static func registerDefaults() {
        d.register(defaults: [
            K.saveToDisk: true,
            K.copyToClipboard: false,
            K.showQuickAccess: true,
            K.openAnnotator: false,
            K.imageFormat: ImageFormat.png.rawValue,
            K.jpgQuality: 0.9,
            K.downscaleRetina: false,
            K.saveDirectory: "",
            K.filePrefix: "XCast",
            K.freezeScreen: false,
            K.showMagnifier: false,
            K.showCrosshair: false,
            K.windowShadow: true,
            K.windowBackground: false,
            K.captureCursor: false,
            K.playSounds: true,
            K.hideIconsWhileCapturing: false,
            K.qaPosition: QAPosition.left.rawValue,
            K.qaAutoClose: false,
            K.qaAutoCloseSeconds: 10,
            K.recFPS: 60,
            K.recSystemAudio: false,
            K.recMic: false,
            K.recShowClicks: true,
            K.recShowKeys: false,
            K.recShowCursor: true,
            K.recWebcam: false,
            K.recCountdown: true,
            K.recQuality: 1, // 0 low, 1 high, 2 max
            K.gifFPS: 15,
            K.gifMaxWidth: 960,
            K.keepHistory: true,
            K.historyDays: 30,
            K.timerSeconds: 5,
            K.ocrKeepLineBreaks: true,
            K.ocrDetectQR: true,
            K.useSystemShortcuts: true,
            K.recStatusItem: true,
        ])
    }

    static var saveToDisk: Bool { d.bool(forKey: K.saveToDisk) }
    static var copyToClipboard: Bool { d.bool(forKey: K.copyToClipboard) }
    static var showQuickAccess: Bool { d.bool(forKey: K.showQuickAccess) }
    static var openAnnotator: Bool { d.bool(forKey: K.openAnnotator) }
    static var imageFormat: ImageFormat { ImageFormat(rawValue: d.string(forKey: K.imageFormat) ?? "png") ?? .png }
    static var jpgQuality: Double { d.double(forKey: K.jpgQuality) }
    static var downscaleRetina: Bool { d.bool(forKey: K.downscaleRetina) }
    static var filePrefix: String { d.string(forKey: K.filePrefix) ?? "XCast" }
    static var freezeScreen: Bool { d.bool(forKey: K.freezeScreen) }
    static var showMagnifier: Bool { d.bool(forKey: K.showMagnifier) }
    static var showCrosshair: Bool { d.bool(forKey: K.showCrosshair) }
    static var windowShadow: Bool { d.bool(forKey: K.windowShadow) }
    static var windowBackground: Bool { d.bool(forKey: K.windowBackground) }
    static var captureCursor: Bool { d.bool(forKey: K.captureCursor) }
    static var playSounds: Bool { d.bool(forKey: K.playSounds) }
    static var hideIconsWhileCapturing: Bool { d.bool(forKey: K.hideIconsWhileCapturing) }
    static var qaPosition: QAPosition { QAPosition(rawValue: d.string(forKey: K.qaPosition) ?? "left") ?? .left }
    static var qaAutoClose: Bool { d.bool(forKey: K.qaAutoClose) }
    static var qaAutoCloseSeconds: Int { d.integer(forKey: K.qaAutoCloseSeconds) }
    static var recFPS: Int { max(10, d.integer(forKey: K.recFPS)) }
    static var recQuality: Int { d.integer(forKey: K.recQuality) }
    static var gifFPS: Int { max(5, d.integer(forKey: K.gifFPS)) }
    static var gifMaxWidth: Int { max(200, d.integer(forKey: K.gifMaxWidth)) }
    static var keepHistory: Bool { d.bool(forKey: K.keepHistory) }
    static var historyDays: Int { d.integer(forKey: K.historyDays) }
    static var timerSeconds: Int { max(1, d.integer(forKey: K.timerSeconds)) }
    static var ocrKeepLineBreaks: Bool { d.bool(forKey: K.ocrKeepLineBreaks) }
    static var ocrDetectQR: Bool { d.bool(forKey: K.ocrDetectQR) }
    static var useSystemShortcuts: Bool { d.bool(forKey: K.useSystemShortcuts) }
    static var recStatusItem: Bool { d.bool(forKey: K.recStatusItem) }

    static var saveDirectory: URL {
        if let p = d.string(forKey: K.saveDirectory), !p.isEmpty {
            return URL(fileURLWithPath: (p as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first!
    }
}
