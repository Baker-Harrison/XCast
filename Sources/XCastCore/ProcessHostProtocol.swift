import Foundation

public enum ProcessHostProtocol {
    public static let version = 1
}

public struct HostedProcessSpec: Codable, Sendable, Equatable {
    public var executable: String
    public var arguments: [String]
    public var folder: String
    public var environment: [String: String]

    public init(executable: String, arguments: [String], folder: String, environment: [String: String]) {
        self.executable = executable
        self.arguments = arguments
        self.folder = folder
        self.environment = environment
    }
}

public enum ProcessHostRequest: Codable, Sendable, Equatable {
    case hello(version: Int)
    case spawn(key: String, spec: HostedProcessSpec)
    case attach(key: String)
    case write(key: String, line: String)
    case terminate(key: String)
    case release(key: String)
    case acknowledge(key: String, upTo: Int)
    case shutdown

    public var wireLine: Data { ProcessHostWire.encode(self) }

    public static func decode(_ line: String) -> ProcessHostRequest? { ProcessHostWire.decode(line) }
}

public enum ProcessHostEvent: Codable, Sendable, Equatable {
    case ready(version: Int, sessions: [String])
    case output(key: String, sequence: Int, line: String)
    case exited(key: String, sequence: Int, status: Int32, errors: String)
    case rejected(key: String, reason: String)

    public var wireLine: Data { ProcessHostWire.encode(self) }

    public static func decode(_ line: String) -> ProcessHostEvent? { ProcessHostWire.decode(line) }
}

enum ProcessHostWire {
    static func encode<Message: Encodable>(_ message: Message) -> Data {
        guard let data = try? JSONEncoder().encode(message) else { return Data() }
        return data + Data([0x0A])
    }

    static func decode<Message: Decodable>(_ line: String) -> Message? {
        try? JSONDecoder().decode(Message.self, from: Data(line.utf8))
    }
}
