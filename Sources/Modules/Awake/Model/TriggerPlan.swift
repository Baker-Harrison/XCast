import Foundation

struct TriggerPlan: Equatable {
    var endReason: String?
    var updatedOptions: SessionOptions?
    var start: Trigger?
    var suppressed: Set<UUID>

    static let triggersOffReason = "Triggers were turned off."

    static func noLongerMetReason(_ name: String) -> String { "Conditions for trigger “\(name)” are no longer met." }

    static func make(triggersEnabled: Bool, triggers: [Trigger], current: Session?, suppressed: Set<UUID>,
                     matches: (Trigger) -> Bool) -> TriggerPlan {
        let active = triggers.filter(\.isActive)
        guard triggersEnabled, !active.isEmpty else {
            return TriggerPlan(endReason: current?.isTrigger == true ? triggersOffReason : nil, suppressed: [])
        }
        let matching = active.filter(matches)
        let matchingIDs = Set(matching.map(\.id))
        var plan = TriggerPlan(suppressed: suppressed.intersection(matchingIDs))

        if let current {
            guard case .trigger(let id, let name) = current.kind else { return plan }
            if let still = matching.first(where: { $0.id == id }) {
                if still.options != current.options { plan.updatedOptions = still.options }
                return plan
            }
            plan.endReason = noLongerMetReason(name)
        }
        plan.start = matching.first { !plan.suppressed.contains($0.id) }
        return plan
    }
}
