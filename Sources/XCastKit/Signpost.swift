import os

public enum Signpost {
    private static let signposter = OSSignposter(subsystem: "app.xcast", category: "performance")

    @discardableResult
    public static func measure<T>(_ name: StaticString, _ body: () throws -> T) rethrows -> T {
        let state = signposter.beginInterval(name)
        defer { signposter.endInterval(name, state) }
        return try body()
    }
}
