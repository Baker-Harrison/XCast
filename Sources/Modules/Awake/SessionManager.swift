import AppKit
import XCastKit

@MainActor
final class SessionManager: ObservableObject {
    static let shared = SessionManager()

    @Published private(set) var session: Session?
    var onChange: (() -> Void)?

    private var systemAssertion: PowerAssertion?
    private var displayAssertion: PowerAssertion?
    private var timer: Timer?
    private var tickCount = 0
    private var lastCursorMove = Date()
    private var lastDriveAlive = Date.distantPast
    private var probingDownload = false
    private var downloadSize: UInt64 = 0
    private var downloadLastChange = Date()
    private var warnedBeforeEnd = false

    private var settings: Settings { .shared }
    var isActive: Bool { session != nil }

    func startDefault() { start(settings.defaultSessionKind) }

    func start(_ kind: SessionKind, options: SessionOptions? = nil) {
        if let old = session { recordStats(for: old) }

        let opts = options ?? settings.prefs.defaultOptions
        var s = Session(kind: kind, options: opts, started: Date())
        switch kind {
        case .duration(let t): s.endDate = Date().addingTimeInterval(t)
        case .untilDate(let d): s.endDate = d
        case .whileDownloading(let path):
            downloadSize = Self.fileSize(path) ?? 0
            downloadLastChange = Date()
        default: break
        }
        session = s
        warnedBeforeEnd = false
        lastCursorMove = Date()
        lastDriveAlive = .distantPast

        applyAssertions()
        reconcileClosedDisplay()
        startTimer()
        settings.prefs.stats.sessions += 1

        if settings.prefs.notifyOnStart {
            XCastNotifier.post(title: "Session started", body: kind.title)
        }
        onChange?()
    }

    func end(reason: String?, notify: Bool = true) {
        guard let s = session else { return }
        recordStats(for: s)
        session = nil
        timer?.invalidate(); timer = nil
        applyAssertions()
        reconcileClosedDisplay()
        if notify && settings.prefs.notifyOnEnd {
            XCastNotifier.post(title: "Session ended", body: reason ?? s.kind.title)
        }
        onChange?()
    }

    func updateOptions(_ options: SessionOptions) {
        guard session != nil else { return }
        session?.options = options
        applyAssertions()
        reconcileClosedDisplay()
        onChange?()
    }

    func extend(by seconds: TimeInterval) {
        guard let end = session?.endDate else { return }
        session?.endDate = max(end, Date()).addingTimeInterval(seconds)
        if case .duration = session?.kind {
            session?.kind = .duration(session!.endDate!.timeIntervalSince(session!.started))
        }
        warnedBeforeEnd = false
        onChange?()
    }

    func recoverClosedDisplayIfNeeded() {
        if ClosedDisplay.isEngaged { ClosedDisplay.set(false) }
    }

    private func recordStats(for s: Session) {
        let elapsed = Date().timeIntervalSince(s.started)
        settings.prefs.stats.totalSeconds += elapsed
        settings.prefs.stats.longestSeconds = max(settings.prefs.stats.longestSeconds, elapsed)
    }

    private func applyAssertions() {
        guard let s = session else {
            systemAssertion = nil
            displayAssertion = nil
            return
        }
        let reason = "XCast Keep Awake: \(s.kind.title)"
        systemAssertion = PowerAssertion(type: PowerAssertion.preventSystemSleep, reason: reason)
        displayAssertion = s.options.allowDisplaySleep ? nil : PowerAssertion(type: PowerAssertion.preventDisplaySleep, reason: reason)
    }

    private func reconcileClosedDisplay() {
        let wanted = session?.options.preventClosedDisplaySleep ?? false
        guard wanted != ClosedDisplay.isEngaged else { return }
        if !ClosedDisplay.set(wanted), wanted {
            session?.options.preventClosedDisplaySleep = false
        }
    }

    private func startTimer() {
        timer?.invalidate()
        tickCount = 0
        timer = MainThread.repeating(every: 1, tolerance: 0.2) { [weak self] in self?.tick() }
    }

