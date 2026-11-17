import Foundation

public struct ClipboardIgnoreList: Equatable, Sendable {
    private let names: Set<String>

    public init(parsing rawValue: String) {
        names = Set(
            rawValue
                .split(whereSeparator: { $0 == "," || $0.isNewline })
                .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                .filter { !$0.isEmpty }
        )
    }

    public func ignores(appNamed name: String?) -> Bool {
        guard let name else { return false }
        return names.contains(name.trimmingCharacters(in: .whitespaces).lowercased())
    }
}
