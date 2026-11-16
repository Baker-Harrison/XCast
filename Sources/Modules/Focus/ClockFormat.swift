import AppKit
import XCastKit
import Combine
import Foundation

enum ClockFormat {
    static func clock(_ seconds: TimeInterval) -> String {
        let overtime = seconds < -0.5
        let total = Int(abs(seconds).rounded(.down))
        let minutes = total / 60
        let secs = total % 60
        let body = String(format: "%d:%02d", minutes, secs)
        return overtime ? "+" + body : body
    }

    static func menu(_ seconds: TimeInterval, hideSeconds: Bool) -> String {
        if !hideSeconds { return clock(seconds) }
        let overtime = seconds < -0.5
        let minutes = Int((abs(seconds) / 60).rounded(.down))
        if minutes < 1 { return overtime ? "+1m" : "<1m" }
        return overtime ? "+\(minutes)m" : "\(minutes)m"
    }
}
