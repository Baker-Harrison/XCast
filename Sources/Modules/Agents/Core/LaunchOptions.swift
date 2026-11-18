import Foundation

public enum ReasoningEffort: String, Codable, Sendable, CaseIterable, Identifiable {
    case low, medium, high, xhigh, max

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        case .xhigh: "Extra High"
        case .max: "Max"
        }
    }
}

public enum AgentPermissionMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case auto
    case acceptEdits
    case manual
    case plan
    case dontAsk
    case bypassPermissions

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .auto: "Auto"
        case .acceptEdits: "Accept edits"
        case .manual: "Ask every time"
        case .plan: "Plan only"
        case .dontAsk: "Don't ask"
        case .bypassPermissions: "Full access"
        }
    }

    public var explanation: String {
        switch self {
        case .auto: "Claude Code decides what is safe and asks about the rest"
        case .acceptEdits: "File edits run without asking; commands still ask"
        case .manual: "Every tool call asks first"
        case .plan: "Reads and plans, never edits"
        case .dontAsk: "Anything that would ask is denied"
        case .bypassPermissions: "Every tool call runs without asking"
        }
    }

    public var symbol: String {
        switch self {
        case .auto: "wand.and.stars"
        case .acceptEdits: "pencil.and.outline"
        case .manual: "hand.raised"
        case .plan: "list.bullet.clipboard"
        case .dontAsk: "nosign"
        case .bypassPermissions: "shield.slash"
        }
    }
}

public enum AgentSpeed: String, Codable, Sendable, CaseIterable {
    case standard, fast
}

public struct LaunchOptions: Codable, Sendable, Equatable {
    public var model: String
    public var effort: ReasoningEffort
    public var permissionMode: AgentPermissionMode
    public var ultracode: Bool
    public var speed: AgentSpeed

    public init(model: String = "opus", effort: ReasoningEffort = .medium, permissionMode: AgentPermissionMode = .auto,
                ultracode: Bool = false, speed: AgentSpeed = .standard) {
        self.model = model
        self.effort = effort
        self.permissionMode = permissionMode
        self.ultracode = ultracode
        self.speed = speed
    }

    public static let standard = LaunchOptions()

    public var flagSettings: JSONValue {
        var settings: [String: JSONValue] = ["effortLevel": .string(effort.rawValue)]
        if ultracode { settings["ultracode"] = .bool(true) }
        if speed == .fast { settings["fastMode"] = .bool(true) }
        return .object(settings)
    }

    public func needsRestart(comparedTo running: LaunchOptions) -> Bool {
        effort != running.effort || ultracode != running.ultracode || speed != running.speed
    }
}
