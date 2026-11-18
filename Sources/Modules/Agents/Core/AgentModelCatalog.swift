import Foundation

public struct AgentModel: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var value: String
    public var displayName: String
    public var summary: String
    public var efforts: [ReasoningEffort]
    public var supportsFast: Bool

    public var id: String { value }

    public init(value: String, displayName: String, summary: String = "",
                efforts: [ReasoningEffort] = ReasoningEffort.allCases, supportsFast: Bool = false) {
        self.value = value
        self.displayName = displayName
        self.summary = summary
        self.efforts = efforts
        self.supportsFast = supportsFast
    }

    public var menuTitle: String {
        displayName.hasPrefix("Claude") ? displayName : "Claude \(displayName)"
    }
}

public struct AgentModelCatalog: Codable, Sendable, Equatable {
    public static let featuredValues = ["opus", "sonnet", "fable", "haiku"]

    public var models: [AgentModel]

    public init(models: [AgentModel]) {
        self.models = models.filter { $0.value != "default" }
    }

    public static let builtIn = AgentModelCatalog(models: [
        AgentModel(value: "opus", displayName: "Opus 5.5", summary: "For complex work and everyday tasks", supportsFast: true),
        AgentModel(value: "sonnet", displayName: "Sonnet 5.5", summary: "Most efficient for simpler tasks"),
        AgentModel(value: "fable", displayName: "Fable 5.2", summary: "For your toughest challenges", supportsFast: true),
        AgentModel(value: "haiku", displayName: "Haiku 5.5", summary: "Fastest for quick answers"),
    ])

    public static func decode(listModelsResponse response: JSONValue) -> AgentModelCatalog? {
        guard let entries = response["models"]?.array else { return nil }
        let models = entries.compactMap { entry -> AgentModel? in
            guard let value = entry["value"]?.string else { return nil }
            let efforts = entry["supportedEffortLevels"]?.array?.compactMap { $0.string.flatMap(ReasoningEffort.init(rawValue:)) }
            return AgentModel(value: value, displayName: entry["displayName"]?.string ?? value,
                              summary: entry["description"]?.string ?? "",
                              efforts: efforts ?? [], supportsFast: entry["supportsFastMode"]?.bool ?? false)
        }
        return models.isEmpty ? nil : AgentModelCatalog(models: models)
    }

    public var featured: [AgentModel] {
        Self.featuredValues.compactMap { value in models.first { $0.value == value } }
    }

    public var others: [AgentModel] {
        models.filter { !Self.featuredValues.contains($0.value) }
    }

    public func model(for value: String) -> AgentModel {
        models.first { $0.value == value } ?? AgentModel(value: value, displayName: value)
    }

    public func displayName(for value: String) -> String {
        model(for: value).displayName
    }

    public func matching(_ query: String) -> [AgentModel] {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return featured }
        return models.filter {
            $0.displayName.lowercased().contains(needle) || $0.value.lowercased().contains(needle)
                || $0.menuTitle.lowercased().contains(needle)
        }
    }
}
