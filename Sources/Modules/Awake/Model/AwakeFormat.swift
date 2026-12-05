import Foundation

enum AwakeFormat {
    static let durationPresets = [15, 30, 45, 60, 120, 180, 240, 480, 720]
    static let extensionPresets = [15, 30, 60, 120]

    static func duration(_ t: TimeInterval) -> String {
        let s = Int(t.rounded())
        let d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
        if d > 0 { return h > 0 ? "\(d)d \(h)h" : "\(d)d" }
        if h > 0 { return m > 0 ? "\(h)h \(m)m" : "\(h)h" }
        if m > 0 { return "\(m)m" }
        return "\(s)s"
    }

    static func countdown(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }

    static func dateTime(_ d: Date) -> String {
        Calendar.current.isDateInToday(d) ? time(d) : d.formatted(date: .abbreviated, time: .shortened)
    }

    static func minutesOrHours(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) Minute\(minutes == 1 ? "" : "s")" : "\(minutes / 60) Hour\(minutes == 60 ? "" : "s")"
    }
}

enum AwakeDurationQuery {
    static let longest: TimeInterval = 7 * 86400
    private static let regex = try? NSRegularExpression(
        pattern: #"^(?:keep\s+)?(?:awake|caffeinate|amphetamine|coffee)\s+(?:for\s+)?(\d+(?:\.\d+)?)\s*(s|secs?|seconds?|m|mins?|minutes?|h|hrs?|hours?)?$"#
    )

    static func seconds(in query: String) -> TimeInterval? {
        let text = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard let regex,
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let numberRange = Range(match.range(at: 1), in: text),
              let number = Double(text[numberRange]), number > 0 else { return nil }
        let unit = Range(match.range(at: 2), in: text).map { String(text[$0]) } ?? "m"
        let multiplier: Double = unit.hasPrefix("h") ? 3600 : unit.hasPrefix("s") ? 1 : 60
        let seconds = number * multiplier
        return seconds <= longest ? seconds : nil
    }
}
