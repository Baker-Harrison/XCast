import AppKit
import SwiftUI
import XCastCore
import XCastKit

@MainActor
enum ScriptRunnerFlow {
    static func start(_ script: ScriptCommand, environment: AppEnvironment, vm: LauncherViewModel) {
        if !script.arguments.isEmpty {
            askArguments(script, collected: [], environment: environment, vm: vm)
        } else {
            confirmAndExecute(script, arguments: [], environment: environment, vm: vm)
        }
    }

    private static func confirmAndExecute(_ script: ScriptCommand, arguments: [String],
                                          environment: AppEnvironment, vm: LauncherViewModel) {
        if script.needsConfirmation {
            let confirm = ConfirmScreen(title: script.title, message: "Run “\(script.title)”?", confirmTitle: "Run Script",
                                        icon: .symbol("terminal.fill", .gray)) { vm in
                execute(script, arguments: arguments, environment: environment, vm: vm)
            }
            if vm.isAtRoot { vm.push(confirm) } else { vm.replaceTop(with: confirm) }
        } else {
            execute(script, arguments: arguments, environment: environment, vm: vm)
        }
    }

    private static func askArguments(_ script: ScriptCommand, collected: [String],
                                     environment: AppEnvironment, vm: LauncherViewModel) {
        let index = collected.count
        guard index < script.arguments.count else {
            confirmAndExecute(script, arguments: collected, environment: environment, vm: vm)
            return
        }
        let argument = script.arguments[index]
        let isLast = index == script.arguments.count - 1
        let screen = ArgumentScreen(title: script.title, placeholder: argument.placeholder,
                                    icon: .symbol("terminal.fill", .gray),
                                    actionTitle: isLast ? "Run with" : "Next:",
                                    allowsEmpty: argument.isOptional) { value, vm in
            let next = collected + [value]
            if isLast {
                confirmAndExecute(script, arguments: next, environment: environment, vm: vm)
            } else {
                vm.pop()
                askArguments(script, collected: next, environment: environment, vm: vm)
            }
        }
        vm.push(screen)
    }

    private static func execute(_ script: ScriptCommand, arguments: [String],
                                environment: AppEnvironment, vm: LauncherViewModel) {
        switch script.mode {
        case .fullOutput:
            let output = TextOutputScreen(title: script.title, loading: true)
            if vm.isAtRoot { vm.push(output) } else { vm.replaceTop(with: output) }
            environment.scripts.run(script, arguments: arguments) { result in
                output.finish(with: result.output)
                if !result.succeeded { vm.showToast(result.failureSummary, style: .failure) }
            }
        case .silent:
            vm.close()
            environment.scripts.run(script, arguments: arguments) { result in
                let line = ScriptCommandParser.lastLine(of: result.output)
                if !result.succeeded {
                    HUD.show(result.timedOut ? result.failureSummary : (line ?? "Script failed"), symbol: "exclamationmark.triangle.fill")
                } else if let line {
                    HUD.show(line)
                }
            }
        case .compact, .inline:
            if !vm.isAtRoot { vm.popToRoot() }
            vm.showToast("Running \(script.title)…", style: .info)
            environment.scripts.run(script, arguments: arguments) { result in
                let line = result.timedOut ? result.failureSummary : (ScriptCommandParser.lastLine(of: result.output) ?? (result.succeeded ? "Done" : "Failed"))
                if vm.controller?.isVisible == true {
                    vm.showToast(line, style: result.succeeded ? .success : .failure)
                } else {
                    HUD.show(line, symbol: result.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                }
            }
        }
    }
}
