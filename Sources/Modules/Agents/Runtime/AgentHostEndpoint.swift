import Foundation
import XCastCore

public struct AgentHostEndpoint: Sendable {
    public let socketPath: String
    public let launch: @Sendable () -> Void

    public init(socketPath: String, launch: @escaping @Sendable () -> Void) {
        self.socketPath = socketPath
        self.launch = launch
    }

    public static var standard: AgentHostEndpoint {
        let directory = JSONFileStore.applicationSupport.directory
        let socketPath = directory.appendingPathComponent("agent-host.sock").path
        return AgentHostEndpoint(socketPath: socketPath) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            BundledProcessHost.launch(socketPath: socketPath)
        }
    }
}

enum BundledProcessHost {
    static let executableName = "XCastProcessHost"

    static func launch(socketPath: String) {
        guard let executable = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent(executableName).path,
              FileManager.default.isExecutableFile(atPath: executable) else { return }
        let request = PosixSpawn.Request(executable: executable, arguments: [socketPath],
                                         environment: ProcessInfo.processInfo.environment, detached: true, capturesStreams: false)
        guard let spawned = try? PosixSpawn.launch(request) else { return }
        Thread.detachNewThread {
            var status: Int32 = 0
            while waitpid(spawned.pid, &status, 0) < 0 && errno == EINTR {}
        }
    }
}

enum AgentHostConnector {
    struct Opened: Sendable {
        let connection: SocketConnection
        let sessions: [String]
    }

    private static let connectSeconds: TimeInterval = 5
    private static let handshakeSeconds: TimeInterval = 5

    static func open(_ endpoint: AgentHostEndpoint) -> Opened? {
        var restarted = false
        while true {
            guard let connection = connectLaunchingIfNeeded(endpoint),
                  let hello = handshake(connection) else { return nil }
            if hello.version == ProcessHostProtocol.version || !hello.sessions.isEmpty || restarted {
                return Opened(connection: connection, sessions: hello.sessions)
            }
            restarted = true
            connection.send(ProcessHostRequest.shutdown.wireLine)
            connection.close()
            waitUntilGone(endpoint.socketPath)
        }
    }

    private static func connectLaunchingIfNeeded(_ endpoint: AgentHostEndpoint) -> SocketConnection? {
        if let connection = UnixSocket.connect(to: endpoint.socketPath) { return connection }
        endpoint.launch()
        let deadline = Date().addingTimeInterval(connectSeconds)
        while Date() < deadline {
            if let connection = UnixSocket.connect(to: endpoint.socketPath) { return connection }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return nil
    }

    private static func handshake(_ connection: SocketConnection) -> (version: Int, sessions: [String])? {
        connection.send(ProcessHostRequest.hello(version: ProcessHostProtocol.version).wireLine)
        let deadline = Date().addingTimeInterval(handshakeSeconds)
        while Date() < deadline {
            switch connection.readLine(timeout: handshakeSeconds) {
            case .line(let line):
                if case .ready(let version, let sessions)? = ProcessHostEvent.decode(line) { return (version, sessions) }
            case .timedOut, .closed:
                connection.close()
                return nil
            }
        }
        connection.close()
        return nil
    }

    private static func waitUntilGone(_ path: String) {
        let deadline = Date().addingTimeInterval(connectSeconds)
        while Date() < deadline, let probe = UnixSocket.connect(to: path) {
            probe.close()
            Thread.sleep(forTimeInterval: 0.05)
        }
    }
}
