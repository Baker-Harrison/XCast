import EventKit
import Foundation
import Observation
import SwiftUI
import XCastKit

struct CalendarEvent: Identifiable, Equatable, Sendable { let id: String, title: String, start: Date, end: Date, isAllDay: Bool, color: Color }

@Observable
@MainActor
final class CalendarStore {
    var events: [CalendarEvent] = []
    var authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
    @ObservationIgnored private var eventStore: EKEventStore?
    @ObservationIgnored private var observer: NSObjectProtocol?

    private func ensureStore() -> EKEventStore {
        if let eventStore { return eventStore }
        let created = EKEventStore(); eventStore = created
        if observer == nil { observer = MainThread.observe(.EKEventStoreChanged, object: created) { [weak self] in self?.reload() } }
        return created
    }

    func stop() { if let observer { NotificationCenter.default.removeObserver(observer) }; observer = nil; eventStore = nil; events = [] }
    func requestAccess() { ensureStore().requestFullAccessToEvents { [weak self] granted, _ in MainThread.fromAnyThread { self?.authorized = granted; self?.reload() } } }

    func reload() {
        authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        guard authorized else { events = []; return }
        let store = ensureStore(), now = Date(), start = Calendar.current.startOfDay(for: now)
        guard let end = Calendar.current.date(byAdding: .day, value: 7, to: start) else { return }
        events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
            .filter { $0.endDate > now }.sorted { $0.startDate < $1.startDate }.prefix(10)
            .map { CalendarEvent(id: $0.eventIdentifier ?? UUID().uuidString, title: $0.title ?? "Untitled", start: $0.startDate, end: $0.endDate,
                                 isAllDay: $0.isAllDay, color: $0.calendar.cgColor.map(Color.init(cgColor:)) ?? XCastStatus.telemetry) }
    }
}
