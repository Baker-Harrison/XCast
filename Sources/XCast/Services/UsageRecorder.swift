import AppKit
import XCastCore
import XCastKit

@MainActor
final class UsageRecorder {
    private(set) var frecency: FrecencyStore
    private(set) var history: UsageHistory
    private let settings: AppSettings
    private let files: JSONFileStore
    private let previousApp: @MainActor () -> NSRunningApplication?
    private static let frecencyFileName = "frecency.json"
    private static let historyFileName = "usage.json"

    init(settings: AppSettings,
         files: JSONFileStore = JSONFileStore(directory: JSONFileStore.applicationSupportDirectory),
         previousApp: @escaping @MainActor () -> NSRunningApplication? = { NSWorkspace.shared.frontmostApplication }) {
        self.settings = settings
        self.files = files
        self.previousApp = previousApp
        frecency = files.load(FrecencyStore.self, from: UsageRecorder.frecencyFileName) ?? FrecencyStore()
        history = files.load(UsageHistory.self, from: UsageRecorder.historyFileName) ?? UsageHistory()
    }

    var isPersonalized: Bool { settings.personalizedRankingEnabled }

    func currentContext() -> UsageContext {
        UsageContext(frontApp: previousApp()?.bundleIdentifier)
    }

    func record(_ id: String, query: String) {
        frecency.record(id)
        files.saveInBackground(frecency, to: UsageRecorder.frecencyFileName)
        guard isPersonalized else { return }
        history.record(id, query: query, context: currentContext())
        files.saveInBackground(history, to: UsageRecorder.historyFileName)
    }

    func remove(_ id: String) {
        frecency.remove(id)
        history.remove(id)
        files.saveInBackground(frecency, to: UsageRecorder.frecencyFileName)
        files.saveInBackground(history, to: UsageRecorder.historyFileName)
    }

    func clearLearnedData() {
        history.clear()
        files.saveInBackground(history, to: UsageRecorder.historyFileName)
    }

    func score(for id: String) -> Double { frecency.score(for: id) }

    func rankingSignals(query: String) -> (boosts: [String: Double], learned: [String: Double]) {
        isPersonalized ? history.rankingSignals(query: query, context: currentContext()) : ([:], [:])
    }

    func boosts(query: String) -> [String: Double] {
        isPersonalized ? history.boosts(query: query, context: currentContext()) : [:]
    }

    func learnedStrength(query: String) -> [String: Double] {
        isPersonalized ? history.learnedStrength(query: query, context: currentContext()) : [:]
    }

    func predictions(limit: Int) -> [String] {
        guard isPersonalized else { return frecency.topIDs(limit: limit) }
        return history.predictions(context: currentContext(), frecency: frecency, limit: limit)
    }
}
