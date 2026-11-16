import AppKit
import Combine
import ServiceManagement
import SwiftUI
import XCastCore
import XCastKit

struct ScriptSettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var scripts: ScriptCommandStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Script Commands")
                .font(.headline)
            Text("Any script in this folder with an `@xcast.title` comment becomes a command. Existing `@raycast.*` script commands work as-is.")
                .foregroundStyle(.secondary)
            HStack {
                TextField("Folder", text: $settings.scriptDirectoryPath)
                    .textFieldStyle(.roundedBorder)
                Button("Choose…") { chooseFolder() }
                Button("Open") {
                    scripts.prepareDirectory()
                    NSWorkspace.shared.open(scripts.directory)
                }
                Button("Reload") { scripts.reload() }
            }
            List(scripts.commands) { command in
                HStack {
                    Text(command.icon ?? "⚙️")
                    VStack(alignment: .leading) {
                        Text(command.title)
                        Text((command.path as NSString).abbreviatingWithTildeInPath)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(command.mode.rawValue).font(.caption).foregroundStyle(.secondary)
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
        }
        .onAppear { scripts.reload() }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = scripts.directory
        if panel.runModal() == .OK, let url = panel.url {
            settings.scriptDirectoryPath = url.path
            scripts.reload()
        }
    }
}
