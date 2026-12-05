import Foundation
import EventKit
import XCastKit

struct CalendarEvent: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let colorHex: String
}

@MainActor
final class CalendarStore: ObservableObject {
    private var eventStore: EKEventStore?
    @Published var events: [CalendarEvent] = []
    @Published var authorized = false
    private var observer: NSObjectProtocol?

    init() {
        authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    private func ensureStore() -> EKEventStore {
        if let eventStore { return eventStore }
        let created = EKEventStore()
        eventStore = created
        if observer == nil {
            observer = MainThread.observe(.EKEventStoreChanged, object: created) { [weak self] in self?.reload() }
        }
        return created
    }

    func start() {
        authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        eventStore = nil
        events = []
    }

    func requestAccess() {
        ensureStore().requestFullAccessToEvents { [weak self] granted, _ in
            MainThread.fromAnyThread {
                guard let self else { return }
                self.authorized = granted
                self.reload()
            }
        }
    }

    func reload() {
        authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        guard authorized else { events = []; return }
        let store = ensureStore()
        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        guard let end = Calendar.current.date(byAdding: .day, value: 7, to: start) else { return }
        let pred = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        events = store.events(matching: pred)
            .filter { $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .prefix(10)
            .map { e in
                let hex = e.calendar.cgColor.flatMap(NSColorHex.hex) ?? "#4F8EF7"
                return CalendarEvent(id: e.eventIdentifier ?? UUID().uuidString, title: e.title ?? "Untitled",
                                     start: e.startDate, end: e.endDate, isAllDay: e.isAllDay, colorHex: hex)
            }
    }
}

enum NSColorHex {
    static func hex(_ c: CGColor) -> String? {
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
            let rgb = c.converted(to: srgb, intent: .defaultIntent, options: nil),
            let comps = rgb.components, comps.count >= 3 else { return nil }
        return String(format: "#%02X%02X%02X", Int(comps[0] * 255), Int(comps[1] * 255), Int(comps[2] * 255))
    }
}
