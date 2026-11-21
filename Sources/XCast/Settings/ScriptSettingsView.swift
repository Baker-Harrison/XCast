import AppKit
import SwiftUI
import XCastCore

struct ScriptSettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var scripts: ScriptCommandStore

    var body: some View {
        Form {
            Section {
                HStack(spacing: 8) {
                    TextField("Folder", text: $settings.scriptDirectoryPath, prompt: Text("~/Library/Application Support/XCast/Script Commands"))
                        .onSubmit { scripts.reload() }
                    Button("Choose…") { chooseFolder() }
                }
                HStack(spacing: 8) {
                    Button("Open in Finder") {
                        scripts.prepareDirectory()
                        NSWorkspace.shared.open(scripts.directory)
                    }
                    Button("Reload Scripts") { scripts.reload() }
                    Spacer()
                }
            } header: {
                Text("Scripts Folder")
            } footer: {
                Text("Any script in this folder with an `@xcast.title` comment becomes a command. Existing `@raycast.*` script commands work as-is.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Loaded Scripts (\(scripts.commands.count))") {
                if scripts.commands.isEmpty {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("No script commands found.")
                                .foregroundStyle(.secondary)
                            Text("Add executable scripts with `@xcast.title` metadata, or open the folder to inspect the sample script.")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer(minLength: 12)
                        Button("Create Sample") {
                            scripts.prepareDirectory()
                            scripts.reload()
                        }
                        .controlSize(.small)
                    }
                    .padding(.vertical, 4)
                } else {
                    ForEach(scripts.commands) { command in
                        HStack(spacing: 10) {
                            Text(command.icon ?? "⚙️")
                                .font(.system(size: 16))
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(command.title)
                                Text((command.path as NSString).abbreviatingWithTildeInPath)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer(minLength: 8)
                            Text(command.mode.rawValue)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.primary.opacity(0.06)))
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: command.path)])
                            } label: {
                                Image(systemName: "folder")
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                            .help("Reveal in Finder")
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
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
