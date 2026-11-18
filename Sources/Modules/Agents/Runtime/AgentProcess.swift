import Foundation
import XCastCore
import XCastKit

enum AgentProcessError: LocalizedError {
    case missingExecutable(String)

    var errorDescription: String? {
        switch self {
        case .missingExecutable(let path): "Claude Code isn't installed at \(path). Install it, then try again."
        }
    }
}

@MainActor
final class AgentProcess {
    let key: String
    private let client: AgentHostClient
    private(set) var isAlive = false
    var onLine: (String) -> Void = { _ in }
    var onExit: (Int32, String) -> Void = { _, _ in }

    init(key: String, client: AgentHostClient) {
        self.key = key
        self.client = client
    }

    func start(_ spec: HostedProcessSpec) {
        isAlive = true
        client.register(self)
        client.send(.spawn(key: key, spec: spec))
    }

    func attach() {
        isAlive = true
        client.register(self)
        client.send(.attach(key: key))
    }

    @discardableResult
    func send(_ message: JSONValue) -> Bool {
        guard isAlive else { return false }
        client.send(.write(key: key, line: message.jsonLine))
        return true
    }

    func terminate() {
        guard isAlive else { return }
        client.send(.terminate(key: key))
    }

    func release() {
        guard isAlive else { return }
        isAlive = false
        client.unregister(self)
        client.send(.release(key: key))
    }

    func detach() {
        guard isAlive else { return }
        isAlive = false
        client.unregister(self)
    }

    func deliver(_ line: String) {
        onLine(line)
    }

    func deliverExit(status: Int32, errors: String) {
        guard isAlive else { return }
        isAlive = false
        onExit(status, errors)
    }
}
