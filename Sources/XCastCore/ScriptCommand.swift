import Foundation

public struct ScriptCommand: Equatable, Identifiable, Hashable, Sendable {
    public enum Mode: String, Equatable, Hashable, Sendable { case fullOutput, compact, silent, inline }
    public struct Argument: Equatable, Hashable, Sendable {
        public var placeholder: String, isOptional: Bool, isSecure: Bool
        public init(placeholder: String, isOptional: Bool = false, isSecure: Bool = false) { self.placeholder = placeholder; self.isOptional = isOptional; self.isSecure = isSecure }
    }

    public var path: String, title: String, mode: Mode, icon: String?, packageName: String?, description: String?
    public var arguments: [Argument], needsConfirmation: Bool, currentDirectoryPath: String?, interpreter: [String]?
    public var id: String { path }

    public init(path: String, title: String, mode: Mode = .compact, icon: String? = nil, packageName: String? = nil, description: String? = nil,
                arguments: [Argument] = [], needsConfirmation: Bool = false, currentDirectoryPath: String? = nil, interpreter: [String]? = nil) {
        self.path = path; self.title = title; self.mode = mode; self.icon = icon; self.packageName = packageName
        self.description = description; self.arguments = arguments; self.needsConfirmation = needsConfirmation
        self.currentDirectoryPath = currentDirectoryPath; self.interpreter = interpreter
    }
}

public enum ScriptCommandParser: Sendable {
    public static func parse(contents: String, path: String) -> ScriptCommand? {
        var fields: [String: String] = [:], argFields: [(Int, String)] = [], interpreter: [String]?
        for (i, raw) in contents.split(separator: "\n", omittingEmptySubsequences: false).prefix(201).enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if i == 0 && line.hasPrefix("#!") { let p = line.dropFirst(2).split(separator: " ").map(String.init); if !p.isEmpty { interpreter = p }; continue }
            guard let range = line.range(of: "@xcast.") ?? line.range(of: "@raycast."),
                  ["#", "//", "--", ";", "%", "'"].contains(where: line[..<range.lowerBound].trimmingCharacters(in: .whitespaces).hasPrefix) else { continue }
            let rest = line[range.upperBound...], sp = rest.firstIndex { $0 == " " || $0 == "\t" }
            let key = String(sp.map { rest[..<$0] } ?? rest), val = sp.map { rest[$0...].trimmingCharacters(in: .whitespaces) } ?? ""
            if key.hasPrefix("argument"), let n = Int(key.dropFirst(8)) { argFields.append((n, val)) } else { fields[key] = val }
        }
        guard let title = fields["title"], !title.isEmpty else { return nil }
        let opt: (String) -> String? = { fields[$0].flatMap { $0.isEmpty ? nil : $0 } }
        return ScriptCommand(
            path: path, title: title, mode: ScriptCommand.Mode(rawValue: fields["mode"] ?? "") ?? .compact,
            icon: opt("icon"), packageName: opt("packageName"), description: opt("description"),
            arguments: argFields.sorted { $0.0 < $1.0 }.prefix(3).map { parseArg($0.1) },
            needsConfirmation: fields["needsConfirmation"] == "true", currentDirectoryPath: opt("currentDirectoryPath"), interpreter: interpreter
        )
    }

    private static func parseArg(_ value: String) -> ScriptCommand.Argument {
        if value.hasPrefix("{"), let data = value.data(using: .utf8), let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            return ScriptCommand.Argument(placeholder: j["placeholder"] as? String ?? "Argument", isOptional: j["optional"] as? Bool ?? false,
                                          isSecure: (j["type"] as? String) == "password" || (j["secure"] as? Bool ?? false))
        }
        return ScriptCommand.Argument(placeholder: value.isEmpty ? "Argument" : value)
    }

    public static func commandLine(for command: ScriptCommand, isExecutable: Bool, arguments: [String]) -> [String] {
        (isExecutable ? [] : ((command.interpreter?.isEmpty == false ? command.interpreter : nil) ?? ["/bin/bash"])) + [command.path] + arguments
    }

    public static func lastLine(of output: String) -> String? {
        output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty }
    }

    public static let sampleScript = [
        "#!/bin/bash", "", "# @xcast.schemaVersion 1", "# @xcast.title Say Hello", "# @xcast.mode fullOutput",
        "# @xcast.icon 👋", "# @xcast.packageName Examples", "# @xcast.description A sample XCast script command",
        "# @xcast.argument1 { \"type\": \"text\", \"placeholder\": \"Your name\", \"optional\": true }", "",
        "NAME=\"${1:-World}\"", "echo \"Hello, $NAME!\"", "echo \"\"", "echo \"This output comes from a script command in:\"",
        "echo \"$(dirname \"$0\")\"", "echo \"\"", "echo \"Edit or add scripts there, then run 'Reload Script Commands'.\""
    ].joined(separator: "\n")
}
