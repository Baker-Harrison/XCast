import Combine
import Foundation

public struct SettingsMigration<Value: Codable> {
    let recover: (_ preferences: PreferenceStore, _ defaults: Value) -> Value?

    public init(_ recover: @escaping (_ preferences: PreferenceStore, _ defaults: Value) -> Value?) {
        self.recover = recover
    }

    public static func legacyDomain(_ domain: String, key: String,
                                    adjusting adjust: @escaping (inout Value) -> Void = { _ in }) -> SettingsMigration {
        SettingsMigration { preferences, defaults in
            guard preferences.isStandard,
                  let legacy = PreferenceStore.suite(named: domain),
                  var value = SettingsCoding.decode(Value.self, from: legacy.data(forKey: key), fillingGapsFrom: defaults)
            else { return nil }
            adjust(&value)
            return value
        }
    }
}

public enum SettingsCoding {
    public static func decode<Value: Decodable>(_ type: Value.Type, from data: Data?) -> Value? {
        data.flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    public static func decode<Value: Codable>(_ type: Value.Type, from data: Data?, fillingGapsFrom defaults: Value) -> Value? {
        guard let data,
              let stored = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let defaultData = try? JSONEncoder().encode(defaults),
              var merged = try? JSONSerialization.jsonObject(with: defaultData) as? [String: Any]
        else { return decode(type, from: data) }
        merged.merge(stored) { _, stored in stored }
        guard let mergedData = try? JSONSerialization.data(withJSONObject: merged) else { return nil }
        return decode(type, from: mergedData) ?? decode(type, from: data)
    }
}

@MainActor
public final class SettingsStore<Value: Codable & Equatable>: ObservableObject {
    public typealias Change = (old: Value, new: Value)

    @Published public var value: Value {
        didSet {
            guard value != oldValue else { return }
            persist()
            changes.send((oldValue, value))
        }
    }

    public let changes = PassthroughSubject<Change, Never>()
    public let defaults: Value
    public let key: String
    private let preferences: PreferenceStore

    public init(key: String, defaults: Value, preferences: PreferenceStore, migrations: [SettingsMigration<Value>] = []) {
        self.key = key
        self.defaults = defaults
        self.preferences = preferences
        if let stored = SettingsCoding.decode(Value.self, from: preferences.data(forKey: key), fillingGapsFrom: defaults) {
            value = stored
        } else {
            var recovered: Value?
            for migration in migrations {
                if let candidate = migration.recover(preferences, defaults) {
                    recovered = candidate
                    break
                }
            }
            if let recovered {
                value = recovered
                persist()
            } else {
                value = defaults
            }
        }
    }

    public func update(_ change: (inout Value) -> Void) {
        var copy = value
        change(&copy)
        value = copy
    }

    public func reset() { value = defaults }

    public func export(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: url)
    }

    public func importValue(from url: URL) throws {
        value = try JSONDecoder().decode(Value.self, from: Data(contentsOf: url))
    }

    private func persist() {
        preferences.encode(value, forKey: key)
    }
}
