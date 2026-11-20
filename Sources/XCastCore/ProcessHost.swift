import Darwin
import Foundation
import Synchronization

public final class ProcessHost: Sendable {
    public struct Lifetime: Sendable {
        public var idleGrace: TimeInterval
        public var orphanLimit: TimeInterval
        public var pollInterval: TimeInterval

        public init(idleGrace: TimeInterval, orphanLimit: TimeInterval, pollInterval: TimeInterval) {
            self.idleGrace = idleGrace
            self.orphanLimit = orphanLimit
            self.pollInterval = pollInterval
        }

        public static let standard = Lifetime(idleGrace: 30, orphanLimit: 12 * 3600, pollInterval: 1)
    }

    private static let bufferedByteLimit = 64 * 1024 * 1024

    private struct Buffered {
        let sequence: Int
        let event: ProcessHostEvent
        let size: Int
        let isExit: Bool
    }

    private struct Entry {
        let generation: UUID
        let process: HostedProcess
        var events: [Buffered] = []
        var nextSequence = 1
        var bufferedBytes = 0
        var exited = false
        var discardsOnExit = false

        mutating func record(isExit: Bool, size: Int, _ make: (Int) -> ProcessHostEvent) -> ProcessHostEvent {
            let event = make(nextSequence)
            events.append(Buffered(sequence: nextSequence, event: event, size: size, isExit: isExit))
            nextSequence += 1
            bufferedBytes += size
            exited = exited || isExit
            while bufferedBytes > ProcessHost.bufferedByteLimit, let index = events.firstIndex(where: { !$0.isExit }) {
                bufferedBytes -= events[index].size
                events.remove(at: index)
            }
            return event
        }

        mutating func drop(through sequence: Int) {
            events.removeAll { $0.sequence <= sequence }
            bufferedBytes = events.reduce(0) { $0 + $1.size }
        }
    }

    private struct State {
        var entries: [String: Entry] = [:]
        var client: SocketConnection?
        var subscribed: Set<String> = []
        var clientGoneAt = Date()
        var stopping = false

        mutating func subscribe(_ key: String) {
            subscribed.insert(key)
            guard let entry = entries[key], let client else { return }
            for buffered in entry.events { client.send(buffered.event.wireLine) }
        }
    }

    private let socketPath: String
    private let lifetime: Lifetime
    private let state = Mutex(State())

    public init(socketPath: String, lifetime: Lifetime = .standard) {
        self.socketPath = socketPath
        self.lifetime = lifetime
        state.withLock { $0.clientGoneAt = Date() }
    }

    public func serve() {
        signal(SIGPIPE, SIG_IGN)
        guard let listener = try? UnixSocket.listen(at: socketPath) else { return }
        Thread.detachNewThread { [self] in watchLifetime() }
        while !isStopping {
            guard let connection = UnixSocket.accept(listener, timeout: 0.25) else { continue }
            Thread.detachNewThread { [self] in converse(with: connection) }
        }
        Darwin.close(listener)
        unlink(socketPath)
        state.withLock { $0.client?.close() }
    }

    public func stop() {
        let (processes, client) = state.withLock { state in
            state.stopping = true
            let active = state.entries.values.filter { !$0.exited }.map(\.process)
            return (active, state.client)
        }
        client?.close()
        processes.forEach { $0.terminate() }
    }

    private var isStopping: Bool { state.withLock { $0.stopping } }

    private func watchLifetime() {
        while !isStopping {
            Thread.sleep(forTimeInterval: lifetime.pollInterval)
            let (idle, orphaned) = state.withLock { state -> (Bool, Bool) in
                let away = Date().timeIntervalSince(state.clientGoneAt)
                let noClient = state.client == nil
                return (noClient && state.entries.isEmpty && away > lifetime.idleGrace,
                        noClient && away > lifetime.orphanLimit)
            }
            if idle || orphaned { stop() }
        }
    }

    private func converse(with connection: SocketConnection) {
        while true {
            switch connection.readLine() {
            case .line(let line):
                if let request = ProcessHostRequest.decode(line) { handle(request, from: connection) }
            case .timedOut:
                if isStopping { return }
            case .closed:
                disconnect(connection)
                return
            }
        }
    }

