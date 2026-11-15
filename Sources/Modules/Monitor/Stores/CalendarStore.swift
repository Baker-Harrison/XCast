import Foundation
import EventKit

struct CalendarEvent: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let colorHex: String
}

final class CalendarStore: ObservableObject {
    static let shared = CalendarStore()
    private let store = EKEventStore()
    @Published var events: [CalendarEvent] = []
    @Published var authorized = false
    private var observer: NSObjectProtocol?

    init() {
        authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    /// Follows calendar changes while System Monitor is running.
    func start() {
        guard observer == nil else { return }
        authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.reload()
        }
    }

    func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    func requestAccess() {
        store.requestFullAccessToEvents { granted, _ in
            DispatchQueue.main.async {
                self.authorized = granted
                self.reload()
            }
        }
    }

    func reload() {
        guard authorized else { events = []; return }
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: 7, to: start)!
        let pred = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        events = store.events(matching: pred)
            .filter { $0.endDate > Date() }
            .sorted { $0.startDate < $1.startDate }
            .prefix(10)
            .map { e in
                let c = e.calendar.cgColor.flatMap { NSColorHex.hex($0) } ?? "#4F8EF7"
                return CalendarEvent(id: e.eventIdentifier ?? UUID().uuidString, title: e.title ?? "Untitled",
                                     start: e.startDate, end: e.endDate, isAllDay: e.isAllDay, colorHex: c)
            }
    }
}

enum NSColorHex {
    static func hex(_ c: CGColor) -> String? {
        guard let rgb = c.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil),
              let comps = rgb.components, comps.count >= 3 else { return nil }
        return String(format: "#%02X%02X%02X", Int(comps[0] * 255), Int(comps[1] * 255), Int(comps[2] * 255))
    }
}
