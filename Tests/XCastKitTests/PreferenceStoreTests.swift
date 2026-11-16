import Foundation
import Testing
@testable import XCastKit

@Suite struct PreferenceStoreTests {
    private struct Payload: Codable, Equatable { var name: String; var count: Int }

    @Test func codableValuesRoundTrip() {
        let store = PreferenceStore.isolated(named: "xcast.tests.\(UUID().uuidString)")
        defer { store.reset() }
        store.encode(Payload(name: "a", count: 2), forKey: "payload")
        #expect(store.decode(Payload.self, forKey: "payload") == Payload(name: "a", count: 2))
    }

    @Test func legacyDomainIsUsedWhenCurrentKeyIsMissing() {
        let legacyName = "xcast.tests.legacy.\(UUID().uuidString)"
        let legacy = PreferenceStore.isolated(named: legacyName)
        let current = PreferenceStore.isolated(named: "xcast.tests.current.\(UUID().uuidString)")
        defer { legacy.reset(); current.reset() }
        legacy.encode(Payload(name: "old", count: 1), forKey: "old.key")
        let found = current.decode(Payload.self, forKey: "new.key", legacyDomain: legacyName, legacyKey: "old.key")
        #expect(found == Payload(name: "old", count: 1))
    }

    @Test func missingKeysReadAsAbsent() {
        let store = PreferenceStore.isolated(named: "xcast.tests.\(UUID().uuidString)")
        defer { store.reset() }
        #expect(!store.contains("nothing"))
        #expect(store.decode(Payload.self, forKey: "nothing") == nil)
    }
}
