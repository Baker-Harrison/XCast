import Combine
import Foundation
import XCastCore
import XCastKit

public enum PermissionAnswer: Sendable, Equatable {
    case allow
    case allowAlways
    case deny(String)
    case answers([String: String])
}

@MainActor
public final class AgentSession: ObservableObject {
    public let threadID: String
    @Published public private(set) var transcript: Transcript
    @Published public private(set) var isTurnActive = false
    @Published public private(set) var ultracodeUnavailable = false
    @Published public private(set) var fastModeUnavailableReason: String?
    private var process: AgentProcess?
    private var runningOptions: LaunchOptions?
    private var stopRequested = false
    private var restartAfterTurn = false
    private var idleTimer: Timer?
    private var requestCounter = 0
    private var controlHandlers: [String: (Bool, JSONValue) -> Void] = [:]
    private let log: AgentThreadLog
    private weak var store: AgentStore?

    private let hostClient: AgentHostClient

    init(threadID: String, log: AgentThreadLog, store: AgentStore) {
        self.threadID = threadID
        self.log = log
        self.store = store
        hostClient = store.host
        transcript = AgentThreadLog.replay(log.load())
    }

    public var isProcessAlive: Bool { process?.isAlive == true }

    public func send(_ raw: String, attachments: [AgentAttachment] = []) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !attachments.isEmpty, let store else { return }
        if !isProcessAlive, let refusal = store.concurrencyRefusal() {
            addNotice(refusal, isError: true)
            return
        }
        let now = Date()
        log.append(.message(text, attachments: attachments, now))
        transcript.appendUser(text, attachments: attachments, at: now)
        idleTimer?.invalidate()
        do {
            try ensureProcess()
        } catch {
            addNotice(error.localizedDescription, isError: true)
            store.updateThread(threadID) { $0.state = .failed }
            return
        }
        let images = attachments.compactMap(AttachmentIO.encode)
        process?.send(AgentMessage.user(AgentAttachment.prompt(text, attaching: attachments), images: images))
        isTurnActive = true
        store.updateThread(threadID) { thread in
            thread.state = .running
            thread.updatedAt = now
            thread.doneAt = nil
            thread.archivedAt = nil
        }
        store.transcriptChanged(threadID)
    }

    public func answer(_ request: PermissionRequest, with answer: PermissionAnswer) {
        guard isProcessAlive else {
            transcript.resolve(request.requestID, as: .expired)
            return
        }
        let message: JSONValue
        let resolution: PermissionResolution
        switch answer {
        case .allow:
            (message, resolution) = (AgentMessage.allow(request.requestID, input: request.input), .allowed)
        case .allowAlways:
            (message, resolution) = (AgentMessage.allow(request.requestID, input: request.input, rememberedRules: request.suggestions), .allowedAlways)
        case .deny(let reason):
            (message, resolution) = (AgentMessage.deny(request.requestID, message: reason), .denied)
        case .answers(let answers):
            (message, resolution) = (AgentMessage.allow(request.requestID, input: AgentQuestion.answering(request.input, with: answers)), .answered)
        }
        process?.send(message)
        log.append(.resolution(requestID: request.requestID, resolution))
        transcript.resolve(request.requestID, as: resolution)
        if transcript.pendingPermissions.isEmpty {
            store?.updateThread(threadID) { $0.state = .running }
        }
    }

    public func interrupt() {
        guard isTurnActive else { return }
        sendControl(AgentMessage.interrupt(nextRequestID()))
        let watchdog = MainThread.after(5) { [weak self] in
            guard let self, self.isTurnActive else { return }
            self.stop()
        }
        _ = watchdog
    }

    public func stop() {
        guard let process, process.isAlive else { return }
        stopRequested = true
        process.terminate()
    }

    func apply(_ options: LaunchOptions) {
        guard isProcessAlive, let running = runningOptions else { return }
        if options.model != running.model {
            sendControl(AgentMessage.setModel(nextRequestID(), options.model))
        }
        if options.permissionMode != running.permissionMode {
            sendControl(AgentMessage.setPermissionMode(nextRequestID(), options.permissionMode))
        }
        if options.needsRestart(comparedTo: running) {
            if isTurnActive { restartAfterTurn = true } else { stopQuietly() }
        } else {
            runningOptions = options
        }
    }

    private func stopQuietly() {
        stopRequested = true
        process?.terminate()
    }

    private func ensureProcess() throws {
        if isProcessAlive { return }
        guard let store, let thread = store.thread(threadID) else { return }
        guard let executable = store.claudeExecutable else {
            throw AgentProcessError.missingExecutable("~/.local/bin/claude")
        }
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            throw AgentProcessError.missingExecutable(executable)
        }
        let commandLine = AgentCommandLine(executable: executable,
                                           session: thread.hasLaunched ? .resume(thread.sessionID) : .start(thread.sessionID),
                                           options: thread.options)
        let process = makeProcess()
        process.start(HostedProcessSpec(executable: commandLine.executable, arguments: commandLine.arguments,
                                        folder: thread.folder, environment: AgentProcessEnvironment.current))
        self.process = process
        runningOptions = thread.options
        stopRequested = false
        ultracodeUnavailable = false
        fastModeUnavailableReason = nil
        sendControl(AgentMessage.initialize(nextRequestID())) { [weak self] ok, payload in
            let commands = SlashCommand.decode(initializeResponse: payload)
            if ok, !commands.isEmpty { self?.store?.updateCommands(commands, for: thread.folder) }
            guard ok, thread.options.speed == .fast, let reason = payload["fast_mode_disabled_reason"]?.string else { return }
            self?.fastModeUnavailableReason = reason
        }
        sendControl(AgentMessage.listModels(nextRequestID())) { [weak self] ok, payload in
            guard ok, let catalog = AgentModelCatalog.decode(listModelsResponse: payload) else { return }
            self?.store?.updateCatalog(catalog)
        }
        if thread.options.ultracode {
            sendControl(AgentMessage.getSettings(nextRequestID())) { [weak self] ok, payload in
                guard ok else { return }
                self?.ultracodeUnavailable = payload["applied"]?["ultracode"]?.bool != true
            }
        }
    }

    private func makeProcess() -> AgentProcess {
        let process = AgentProcess(key: threadID, client: hostClient)
        process.onLine = { [weak self] line in self?.receive(line) }
        process.onExit = { [weak self] status, errors in self?.processExited(status: status, errors: errors) }
        return process
    }

    func reattach() {
        guard process == nil, let thread = store?.thread(threadID) else { return }
        transcript = AgentThreadLog.replay(log.load(), expiringPermissions: false)
        let process = makeProcess()
        process.attach()
        self.process = process
        runningOptions = thread.options
        stopRequested = false
        isTurnActive = thread.state == .running || thread.state == .waitingForYou
        if !isTurnActive { scheduleIdleShutdown() }
    }

    private func nextRequestID() -> String {
        requestCounter += 1
        return "xcast-\(requestCounter)"
    }

    private func sendControl(_ message: JSONValue, then handler: ((Bool, JSONValue) -> Void)? = nil) {
        if let handler, let id = message["request_id"]?.string { controlHandlers[id] = handler }
        process?.send(message)
    }

    private func receive(_ line: String) {
        if AgentLogRecord.persistable(line), line.hasPrefix("{"), !line.contains("\"type\":\"control_response\"") {
            log.append(.cli(line))
        }
        let now = Date()
        for event in AgentEvent.decode(line) {
            transcript.apply(event, at: now)
            handle(event, at: now)
        }
    }

    private func handle(_ event: AgentEvent, at now: Date) {
        guard let store else { return }
        switch event {
        case .started(let sessionID, _):
            store.updateThread(threadID) { thread in
                thread.hasLaunched = true
                if !sessionID.isEmpty { thread.sessionID = sessionID }
            }
        case .permission(let request):
            store.updateThread(threadID) { $0.state = .waitingForYou; $0.updatedAt = now }
            store.notify(threadID, request.isQuestion ? "Has a question for you" : "Wants to use \(request.displayName)")
        case .turnFinished(let outcome):
            isTurnActive = false
            store.finishTurn(threadID, outcome: outcome, transcript: transcript, at: now)
            if restartAfterTurn {
                restartAfterTurn = false
                stopQuietly()
            } else {
                scheduleIdleShutdown()
            }
        case .controlResponse(let requestID, let succeeded, let payload):
            controlHandlers.removeValue(forKey: requestID)?(succeeded, payload)
        case .rateLimit(let snapshot):
            store.rateLimit = snapshot
        default:
            break
        }
        if case .controlResponse = event { return }
        store.transcriptChanged(threadID)
    }

    private func scheduleIdleShutdown() {
        idleTimer?.invalidate()
        guard let minutes = store?.preferences.idleShutdownMinutes, minutes > 0 else { return }
        idleTimer = MainThread.once(after: TimeInterval(minutes * 60)) { [weak self] in
            guard let self, !self.isTurnActive, self.transcript.pendingPermissions.isEmpty else { return }
            self.stopQuietly()
        }
    }

    private func processExited(status: Int32, errors: String) {
        process = nil
        runningOptions = nil
        controlHandlers.removeAll()
        let wasActive = isTurnActive
        isTurnActive = false
        transcript.expirePendingPermissions()
        let quiet = stopRequested
        stopRequested = false
        if wasActive {
            let reason = errors.split(separator: "\n").suffix(3).joined(separator: "\n")
            if quiet {
                addNotice("Stopped", isError: false)
            } else {
                addNotice(reason.isEmpty ? "Claude Code exited unexpectedly (status \(status))" : reason, isError: true)
            }
            store?.updateThread(threadID) { $0.state = quiet ? .idle : .interrupted; $0.updatedAt = Date() }
        } else if store?.thread(threadID)?.state == .waitingForYou {
            store?.updateThread(threadID) { $0.state = .idle }
        }
        store?.transcriptChanged(threadID)
    }

    private func addNotice(_ text: String, isError: Bool) {
        let now = Date()
        log.append(.notice(text, isError: isError, now))
        transcript.appendNotice(text, isError: isError, at: now)
    }

    func replay(_ event: AgentEvent, at date: Date) {
        transcript.apply(event, at: date)
    }

    func shutdown() {
        idleTimer?.invalidate()
        stopQuietly()
    }

    func releaseForQuit() {
        idleTimer?.invalidate()
        if isTurnActive || !transcript.pendingPermissions.isEmpty {
            process?.detach()
        } else {
            process?.release()
        }
        process = nil
    }

    func deleteLog() {
        log.delete()
    }
}
