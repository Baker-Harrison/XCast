import Foundation

/// A user script exposed as a launcher command.
///
/// Scripts describe themselves with metadata comments, for example:
///
///     #!/bin/bash
///     # @xcast.schemaVersion 1
///     # @xcast.title Say Hello
///     # @xcast.mode fullOutput
///     # @xcast.icon 👋
///     # @xcast.packageName Examples
///     # @xcast.argument1 { "type": "text", "placeholder": "Name" }
///
/// `@raycast.*` keys are accepted too, so existing script commands work unchanged.
public struct ScriptCommand: Equatable, Identifiable, Hashable, Sendable {
    public enum Mode: String, Equatable, Hashable, Sendable {
        /// Output is shown in a full view inside the launcher.
        case fullOutput
        /// The last line of output is shown in a toast/HUD.
        case compact
        /// The launcher closes; the last line is shown in a HUD.
        case silent
        /// Treated like `compact`.
        case inline
    }

    public struct Argument: Equatable, Hashable, Sendable {
        public var placeholder: String
        public var isOptional: Bool
        public var isSecure: Bool

        public init(placeholder: String, isOptional: Bool = false, isSecure: Bool = false) {
            self.placeholder = placeholder
            self.isOptional = isOptional
            self.isSecure = isSecure
        }
    }

    public var path: String
    public var title: String
    public var mode: Mode
    public var icon: String?
    public var packageName: String?
    public var description: String?
    public var arguments: [Argument]
    public var needsConfirmation: Bool
    public var currentDirectoryPath: String?
    /// Interpreter from the shebang line, e.g. `["/usr/bin/env", "python3"]`.
    public var interpreter: [String]?

    public var id: String { path }

    public init(path: String, title: String, mode: Mode = .compact, icon: String? = nil,
                packageName: String? = nil, description: String? = nil, arguments: [Argument] = [],
                needsConfirmation: Bool = false, currentDirectoryPath: String? = nil, interpreter: [String]? = nil) {
        self.path = path
        self.title = title
        self.mode = mode
        self.icon = icon
        self.packageName = packageName
        self.description = description
        self.arguments = arguments
        self.needsConfirmation = needsConfirmation
        self.currentDirectoryPath = currentDirectoryPath
        self.interpreter = interpreter
    }
}

public enum ScriptCommandParser: Sendable {

    /// Parses script metadata. Returns `nil` if the file has no title.
    public static func parse(contents: String, path: String) -> ScriptCommand? {
        var fields: [String: String] = [:]
        var argumentFields: [(Int, String)] = []
        var interpreter: [String]?

        for (lineNumber, rawLine) in contents.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if lineNumber > 200 { break }
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if lineNumber == 0 && line.hasPrefix("#!") {
                let parts = line.dropFirst(2).split(separator: " ").map(String.init)
                if !parts.isEmpty { interpreter = parts }
                continue
            }
            guard let range = line.range(of: "@xcast.") ?? line.range(of: "@raycast.") else { continue }
            // Must be inside a comment.
            let before = line[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            guard ["#", "//", "--", ";", "%", "'"].contains(where: { before.hasPrefix($0) }) else { continue }

            let rest = line[range.upperBound...]
            let key: String
            let value: String
            if let space = rest.firstIndex(where: { $0 == " " || $0 == "\t" }) {
                key = String(rest[..<space])
                value = rest[space...].trimmingCharacters(in: .whitespaces)
            } else {
                key = String(rest)
                value = ""
            }
            if key.hasPrefix("argument"), let n = Int(key.dropFirst("argument".count)) {
                argumentFields.append((n, value))
            } else {
                fields[key] = value
            }
        }

        guard let title = fields["title"], !title.isEmpty else { return nil }

        let arguments = argumentFields
            .sorted { $0.0 < $1.0 }
            .prefix(3)
            .map { parseArgument($0.1) }

        func nonEmpty(_ key: String) -> String? {
            guard let v = fields[key], !v.isEmpty else { return nil }
            return v
        }

        return ScriptCommand(
            path: path,
            title: title,
            mode: Mode(rawValue: fields["mode"] ?? "") ?? .compact,
            icon: nonEmpty("icon"),
            packageName: nonEmpty("packageName"),
            description: nonEmpty("description"),
            arguments: Array(arguments),
            needsConfirmation: fields["needsConfirmation"] == "true",
            currentDirectoryPath: nonEmpty("currentDirectoryPath"),
            interpreter: interpreter
        )
    }

    private typealias Mode = ScriptCommand.Mode

    static func parseArgument(_ value: String) -> ScriptCommand.Argument {
        if value.hasPrefix("{"),
           let data = value.data(using: .utf8),
           let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            let placeholder = json["placeholder"] as? String ?? "Argument"
            let optional = json["optional"] as? Bool ?? false
            let secure = (json["type"] as? String) == "password" || (json["secure"] as? Bool ?? false)
            return ScriptCommand.Argument(placeholder: placeholder, isOptional: optional, isSecure: secure)
        }
        return ScriptCommand.Argument(placeholder: value.isEmpty ? "Argument" : value)
    }

    /// The command line used to execute a script.
    public static func commandLine(for command: ScriptCommand, isExecutable: Bool, arguments: [String]) -> [String] {
        if isExecutable {
            return [command.path] + arguments
        }
        if let interpreter = command.interpreter, !interpreter.isEmpty {
            return interpreter + [command.path] + arguments
        }
        return ["/bin/bash", command.path] + arguments
    }

    /// Last non-empty line of output, used for compact/silent modes.
    public static func lastLine(of output: String) -> String? {
        output
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last { !$0.isEmpty }
    }

    /// A sample script written to the scripts folder on first launch.
    public static let sampleScript = """
    #!/bin/bash

    # Required parameters:
    # @xcast.schemaVersion 1
    # @xcast.title Say Hello
    # @xcast.mode fullOutput

    # Optional parameters:
    # @xcast.icon 👋
    # @xcast.packageName Examples
    # @xcast.description A sample XCast script command
    # @xcast.argument1 { "type": "text", "placeholder": "Your name", "optional": true }

    NAME="${1:-World}"
    echo "Hello, $NAME!"
    echo ""
    echo "This output comes from a script command in:"
    echo "$(dirname "$0")"
    echo ""
    echo "Edit or add scripts there, then run 'Reload Script Commands'."
    """
}
