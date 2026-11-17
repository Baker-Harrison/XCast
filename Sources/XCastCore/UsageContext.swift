import Foundation

public struct UsageContext: Sendable {
    public var now: Date
    public var frontApp: String?
    public var calendar: Calendar

    public init(now: Date = Date(), frontApp: String? = nil, calendar: Calendar = .current) {
        self.now = now
        self.frontApp = frontApp
        self.calendar = calendar
    }
}
