import Foundation

struct AgentThreadLog: Sendable {
    let url: URL

    func append(_ record: AgentLogRecord) {
        guard let data = try? JSONEncoder().encode(record) else { return }
        let line = data + Data([0x0A])
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? line.write(to: url, options: .atomic)
        }
    }

    func load() -> [AgentLogRecord] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        return data.split(separator: 0x0A).compactMap { try? decoder.decode(AgentLogRecord.self, from: Data($0)) }
    }

    func delete() {
        try? FileManager.default.removeItem(at: url)
    }

    static func replay(_ records: [AgentLogRecord], expiringPermissions: Bool = true) -> Transcript {
        var transcript = Transcript()
        var lastDate = Date(timeIntervalSince1970: 0)
        for record in records {
            switch record {
            case .cli(let line):
                for event in AgentEvent.decode(line) { transcript.apply(event, at: lastDate) }
            case .user(let text, let date):
                lastDate = date
                transcript.appendUser(text, at: date)
            case .message(let text, let attachments, let date):
                lastDate = date
                transcript.appendUser(text, attachments: attachments, at: date)
            case .resolution(let requestID, let resolution):
                transcript.resolve(requestID, as: resolution)
            case .notice(let text, let isError, let date):
                lastDate = date
                transcript.appendNotice(text, isError: isError, at: date)
            }
        }
        if expiringPermissions { transcript.expirePendingPermissions() }
        return transcript
    }
}