    private func tick() {
        guard let s = session else { return }
        tickCount += 1
        let now = Date()

        if let deadline = s.endDate {
            if now >= deadline { end(reason: "The session’s time is up."); return }
            let warn = settings.prefs.notifyBeforeEndMinutes
            if warn > 0, !warnedBeforeEnd, deadline.timeIntervalSince(now) <= Double(warn * 60) {
                warnedBeforeEnd = true
                XCastNotifier.post(title: "Session ending soon", body: "Your session ends in \(warn) minute\(warn == 1 ? "" : "s").")
            }
        }

        switch s.kind {
        case .whileApp(let bundleID, let name) where tickCount % 2 == 0:
            if !NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == bundleID }) {
                end(reason: "\(name) is no longer running."); return
            }
        case .whileDownloading(let path) where tickCount % 5 == 0:
            probeDownload(path, started: s.started)
        default: break
        }

        if tickCount % 5 == 0, s.options.endOnBatteryPower || s.options.batteryThresholdEnabled {
            let p = SystemProbe.power()
            if s.options.endOnBatteryPower && !p.onAC {
                end(reason: "Your Mac switched to battery power."); return
            }
            if s.options.batteryThresholdEnabled, !p.onAC, let pct = p.batteryPercent, pct <= s.options.batteryThreshold {
                end(reason: "Battery dropped to \(pct)%."); return
            }
        }

        if s.options.moveCursor, now.timeIntervalSince(lastCursorMove) >= Double(s.options.moveCursorMinutes * 60) {
            lastCursorMove = now
            if SystemProbe.idleSeconds() >= 30 { Self.nudgeCursor() }
        }

        let prefs = settings.prefs
        if prefs.driveAliveEnabled, !prefs.driveAliveVolumes.isEmpty,
           now.timeIntervalSince(lastDriveAlive) >= Double(max(10, prefs.driveAliveIntervalSeconds)) {
            lastDriveAlive = now
            DriveAlive.ping(volumes: prefs.driveAliveVolumes)
        }

        onChange?()
    }

    private func probeDownload(_ path: String, started id: Date) {
        guard !probingDownload else { return }
        probingDownload = true
        Task.detached(priority: .utility) {
            let size = Self.fileSize(path)
            await MainActor.run { self.applyDownloadProbe(size, path: path, sessionID: id) }
        }
    }

    private func applyDownloadProbe(_ size: UInt64?, path: String, sessionID: Date) {
        probingDownload = false
        guard let s = session, s.started == sessionID else { return }
        guard let size else {
            end(reason: "Download finished: “\((path as NSString).lastPathComponent)”.")
            return
        }
        let now = Date()
        if size != downloadSize {
            downloadSize = size
            downloadLastChange = now
        } else if now.timeIntervalSince(downloadLastChange) > 120 {
            end(reason: "Download appears to be finished (no progress for 2 minutes).")
        }
    }

    private static func nudgeCursor() {
        PowerAssertion.declareUserActivity()
        guard let location = CGEvent(source: nil)?.location else { return }
        CGWarpMouseCursorPosition(CGPoint(x: location.x + 1, y: location.y))
        CGWarpMouseCursorPosition(location)
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    nonisolated private static func fileSize(_ path: String) -> UInt64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
        if (attrs[.type] as? FileAttributeType) == .typeDirectory {
            let e = FileManager.default.enumerator(atPath: path)
            var total: UInt64 = 0
            while let f = e?.nextObject() as? String {
                total += (try? FileManager.default.attributesOfItem(atPath: (path as NSString).appendingPathComponent(f))[.size] as? UInt64) ?? 0
            }
            return total
        }
        return attrs[.size] as? UInt64
    }
}

enum DriveAlive {
    static func ping(volumes: [String]) {
        DispatchQueue.global(qos: .utility).async {
            for v in volumes where FileManager.default.fileExists(atPath: v) {
                let url = URL(fileURLWithPath: v).appendingPathComponent(".xamphetamine-drivealive")
                try? Date().description.data(using: .utf8)?.write(to: url, options: .atomic)
            }
        }
    }
}
