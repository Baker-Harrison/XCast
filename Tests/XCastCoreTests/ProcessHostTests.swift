import Foundation
import Testing
@testable import XCastCore

final class RunningHost: Sendable {
    let host: ProcessHost
    let path: String

    init(lifetime: ProcessHost.Lifetime = .standard) {
        path = "/tmp/xch-\(UUID().uuidString.prefix(8)).sock"
        host = ProcessHost(socketPath: path, lifetime: lifetime)
        let host = self.host
        Thread.detachNewThread { host.serve() }
    }

    deinit { host.stop() }

    func connect() throws -> HostClientProbe {
        for _ in 0..<100 {
            if let connection = UnixSocket.connect(to: path) { return HostClientProbe(connection) }
            Thread.sleep(forTimeInterval: 0.02)
        }
        throw ProbeError.hostNeverListened
    }
}

enum ProbeError: Error { case hostNeverListened, noGreeting }

struct HostClientProbe {
    let connection: SocketConnection

    init(_ connection: SocketConnection) { self.connection = connection }

    func send(_ request: ProcessHostRequest) { connection.send(request.wireLine) }

    func next(timeout: TimeInterval = 5) -> ProcessHostEvent? {
        guard case .line(let line) = connection.readLine(timeout: timeout) else { return nil }
        return ProcessHostEvent.decode(line)
    }

    func greet() throws -> [String] {
        send(.hello(version: ProcessHostProtocol.version))
        guard case .ready(_, let sessions)? = next() else { throw ProbeError.noGreeting }
        return sessions
    }

    func outputLines(for key: String, count: Int) -> [(sequence: Int, line: String)] {
        var found: [(Int, String)] = []
        while found.count < count, let event = next() {
            if case .output(key, let sequence, let line) = event { found.append((sequence, line)) }
        }
        return found
    }

    func exit(for key: String) -> (status: Int32, errors: String)? {
        while let event = next() {
            if case .exited(key, _, let status, let errors) = event { return (status, errors) }
        }
        return nil
    }
}

private func shell(_ script: String) -> HostedProcessSpec {
    HostedProcessSpec(executable: "/bin/sh", arguments: ["-c", script], folder: "/tmp", environment: ["PATH": "/usr/bin:/bin"])
}

struct ProcessHostTests {
    @Test func spawnedProcessEchoesWhatIsWrittenToIt() throws {
        let running = RunningHost()
        let client = try running.connect()
        _ = try client.greet()
        client.send(.spawn(key: "a", spec: HostedProcessSpec(executable: "/bin/cat", arguments: [], folder: "/tmp", environment: [:])))
        client.send(.write(key: "a", line: "hello"))
        client.send(.write(key: "a", line: "world"))
        let lines = client.outputLines(for: "a", count: 2)
        #expect(lines.map(\.line) == ["hello", "world"])
        #expect(lines.map(\.sequence) == [1, 2])
        client.send(.terminate(key: "a"))
        #expect(client.exit(for: "a") != nil)
    }

    @Test func aProcessKeepsRunningWhenItsClientDisconnectsAndReconnects() throws {
        let running = RunningHost()
        let first = try running.connect()
        _ = try first.greet()
        first.send(.spawn(key: "a", spec: HostedProcessSpec(executable: "/bin/cat", arguments: [], folder: "/tmp", environment: [:])))
        first.send(.write(key: "a", line: "before"))
        #expect(first.outputLines(for: "a", count: 1).map(\.line) == ["before"])
        first.send(.acknowledge(key: "a", upTo: 1))
        first.connection.close()

        let second = try running.connect()
        #expect(try second.greet() == ["a"])
        second.send(.attach(key: "a"))
        second.send(.write(key: "a", line: "after"))
        #expect(second.outputLines(for: "a", count: 1).map(\.line) == ["after"])
        second.send(.terminate(key: "a"))
    }

    @Test func outputProducedWhileAwayIsReplayedUntilAcknowledged() throws {
        let running = RunningHost()
        let first = try running.connect()
        _ = try first.greet()
        first.send(.spawn(key: "a", spec: shell("echo one; echo two; echo three; sleep 30")))
        #expect(first.outputLines(for: "a", count: 3).count == 3)
        first.send(.acknowledge(key: "a", upTo: 1))
        first.connection.close()

        let second = try running.connect()
        _ = try second.greet()
        second.send(.attach(key: "a"))
        #expect(second.outputLines(for: "a", count: 2).map(\.line) == ["two", "three"])
        second.send(.acknowledge(key: "a", upTo: 3))
        second.connection.close()

        let third = try running.connect()
        _ = try third.greet()
        third.send(.attach(key: "a"))
        third.send(.terminate(key: "a"))
        #expect(third.exit(for: "a") != nil)
    }

