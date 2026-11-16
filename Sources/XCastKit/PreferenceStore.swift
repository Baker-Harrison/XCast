import Foundation

public struct PreferenceStore: Sendable {
    public static let standard = PreferenceStore(suiteName: nil)

    private let suiteName: String?

    private init(suiteName: String?) {
        self.suiteName = suiteName
    }

    private var defaults: UserDefaults {
        suiteName.flatMap { UserDefaults(suiteName: $0) } ?? UserDefaults.standard
    }

    public static func suite(named name: String) -> PreferenceStore? {
        UserDefaults(suiteName: name) == nil ? nil : PreferenceStore(suiteName: name)
    }

    public static func isolated(named name: String) -> PreferenceStore {
        UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
        return PreferenceStore(suiteName: name)
    }

    public func reset() {
        guard let suiteName else { return }
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    public var isStandard: Bool { suiteName == nil }

    public func bool(forKey key: String) -> Bool { defaults.bool(forKey: key) }
    public func string(forKey key: String) -> String? { defaults.string(forKey: key) }
    public func double(forKey key: String) -> Double { defaults.double(forKey: key) }
    public func integer(forKey key: String) -> Int { defaults.integer(forKey: key) }
    public func data(forKey key: String) -> Data? { defaults.data(forKey: key) }
    public func stringArray(forKey key: String) -> [String]? { defaults.stringArray(forKey: key) }
    public func object(forKey key: String) -> Any? { defaults.object(forKey: key) }
    public func contains(_ key: String) -> Bool { defaults.object(forKey: key) != nil }
    public func set(_ value: Any?, forKey key: String) { defaults.set(value, forKey: key) }
    public func removeObject(forKey key: String) { defaults.removeObject(forKey: key) }
    public func register(defaults values: [String: Any]) { defaults.register(defaults: values) }
    public func dictionaryRepresentation() -> [String: Any] { defaults.dictionaryRepresentation() }

    public func decode<Value: Decodable>(_ type: Value.Type, forKey key: String) -> Value? {
        data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    public func decode<Value: Decodable>(_ type: Value.Type, forKey key: String, legacyDomain: String, legacyKey: String) -> Value? {
        decode(type, forKey: key) ?? PreferenceStore.suite(named: legacyDomain)?.decode(type, forKey: legacyKey)
    }

    public func encode<Value: Encodable>(_ value: Value, forKey key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }
}
