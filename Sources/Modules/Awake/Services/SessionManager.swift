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
    private var lastCursorMove = Date.distantPast, lastDriveAlive = Date.distantPast, downloadLastChange = Date.distantPast
    private var probingDownload = false, warnedBeforeEnd = false
    private var downloadSize: UInt64 = 0

    init(settings: SettingsStore<AwakePreferences>, host: XCastHosting, system: AwakeSystem, now: @escaping () -> Date = Date.init) {
        self.settings = settings; self.host = host; self.system = system; self.now = now
    }

    var isActive: Bool { session != nil }
    var isHoldingAwake: Bool { !assertions.isEmpty }
    var heldAssertionCount: Int { assertions.count }

    func startDefault() { start(settings.value.defaultSessionKind) }

    func start(_ kind: SessionKind, options: SessionOptions? = nil) {
        if let old = session { recordStats(for: old) }
        let started = now()
        session = Session(kind: kind, options: options ?? settings.value.defaultOptions, started: started)
        if case .whileDownloading(let path) = kind { downloadSize = system.fileSize(path) ?? 0; downloadLastChange = started }
        warnedBeforeEnd = false; lastCursorMove = started; lastDriveAlive = .distantPast
        applyAssertions(); reconcileClosedDisplay(); rescheduleTimer()
        settings.update { $0.stats.sessions += 1 }
        if settings.value.notifyOnStart { host.postNotification(title: "Session started", body: kind.title, identifier: nil) }
        onChange?()
    }

    func end(reason: String?, notify: Bool = true) {
        guard let ended = session else { return }
        recordStats(for: ended)
        session = nil
        timer?.invalidate(); timer = nil
        applyAssertions(); reconcileClosedDisplay()
        if notify && settings.value.notifyOnEnd { host.postNotification(title: "Session ended", body: reason ?? ended.kind.title, identifier: nil) }
        onChange?()
    }

    func updateOptions(_ options: SessionOptions) {
        guard session != nil else { return }
        session?.options = options
        applyAssertions(); reconcileClosedDisplay(); rescheduleTimer()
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

    private func recordStats(for ended: Session) { settings.update { $0.stats.record(elapsed: now().timeIntervalSince(ended.started)) } }

    private func applyAssertions() {
        assertions = session.map { system.holdAwake("XCast Keep Awake: \($0.kind.title)", !$0.options.allowDisplaySleep) } ?? []
    }

    private func reconcileClosedDisplay() {
        let wanted = session?.options.preventClosedDisplaySleep ?? false
        guard wanted != system.isClosedDisplaySleepDisabled() else { return }
        if !system.setClosedDisplaySleepDisabled(wanted), wanted { session?.options.preventClosedDisplaySleep = false }
    }

    func rescheduleTimer() {
        timer?.invalidate(); timer = nil; tickCount = 0
        guard let interval = desiredTimerInterval() else { return }
        let step = Int(interval)
        timer = MainThread.repeating(every: interval, tolerance: interval * 0.2) { [weak self] in self?.tick(step: step) }
    }

    private func desiredTimerInterval() -> TimeInterval? {
        guard let current = session else { return nil }
        let prefs = settings.value
        if current.endDate != nil && prefs.showRemainingTime { return 1 }
        if case .whileApp = current.kind { return 2 }
        let opts = current.options
        let downloading = if case .whileDownloading = current.kind { true } else { false }
        let needsPolling = current.endDate != nil || downloading || opts.endOnBatteryPower || opts.batteryThresholdEnabled || opts.moveCursor || prefs.keepsDrivesAlive
        return needsPolling ? 5 : nil
    }

    func tick() { tick(step: 1) }

    private func tick(step: Int) {
        guard let current = session else { return }
        tickCount += step
        let moment = now()
        if let reason = endReason(for: current, at: moment, step: step) { end(reason: reason); return }
        let warnMin = settings.value.notifyBeforeEndMinutes
        if !warnedBeforeEnd, current.shouldWarnBeforeEnd(minutes: warnMin, now: moment) {
            warnedBeforeEnd = true
            host.postNotification(title: "Session ending soon", body: "Your session ends in \(warnMin) minute\(warnMin == 1 ? "" : "s").", identifier: nil)
        }
        if case .whileDownloading(let path) = current.kind, step >= 5 || tickCount % 5 == 0 { probeDownload(path, sessionID: current.started) }
        if current.options.moveCursor, moment.timeIntervalSince(lastCursorMove) >= Double(current.options.moveCursorMinutes * 60) {
            lastCursorMove = moment
            if system.idleSeconds() >= 30 { system.nudgeCursor() }
        }
        let prefs = settings.value
        if prefs.keepsDrivesAlive, moment.timeIntervalSince(lastDriveAlive) >= prefs.driveAliveInterval {
            lastDriveAlive = moment; system.pingDrives(prefs.driveAliveVolumes)
        }
        onChange?()
    }

    private func endReason(for current: Session, at moment: Date, step: Int) -> String? {
        if let deadline = current.endDate, moment >= deadline { return "The session’s time is up." }
        if case .whileApp(let bundleID, let name) = current.kind, step >= 2 || tickCount % 2 == 0, !system.isAppRunning(bundleID) {
            return "\(name) is no longer running."
        }
        let options = current.options
        guard step >= 5 || tickCount % 5 == 0, options.endOnBatteryPower || options.batteryThresholdEnabled else { return nil }
        let power = system.power()
        guard !power.onAC else { return nil }
        if options.endOnBatteryPower { return "Your Mac switched to battery power." }
        if options.batteryThresholdEnabled, let percent = power.batteryPercent, percent <= options.batteryThreshold { return "Battery dropped to \(percent)%." }
        return nil
    }

    private func probeDownload(_ path: String, sessionID: Date) {
        guard !probingDownload else { return }
        probingDownload = true
        let measure = system.fileSize
        Task { @MainActor [weak self] in
            let size = await Task.detached(priority: .utility) { measure(path) }.value
            self?.applyDownloadProbe(size, path: path, sessionID: sessionID)
        }
    }

    func applyDownloadProbe(_ size: UInt64?, path: String, sessionID: Date) {
        probingDownload = false
        guard let current = session, current.started == sessionID else { return }
        guard let size else { end(reason: "Download finished: “\((path as NSString).lastPathComponent)”."); return }
        let moment = now()
        if size != downloadSize { downloadSize = size; downloadLastChange = moment }
        else if moment.timeIntervalSince(downloadLastChange) > 120 { end(reason: "Download appears to be finished (no progress for 2 minutes).") }
    }
}
