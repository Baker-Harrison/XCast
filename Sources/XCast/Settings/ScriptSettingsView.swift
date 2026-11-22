import AppKit
import SwiftUI
import XCastCore
import XCastKit

struct ScriptSettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var scripts: ScriptCommandStore

    var body: some View {
        Form {
            Section("Folder") {
                HStack(spacing: 8) {
                    TextField("Path", text: $settings.scriptDirectoryPath, prompt: Text("~/Library/Application Support/XCast/Script Commands"))
                        .onSubmit { scripts.reload() }
                    Button("Choose…") { chooseFolder() }
                }
                HStack(spacing: 8) {
                    Button("Open in Finder") {
                        scripts.prepareDirectory()
                        NSWorkspace.shared.open(scripts.directory)
                    }
                    Button("Reload") { scripts.reload() }
                    Spacer()
                }
            }

            Section("Scripts (\(scripts.commands.count))") {
                if scripts.commands.isEmpty {
                    HStack {
                        Text("No script commands found.")
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 12)
                        Button("Create Sample") {
                            scripts.prepareDirectory()
                            scripts.reload()
                        }
                        .controlSize(.small)
                    }
                    .padding(.vertical, 2)
                } else {
                    ForEach(scripts.commands) { command in
                        HStack(spacing: 10) {
                            if let icon = command.icon, !icon.isEmpty {
                                Text(icon)
                                    .font(.system(size: 15))
                                    .frame(width: 22)
                            } else {
                                XCastIconBadge(symbol: "terminal", color: .indigo, size: 22)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(command.title)
                                Text((command.path as NSString).abbreviatingWithTildeInPath)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer(minLength: 8)
                            Text(command.mode.rawValue)
                                .font(.system(size: 11, weight: .medium))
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
