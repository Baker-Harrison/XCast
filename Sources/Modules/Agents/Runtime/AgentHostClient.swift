import Foundation
import XCastCore
import XCastKit

@MainActor
public final class AgentHostClient {
    private let endpoint: AgentHostEndpoint
    private var connection: SocketConnection?
    private var connecting: Task<[String]?, Never>?
    private var sessionsAtHello: [String] = []
    private var outbox: [ProcessHostRequest] = []
    private var processes: [String: AgentProcess] = [:]
    private var pendingAcknowledgements: [String: Int] = [:]
    private var acknowledgementScheduled = false

    public init(endpoint: AgentHostEndpoint) {
        self.endpoint = endpoint
    }

    public func connect() async -> [String]? {
        if connection != nil { return sessionsAtHello }
        return await startConnecting().value
    }

    public func disconnect() {
        flushAcknowledgements()
        let closing = connection
        connection = nil
        sessionsAtHello = []
        outbox = []
        processes = [:]
        closing?.close()
    }

    func register(_ process: AgentProcess) {
        processes[process.key] = process
    }

    func unregister(_ process: AgentProcess) {
        if processes[process.key] === process { processes[process.key] = nil }
    }

    func send(_ request: ProcessHostRequest) {
        flushAcknowledgements()
        transmit(request)
    }

    private func transmit(_ request: ProcessHostRequest) {
        if let connection {
            connection.send(request.wireLine)
        } else {
            outbox.append(request)
            _ = startConnecting()
        }
    }

    private func startConnecting() -> Task<[String]?, Never> {
        if let connecting { return connecting }
        let endpoint = self.endpoint
        let task = Task { [weak self] in
            let opened = await Task.detached { AgentHostConnector.open(endpoint) }.value
            return self?.adopt(opened)
        }
        connecting = task
        return task
    }

    private func adopt(_ opened: AgentHostConnector.Opened?) -> [String]? {
        connecting = nil
        guard let opened else {
            outbox = []
            finishAll(status: -1, errors: "Couldn't reach the XCast agent host. Reinstall XCast, then try again.")
            return nil
        }
        connection = opened.connection
        sessionsAtHello = opened.sessions
        read(from: opened.connection)
        let waiting = outbox
        outbox = []
        waiting.forEach { opened.connection.send($0.wireLine) }
        return opened.sessions
    }

    private func read(from connection: SocketConnection) {
        Thread.detachNewThread { [weak self] in
            while true {
                switch connection.readLine(timeout: 1) {
                case .line(let line):
                    guard let event = ProcessHostEvent.decode(line) else { continue }
                    MainThread.fromAnyThread { self?.receive(event) }
                case .timedOut:
                    continue
                case .closed:
                    MainThread.fromAnyThread { self?.lost(connection) }
                    return
                }
            }
        }
    }

    private func receive(_ event: ProcessHostEvent) {
        switch event {
        case .ready:
            break
        case .output(let key, let sequence, let line):
            guard let process = processes[key] else { return }
            process.deliver(line)
            acknowledge(key, through: sequence)
        case .exited(let key, let sequence, let status, let errors):
            guard let process = processes.removeValue(forKey: key) else { return }
            process.deliverExit(status: status, errors: errors)
            acknowledge(key, through: sequence)
        case .rejected(let key, let reason):
            processes.removeValue(forKey: key)?.deliverExit(status: -1, errors: reason)
        }
    }

    private func acknowledge(_ key: String, through sequence: Int) {
        pendingAcknowledgements[key] = max(pendingAcknowledgements[key] ?? 0, sequence)
        guard !acknowledgementScheduled else { return }
        acknowledgementScheduled = true
        MainThread.next { [weak self] in self?.flushAcknowledgements() }
    }

    private func flushAcknowledgements() {
        acknowledgementScheduled = false
        let pending = pendingAcknowledgements
        pendingAcknowledgements = [:]
        for (key, sequence) in pending { transmit(.acknowledge(key: key, upTo: sequence)) }
    }

    private func lost(_ closed: SocketConnection) {
        guard connection === closed else { return }
        connection = nil
        sessionsAtHello = []
        finishAll(status: -1, errors: "The XCast agent host stopped.")
    }

    private func finishAll(status: Int32, errors: String) {
        let finishing = processes
        processes = [:]
        finishing.values.forEach { $0.deliverExit(status: status, errors: errors) }
    }
}
