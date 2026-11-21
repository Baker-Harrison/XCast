import AppKit
import XCastKit

@MainActor
final class SessionManager: ObservableObject {
    @Published private(set) var session: Session?
    var onChange: (() -> Void)?

    private let settings: SettingsStore<AwakePreferences>
    private let host: XCastHosting
    private let system: AwakeSystem
    private let now: () -> Date
    private var assertions: [AnyObject] = []
    private var timer: Timer?
    private var tickCount = 0
    private var lastCursorMove = Date.distantPast
    private var lastDriveAlive = Date.distantPast
    private var probingDownload = false
    private var downloadSize: UInt64 = 0
    private var downloadLastChange = Date.distantPast
    private var warnedBeforeEnd = false

    init(settings: SettingsStore<AwakePreferences>, host: XCastHosting, system: AwakeSystem, now: @escaping () -> Date = Date.init) {
        self.settings = settings
        self.host = host
        self.system = system
        self.now = now
    }

    var isActive: Bool { session != nil }
    var isHoldingAwake: Bool { !assertions.isEmpty }
    var heldAssertionCount: Int { assertions.count }

    func startDefault() { start(settings.value.defaultSessionKind) }

    func start(_ kind: SessionKind, options: SessionOptions? = nil) {
        if let old = session { recordStats(for: old) }
        let started = now()
        session = Session(kind: kind, options: options ?? settings.value.defaultOptions, started: started)
        if case .whileDownloading(let path) = kind {
            downloadSize = system.fileSize(path) ?? 0
            downloadLastChange = started
        }
        warnedBeforeEnd = false
        lastCursorMove = started
        lastDriveAlive = .distantPast

        applyAssertions()
        reconcileClosedDisplay()
        startTimer()
        settings.update { $0.stats.sessions += 1 }

        if settings.value.notifyOnStart {
            host.postNotification(title: "Session started", body: kind.title, identifier: nil)
        }
        onChange?()
    }

    func end(reason: String?, notify: Bool = true) {
        guard let ended = session else { return }
        recordStats(for: ended)
        session = nil
        timer?.invalidate()
        timer = nil
        applyAssertions()
        reconcileClosedDisplay()
        if notify && settings.value.notifyOnEnd {
            host.postNotification(title: "Session ended", body: reason ?? ended.kind.title, identifier: nil)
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
        guard session?.endDate != nil else { return }
        session?.extend(by: seconds, now: now())
        warnedBeforeEnd = false
        onChange?()
    }

    func recoverClosedDisplayIfNeeded() {
        if system.isClosedDisplaySleepDisabled() { _ = system.setClosedDisplaySleepDisabled(false) }
    }

    private func recordStats(for ended: Session) {
        let elapsed = now().timeIntervalSince(ended.started)
        settings.update { $0.stats.record(elapsed: elapsed) }
    }

    private func applyAssertions() {
        assertions = []
        guard let current = session else { return }
        assertions = system.holdAwake("XCast Keep Awake: \(current.kind.title)", !current.options.allowDisplaySleep)
    }

    private func reconcileClosedDisplay() {
        let wanted = session?.options.preventClosedDisplaySleep ?? false
        guard wanted != system.isClosedDisplaySleepDisabled() else { return }
        if !system.setClosedDisplaySleepDisabled(wanted), wanted {
            session?.options.preventClosedDisplaySleep = false
        }
    }

    private func startTimer() {
        timer?.invalidate()
        tickCount = 0
        timer = MainThread.repeating(every: 1, tolerance: 0.2) { [weak self] in self?.tick() }
    }

    func tick() {
        guard let current = session else { return }
        tickCount += 1
        let moment = now()
        if let reason = endReason(for: current, at: moment) {
            end(reason: reason)
            return
        }
        warnIfEndingSoon(current, at: moment)
        if case .whileDownloading(let path) = current.kind, tickCount % 5 == 0 { probeDownload(path, sessionID: current.started) }
        keepUserActive(current, at: moment)
        keepDrivesAlive(at: moment)
        onChange?()
    }

    private func endReason(for current: Session, at moment: Date) -> String? {
        if let deadline = current.endDate, moment >= deadline { return "The session’s time is up." }
        if case .whileApp(let bundleID, let name) = current.kind, tickCount % 2 == 0, !system.isAppRunning(bundleID) {
            return "\(name) is no longer running."
        }
        let options = current.options
        guard tickCount % 5 == 0, options.endOnBatteryPower || options.batteryThresholdEnabled else { return nil }
        let power = system.power()
        guard !power.onAC else { return nil }
        if options.endOnBatteryPower { return "Your Mac switched to battery power." }
        if options.batteryThresholdEnabled, let percent = power.batteryPercent, percent <= options.batteryThreshold {
            return "Battery dropped to \(percent)%."
        }
        return nil
    }

    private func warnIfEndingSoon(_ current: Session, at moment: Date) {
        let minutes = settings.value.notifyBeforeEndMinutes
        guard !warnedBeforeEnd, current.shouldWarnBeforeEnd(minutes: minutes, now: moment) else { return }
        warnedBeforeEnd = true
        host.postNotification(title: "Session ending soon",
                              body: "Your session ends in \(minutes) minute\(minutes == 1 ? "" : "s").", identifier: nil)
    }

    private func keepUserActive(_ current: Session, at moment: Date) {
        guard current.options.moveCursor,
              moment.timeIntervalSince(lastCursorMove) >= Double(current.options.moveCursorMinutes * 60) else { return }
        lastCursorMove = moment
        if system.idleSeconds() >= 30 { system.nudgeCursor() }
    }

    private func keepDrivesAlive(at moment: Date) {
        let prefs = settings.value
        guard prefs.keepsDrivesAlive, moment.timeIntervalSince(lastDriveAlive) >= prefs.driveAliveInterval else { return }
        lastDriveAlive = moment
        system.pingDrives(prefs.driveAliveVolumes)
    }

    private func probeDownload(_ path: String, sessionID: Date) {
        guard !probingDownload else { return }
        probingDownload = true
        let measure = system.fileSize
        Task.detached(priority: .utility) {
            let size = measure(path)
            await MainActor.run { self.applyDownloadProbe(size, path: path, sessionID: sessionID) }
        }
    }

    func applyDownloadProbe(_ size: UInt64?, path: String, sessionID: Date) {
        probingDownload = false
        guard let current = session, current.started == sessionID else { return }
        guard let size else {
            end(reason: "Download finished: “\((path as NSString).lastPathComponent)”.")
            return
        }
        let moment = now()
        if size != downloadSize {
            downloadSize = size
            downloadLastChange = moment
        } else if moment.timeIntervalSince(downloadLastChange) > 120 {
            end(reason: "Download appears to be finished (no progress for 2 minutes).")
        }
    }
}
