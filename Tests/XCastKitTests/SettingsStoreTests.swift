import Foundation
import Testing
@testable import XCastKit

@MainActor
struct SettingsStoreTests {
    struct Sample: Codable, Equatable {
        var name = "default"
        var count = 1
    }

    struct SampleV1: Codable { var name: String }

    private let preferences = PreferenceStore.isolated(named: "xcast.settings-store-tests.\(UUID().uuidString)")

    @Test func startsFromDefaultsWhenNothingIsStored() {
        let store = SettingsStore(key: "sample", defaults: Sample(), preferences: preferences)
        #expect(store.value == Sample())
    }

    @Test func persistsChangesForTheNextLaunch() {
        SettingsStore(key: "sample", defaults: Sample(), preferences: preferences).update { $0.count = 5 }
        #expect(SettingsStore(key: "sample", defaults: Sample(), preferences: preferences).value.count == 5)
    }

    @Test func fieldsAddedAfterSavingFallBackToTheirDefaults() {
        preferences.encode(SampleV1(name: "kept"), forKey: "sample")
        let store = SettingsStore(key: "sample", defaults: Sample(), preferences: preferences)
        #expect(store.value == Sample(name: "kept", count: 1))
    }

    @Test func migrationsRunOnlyWhenNothingIsStoredAndAreSavedForward() {
        var runs = 0
        let migration = SettingsMigration<Sample> { _, _ in
            runs += 1
            return Sample(name: "migrated", count: 9)
        }
        let first = SettingsStore(key: "sample", defaults: Sample(), preferences: preferences, migrations: [migration])
        let second = SettingsStore(key: "sample", defaults: Sample(), preferences: preferences, migrations: [migration])
        #expect(first.value.name == "migrated")
        #expect(second.value.count == 9)
        #expect(runs == 1)
    }

    @Test func publishesEachRealChangeWithItsPreviousValue() {
        let store = SettingsStore(key: "sample", defaults: Sample(), preferences: preferences)
        var seen: [Int] = []
        let subscription = store.changes.sink { seen.append($0.old.count * 10 + $0.new.count) }
        store.update { $0.count = 2 }
        store.update { $0.count = 2 }
        store.reset()
        #expect(seen == [12, 21])
        subscription.cancel()
    }

    @Test func exportAndImportRoundTrip() throws {
        let store = SettingsStore(key: "sample", defaults: Sample(), preferences: preferences)
        store.update { $0.name = "exported" }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("settings-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try store.export(to: url)
        store.reset()
        try store.importValue(from: url)
        #expect(store.value.name == "exported")
    }
}
