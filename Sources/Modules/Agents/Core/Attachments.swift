import Foundation

public struct AgentAttachment: Codable, Sendable, Equatable, Identifiable, Hashable {
    public enum Kind: String, Codable, Sendable {
        case image
        case file
    }

    public var kind: Kind
    public var path: String

    public var id: String { path }
    public var name: String { URL(fileURLWithPath: path).lastPathComponent }

    public init(kind: Kind, path: String) {
        self.kind = kind
        self.path = path
    }

    public static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "tif", "bmp"]

    public static func forFile(_ path: String) -> AgentAttachment {
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        return AgentAttachment(kind: imageExtensions.contains(ext) ? .image : .file, path: path)
    }

    public static func prompt(_ text: String, attaching attachments: [AgentAttachment]) -> String {
        let files = attachments.filter { $0.kind == .file }
        guard !files.isEmpty else { return text }
        let list = files.map { FileMentions.mention($0.path) }.joined(separator: " ")
        return text.isEmpty ? list : text + "\n\n" + list
    }
}

public struct EncodedImage: Sendable, Equatable {
    public var mediaType: String
    public var base64: String

    public init(mediaType: String, base64: String) {
        self.mediaType = mediaType
        self.base64 = base64
    }
}
