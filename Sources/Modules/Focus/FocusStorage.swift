import AppKit
import Carbon.HIToolbox
import SwiftUI
import XCastKit

enum FocusStorage {
    static let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("XCast", isDirectory: true)
            .appendingPathComponent("Focus Timer", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let legacy = base.appendingPathComponent("Tomato2", isDirectory: true).appendingPathComponent("sessions.json")
        let target = url.appendingPathComponent("sessions.json")
        if !FileManager.default.fileExists(atPath: target.path), FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.copyItem(at: legacy, to: target)
        }
        return url
    }()

    static var sessionsURL: URL { directory.appendingPathComponent("sessions.json") }
}
