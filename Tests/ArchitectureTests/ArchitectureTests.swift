import Foundation
import Testing

private let moduleNames: Set<String> = {
    let base = SourceTree.root.appendingPathComponent("Sources/Modules")
    let entries = (try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
    return Set(entries.compactMap { url -> String? in
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return nil }
        let hasInclude = FileManager.default.fileExists(atPath: url.appendingPathComponent("include").path)
        return hasInclude ? nil : url.lastPathComponent
    })
}()
private let moduleKits = Set(moduleNames.map { "\($0)Kit" })

private let allowedLayers: [String: Set<String>] = [
    "XCastCore": [],
    "XCastKit": [],
    "CMonitor": [],
    "XCast": Set(["XCastCore", "XCastKit"]).union(moduleKits),
]

private func strippingStrings(_ line: String) -> String {
    line.replacingOccurrences(of: #""(?:[^"\\]|\\.)*""#, with: "\"\"", options: .regularExpression)
}

private func hasComment(_ line: String) -> Bool {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    if trimmed.hasPrefix("// swift-tools-version") || trimmed.hasPrefix("#!") { return false }
    return strippingStrings(line).contains("//") || trimmed.hasPrefix("/*")
}

@Suite struct RepositoryHygiene {
    @Test func sourcesCarryNoComments() {
        var offenders: [String] = []
        for file in SourceTree.codeFiles {
            for (index, line) in file.lines.enumerated() where file.name.hasSuffix(".sh") ? line.trimmingCharacters(in: .whitespaces).hasPrefix("#") && !line.hasPrefix("#!") : hasComment(line) {
                offenders.append("\(file.path):\(index + 1)")
            }
        }
        #expect(offenders.isEmpty, "comments are not allowed: \(offenders.prefix(20))")
    }

    @Test func onlyAgentsMarkdownExists() {
        let markdown = Set(SourceTree.trackedPaths().filter { $0.hasSuffix(".md") || $0.hasPrefix("docs") })
        let allowed: Set<String> = ["AGENTS.md", "DESIGN.md"]
        #expect(markdown.isSubset(of: allowed), "documentation files are not allowed: \(markdown.subtracting(allowed).sorted())")
    }

    @Test func swiftFileNamesAreUniqueAcrossTargets() {
        let names = Dictionary(grouping: SourceTree.swiftSources, by: \.name).filter { $0.value.count > 1 }
        #expect(names.isEmpty, "rename duplicates so each file says what it holds: \(names.keys.sorted())")
    }
}

@Suite struct FileSize {
    static let maximumLines = 400

    @Test func filesStayWithinTheLineBudget() {
        let oversized = SourceTree.swiftSources.filter { $0.lines.count > Self.maximumLines }.map(\.path)
        #expect(oversized.isEmpty, "split by responsibility: \(oversized)")
    }
}

@Suite struct ForbiddenConstructs {
    private func occurrences(of needle: String, allowing allowed: Set<String> = []) -> [String] {
        var found: [String] = []
        for file in SourceTree.swiftSources where !allowed.contains(file.name) {
            for (index, line) in file.lines.enumerated() where strippingStrings(line).contains(needle) {
                found.append("\(file.path):\(index + 1)")
            }
        }
        return found
    }

    @Test func noForceTryOrForceCast() {
        #expect(occurrences(of: "try!").isEmpty)
        #expect(occurrences(of: " as! ").isEmpty, "use a conditional cast: \(occurrences(of: " as! "))")
    }

    @Test func noFatalError() {
        #expect(occurrences(of: "fatalError(").isEmpty, "use typed errors: \(occurrences(of: "fatalError("))")
    }

    @Test func uncheckedSendableLivesOnlyInForeignSendableFiles() {
        let found = occurrences(of: "@unchecked Sendable", allowing: ["ForeignSendable.swift", "AVForeignSendable.swift"])
        #expect(found.isEmpty, "use real isolation: \(found)")
    }

    @Test func floatingPanelsAreBuiltOnlyThroughTheSharedFactory() {
        let found = occurrences(of: "NSPanel(contentRect:", allowing: ["FloatingPanel.swift"])
        #expect(found.isEmpty, "use NSPanel.floating(frame:): \(found)")
    }

    @Test func standardUserDefaultsIsReachedOnlyThroughPreferences() {
        let found = occurrences(of: "UserDefaults.standard", allowing: ["PreferenceStore.swift"])
        #expect(found.isEmpty, "go through Preferences: \(found)")
    }

    @Test func mainQueueDispatchIsReplacedByMainActor() {
        let found = occurrences(of: "DispatchQueue.main", allowing: ["MainThread.swift"])
        #expect(found.isEmpty, "use @MainActor tasks: \(found)")
    }

    @Test func noGlobalSingletons() {
        let found = occurrences(of: "static let shared") + occurrences(of: "static var shared")
        #expect(found.isEmpty, "inject dependencies instead of singletons: \(found)")
    }

    @Test func modulesUseSettingsStoreInsteadOfAppStorage() {
        var found: [String] = []
        for file in SourceTree.swiftSources where file.module.map(moduleNames.contains) == true {
            for (index, line) in file.lines.enumerated() where strippingStrings(line).contains("@AppStorage") {
                found.append("\(file.path):\(index + 1)")
            }
        }
        #expect(found.isEmpty, "use SettingsStore instead of @AppStorage: \(found)")
    }
}

@Suite struct ModuleLayout {
    static let allowedFolders: Set<String> = ["Module", "Model", "Services", "UI"]

    @Test func modulesFollowStandardDirectoryLayout() {
        var violations: [String] = []
        for file in SourceTree.swiftSources {
            let parts = file.path.split(separator: "/").map(String.init)
            guard parts.count >= 4, parts[0] == "Sources", parts[1] == "Modules", moduleNames.contains(parts[2]) else { continue }
            if !Self.allowedFolders.contains(parts[3]) {
                violations.append(file.path)
            }
        }
        #expect(violations.isEmpty, "place module files under Module, Model, Services or UI: \(violations)")
    }
}

@Suite struct Layering {
    private func imports(of file: SourceFile) -> Set<String> {
        Set(file.lines.compactMap { line -> String? in
            guard line.hasPrefix("import ") else { return nil }
            return line.dropFirst("import ".count).split(separator: ".").first.map(String.init)
        })
    }

    @Test func modulesDependOnlyOnTheSharedLayers() {
        var violations: [String] = []
        for file in SourceTree.swiftSources {
            guard let module = file.module, moduleNames.contains(module) else { continue }
            for imported in imports(of: file) where moduleKits.contains(imported) && imported != "\(module)Kit" {
                violations.append("\(file.path) imports \(imported)")
            }
        }
        #expect(violations.isEmpty, "\(violations)")
    }

    @Test func sharedLayersDoNotKnowTheApp() {
        var violations: [String] = []
        for file in SourceTree.swiftSources {
            guard let module = file.module, let allowed = allowedLayers[module] else { continue }
            for imported in imports(of: file) where imported.hasPrefix("XCast") && imported != module && !allowed.contains(imported) {
                violations.append("\(file.path) imports \(imported)")
            }
        }
        #expect(violations.isEmpty, "\(violations)")
    }

    @Test func coreStaysFreeOfUserInterfaceFrameworks() {
        let core = SourceTree.swiftSources.filter { $0.module == "XCastCore" }
        let leaks = core.filter { !imports(of: $0).isDisjoint(with: ["AppKit", "SwiftUI"]) }.map(\.path)
        #expect(leaks.isEmpty, "\(leaks)")
    }
}