    private func disconnect(_ connection: SocketConnection) {
        state.withLock { state in
            guard state.client === connection else { return }
            state.client = nil
            state.subscribed = []
            state.clientGoneAt = Date()
        }
        connection.close()
    }

    private func handle(_ request: ProcessHostRequest, from connection: SocketConnection) {
        if case .hello = request {
            greet(connection)
            return
        }
        guard state.withLock({ $0.client === connection }) else { return }
        switch request {
        case .hello:
            break
        case .spawn(let key, let spec):
            spawn(key, spec, for: connection)
        case .attach(let key):
            attach(key, for: connection)
        case .write(let key, let line):
            let process = state.withLock { $0.entries[key].flatMap { $0.exited ? nil : $0.process } }
            _ = process?.write(Data((line + "\n").utf8))
        case .terminate(let key):
            let process = state.withLock { $0.entries[key].flatMap { $0.exited ? nil : $0.process } }
            process?.terminate()
        case .release(let key):
            release(key)
        case .acknowledge(let key, let sequence):
            acknowledge(key, through: sequence)
        case .shutdown:
            stop()
        }
    }

    private func greet(_ connection: SocketConnection) {
        let previous = state.withLock { state -> SocketConnection? in
            let previous = state.client
            state.client = connection
            state.subscribed = []
            connection.send(ProcessHostEvent.ready(version: ProcessHostProtocol.version,
                                                   sessions: state.entries.keys.sorted()).wireLine)
            return previous
        }
        if previous !== connection { previous?.close() }
    }

    private func attach(_ key: String, for connection: SocketConnection) {
        state.withLock { state in
            guard state.entries[key] != nil else {
                connection.send(ProcessHostEvent.rejected(key: key, reason: "No such process").wireLine)
                return
            }
            state.subscribe(key)
        }
    }

    private func spawn(_ key: String, _ spec: HostedProcessSpec, for connection: SocketConnection) {
        state.withLock { state in
            if let entry = state.entries[key], !entry.exited, !entry.discardsOnExit {
                state.subscribe(key)
                return
            }
            let generation = UUID()
            do {
                let process = try HostedProcess.start(
                    spec,
                    onOutput: { [self] line in
                        record(key, generation, size: line.utf8.count + 64, isExit: false) {
                            .output(key: key, sequence: $0, line: line)
                        }
                    },
                    onExit: { [self] status, errors in
                        record(key, generation, size: errors.utf8.count + 64, isExit: true) {
                            .exited(key: key, sequence: $0, status: status, errors: errors)
                        }
                    })
                state.entries[key] = Entry(generation: generation, process: process)
                state.subscribed.insert(key)
            } catch {
                connection.send(ProcessHostEvent.rejected(key: key, reason: error.localizedDescription).wireLine)
            }
        }
    }

    private func record(_ key: String, _ generation: UUID, size: Int, isExit: Bool, _ make: (Int) -> ProcessHostEvent) {
        state.withLock { state in
            guard let index = state.entries.index(forKey: key), state.entries.values[index].generation == generation else { return }
            let event = state.entries.values[index].record(isExit: isExit, size: size, make)
            if state.subscribed.contains(key) { state.client?.send(event.wireLine) }
            if isExit && state.entries.values[index].discardsOnExit { state.entries[key] = nil }
        }
    }

    private func release(_ key: String) {
        let process = state.withLock { state -> HostedProcess? in
            guard let index = state.entries.index(forKey: key) else { return nil }
            if state.entries.values[index].exited {
                state.entries[key] = nil
                return nil
            }
            state.entries.values[index].discardsOnExit = true
            return state.entries.values[index].process
        }
        process?.terminate()
    }

    private func acknowledge(_ key: String, through sequence: Int) {
        state.withLock { state in
            guard let index = state.entries.index(forKey: key) else { return }
            state.entries.values[index].drop(through: sequence)
            if state.entries.values[index].exited && state.entries.values[index].events.isEmpty { state.entries[key] = nil }
        }
    }
}