    @Test func anExitThatHappenedWhileAwayIsDeliveredOnceAndThenForgotten() throws {
        let running = RunningHost()
        let first = try running.connect()
        _ = try first.greet()
        first.send(.spawn(key: "a", spec: shell("echo bye >&2; echo out; exit 3")))
        first.connection.close()
        Thread.sleep(forTimeInterval: 0.6)

        let second = try running.connect()
        #expect(try second.greet() == ["a"])
        second.send(.attach(key: "a"))
        #expect(second.outputLines(for: "a", count: 1).map(\.line) == ["out"])
        let exit = try #require(second.exit(for: "a"))
        #expect(exit.status == 3)
        #expect(exit.errors == "bye")
        second.send(.acknowledge(key: "a", upTo: 2))
        second.connection.close()

        let third = try running.connect()
        #expect(try third.greet().isEmpty)
    }

    @Test func releasingAProcessStopsItAndLeavesNothingToReplay() throws {
        let running = RunningHost()
        let first = try running.connect()
        _ = try first.greet()
        first.send(.spawn(key: "a", spec: shell("sleep 30")))
        first.send(.release(key: "a"))
        first.connection.close()
        Thread.sleep(forTimeInterval: 0.8)

        let second = try running.connect()
        #expect(try second.greet().isEmpty)
    }

    @Test func spawningWithoutAFolderOrExecutableIsRejected() throws {
        let running = RunningHost()
        let client = try running.connect()
        _ = try client.greet()
        client.send(.spawn(key: "a", spec: HostedProcessSpec(executable: "/bin/cat", arguments: [], folder: "/no/such/folder", environment: [:])))
        guard case .rejected("a", let reason)? = client.next() else { Issue.record("expected a rejection"); return }
        #expect(reason.contains("/no/such/folder"))
        client.send(.spawn(key: "b", spec: HostedProcessSpec(executable: "/no/such/binary", arguments: [], folder: "/tmp", environment: [:])))
        guard case .rejected("b", _)? = client.next() else { Issue.record("expected a rejection"); return }
    }

    @Test func spawningARunningKeyAttachesInsteadOfStartingASecondProcess() throws {
        let running = RunningHost()
        let client = try running.connect()
        _ = try client.greet()
        let cat = HostedProcessSpec(executable: "/bin/cat", arguments: [], folder: "/tmp", environment: [:])
        client.send(.spawn(key: "a", spec: cat))
        client.send(.spawn(key: "a", spec: cat))
        client.send(.write(key: "a", line: "once"))
        #expect(client.outputLines(for: "a", count: 1).map(\.line) == ["once"])
        client.send(.terminate(key: "a"))
        #expect(client.exit(for: "a") != nil)
    }

    @Test func aNewClientTakesOverFromTheOldOne() throws {
        let running = RunningHost()
        let old = try running.connect()
        _ = try old.greet()
        let new = try running.connect()
        _ = try new.greet()
        #expect(old.next(timeout: 2) == nil)
        #expect(!old.connection.isConnected)
    }

    @Test func theHostStopsOnceIdleWithNothingToKeep() throws {
        let running = RunningHost(lifetime: .init(idleGrace: 0.3, orphanLimit: 3600, pollInterval: 0.1))
        let client = try running.connect()
        _ = try client.greet()
        client.connection.close()
        for _ in 0..<100 where FileManager.default.fileExists(atPath: running.path) { Thread.sleep(forTimeInterval: 0.05) }
        #expect(!FileManager.default.fileExists(atPath: running.path))
    }

    @Test func aSecondHostRefusesToServeTheSameSocket() throws {
        let running = RunningHost()
        _ = try running.connect()
        #expect(throws: UnixSocketError.alreadyServed(running.path)) { try UnixSocket.listen(at: running.path) }
    }

    @Test func blockingReadWakesImmediatelyWhenClosed() throws {
        let running = RunningHost()
        let client = try running.connect()
        _ = try client.greet()
        let connection = client.connection
        let start = Date()
        Thread.detachNewThread {
            Thread.sleep(forTimeInterval: 0.05)
            connection.close()
        }
        let result = connection.readLine()
        #expect(result == .closed)
        #expect(Date().timeIntervalSince(start) < 1.0)
    }
}
