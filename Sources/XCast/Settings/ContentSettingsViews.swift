import AppKit
import ServiceManagement
import SwiftUI
import XCastCore
import XCastKit

private struct MasterDetailSettingsView<Item: Identifiable, Editor: View>: View where Item.ID == UUID {
    let items: [Item]
    @Binding var selection: UUID?
    let name: (Item) -> String
    let keyword: (Item) -> String
    let emptySymbol: String
    let emptyNoun: String
    let onAdd: () -> UUID
    let onDelete: (UUID) -> Void
    let onUpdate: (Int, Item) -> Void
    var onMove: ((IndexSet, Int) -> Void)? = nil
    @ViewBuilder let editor: (Binding<Item>) -> Editor

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(items) { item in
                        HStack(spacing: 6) {
                            Text(name(item).isEmpty ? "Untitled" : name(item)).font(.system(size: 12.5)).lineLimit(1)
                            Spacer(minLength: 4)
                            if !keyword(item).isEmpty {
                                Text(keyword(item)).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .padding(.vertical, 2).tag(item.id)
                    }
                    .onMove(perform: onMove)
                }
                .listStyle(.inset)
                Divider()
                HStack(spacing: 2) {
                    Button { selection = onAdd() } label: { Image(systemName: "plus").frame(width: 24, height: 22) }
                    Button(action: removeSelected) { Image(systemName: "minus").frame(width: 24, height: 22) }.disabled(selection == nil)
                    Spacer()
                    Text("\(items.count)").font(.caption).foregroundStyle(.tertiary).monospacedDigit().padding(.trailing, 8)
                }
                .buttonStyle(.borderless).padding(.horizontal, 6).padding(.vertical, 4)
            }
            .frame(width: 215)
            Divider()
            if let id = selection, let binding = itemBinding(for: id) {
                editor(binding).id(id)
            } else {
                EmptyEditor(symbol: emptySymbol, title: items.isEmpty ? "No \(emptyNoun)s" : "No Selection", actionTitle: "New \(emptyNoun)") { selection = onAdd() }
            }
        }
        .onAppear { ensureSelection() }
        .onChange(of: items.map(\.id)) { _, _ in ensureSelection() }
    }

    private func ensureSelection() {
        if let cur = selection, items.contains(where: { $0.id == cur }) { return }
        selection = items.first?.id
    }

    private func removeSelected() {
        guard let id = selection, let idx = items.firstIndex(where: { $0.id == id }) else { return }
        selection = items.count > 1 ? items[idx + 1 < items.count ? idx + 1 : idx - 1].id : nil
        onDelete(id)
    }

    private func itemBinding(for id: UUID) -> Binding<Item>? {
        guard let initial = items.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { items.first { $0.id == id } ?? initial },
            set: { if let i = items.firstIndex(where: { $0.id == id }) { onUpdate(i, $0) } }
        )
    }
}

struct SnippetSettingsView: View {
    @ObservedObject var store: SnippetStore
    @ObservedObject var settings: AppSettings
    let permissions: PermissionCenter
    let host: XCastHosting
    @ObservedObject var state: SettingsState
    private static let placeholders = ["{date}", "{time}", "{datetime}", "{day}", "{date:yyyy-MM-dd}", "{clipboard}", "{uuid}", "{cursor}"]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Toggle("Auto-expand keywords", isOn: $settings.snippetExpansionEnabled).toggleStyle(.switch).controlSize(.small)
                Spacer(minLength: 8)
                if settings.snippetExpansionEnabled && permissions.status(of: .accessibility) != .granted {
                    Label("Needs Accessibility", systemImage: "exclamationmark.triangle.fill").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.orange)
                    Button("Permissions…") { host.openPermissions() }.controlSize(.small)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Divider()
            MasterDetailSettingsView(items: store.snippets, selection: $state.selectedSnippetID, name: \.name, keyword: \.keyword,
                                     emptySymbol: "text.quote", emptyNoun: "Snippet", onAdd: { store.add().id },
                                     onDelete: { store.delete(id: $0) }, onUpdate: { store.snippets[$0] = $1 }) { snippet in
                Form {
                    Section("Snippet") {
                        TextField("Name", text: snippet.name, prompt: Text("Snippet name"))
                        TextField("Keyword", text: snippet.keyword, prompt: Text(";sig"))
                    }
                    Section("Content") {
                        let box = RoundedRectangle(cornerRadius: 6, style: .continuous)
                        TextEditor(text: snippet.text).font(.system(size: 13, design: .monospaced)).scrollContentBackground(.hidden)
                            .padding(8).frame(minHeight: 160)
                            .background(box.fill(Color(nsColor: .textBackgroundColor)))
                            .overlay(box.stroke(Color(nsColor: .separatorColor), lineWidth: 0.75))
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 6)], alignment: .leading, spacing: 6) {
                            ForEach(Self.placeholders, id: \.self) { token in
                                Button { snippet.wrappedValue.text += token } label: {
                                    Text(token).font(.system(size: 11, design: .monospaced)).lineLimit(1).frame(maxWidth: .infinity)
                                }.buttonStyle(.bordered).controlSize(.small)
                            }
                        }
                    }
                }.formStyle(.grouped).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

struct QuickLinkSettingsView: View {
    @ObservedObject var store: QuickLinkStore
    @ObservedObject var state: SettingsState

    var body: some View {
        MasterDetailSettingsView(items: store.links, selection: $state.selectedQuickLinkID, name: \.name, keyword: \.keyword,
                                 emptySymbol: "link", emptyNoun: "Quick Link", onAdd: { store.add().id },
                                 onDelete: { store.delete(id: $0) }, onUpdate: { store.links[$0] = $1 },
                                 onMove: { store.links.move(fromOffsets: $0, toOffset: $1) }) { link in
            Form {
                Section("Quick Link") {
                    TextField("Name", text: link.name, prompt: Text("Quick link name"))
                    TextField("Keyword", text: link.keyword, prompt: Text("gh"))
                    TextField("URL", text: link.urlTemplate, prompt: Text("https://example.com/search?q={query}"))
                }
                if !link.wrappedValue.urlTemplate.trimmingCharacters(in: .whitespaces).isEmpty {
                    Section("Preview") {
                        if let url = link.wrappedValue.needsQuery ? link.wrappedValue.url(for: "example") : link.wrappedValue.url() {
                            HStack(spacing: 10) {
                                Text(url.absoluteString).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                                Spacer(minLength: 8)
                                Button("Open") { NSWorkspace.shared.open(url) }.controlSize(.small)
                            }
                        } else {
                            Label("Invalid URL or file path", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                        }
                    }
                }
            }.formStyle(.grouped).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct GeneralSettingsView: View {
    let environment: AppEnvironment
    @ObservedObject var settings: AppSettings
    @ObservedObject var clipboard: ClipboardMonitor
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        let total = clipboard.history.entries.count
        let unpinned = clipboard.history.entries.filter { !$0.isPinned }.count
        let summary = total - unpinned > 0 ? "\(total) stored (\(total - unpinned) pinned)" : "\(total) stored"
        Form {
            Section("Launcher") {
                LabeledContent("Hotkey") {
                    HotKeyRecorderField(combo: Binding(get: { settings.launcherHotKey }, set: { settings.launcherHotKey = $0 ?? .defaultLauncher }),
                                        defaultCombo: .defaultLauncher, recordingChanged: { environment.setHotKeyPaused($0) })
                }
                if settings.shortcutUnavailable {
                    Label("This shortcut is unavailable. Choose another combination.", systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
                }
                Toggle("Launch at login", isOn: Binding(get: { launchAtLogin }, set: { enabled in setLaunchAtLogin(enabled) }))
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
                Toggle("Show menu bar icon", isOn: $settings.showMenuBarIcon)
            }
            Section("Clipboard History") {
                Toggle("Record clipboard history", isOn: $settings.clipboardHistoryEnabled)
                Toggle("Capture copied images", isOn: $settings.clipboardCapturesImages).disabled(!settings.clipboardHistoryEnabled)
                TextField("Ignored apps", text: $settings.clipboardIgnoredApps, prompt: Text("Keychain Access, Terminal")).disabled(!settings.clipboardHistoryEnabled)
                Text("App exclusions use the active app. Copies made while switching to or from an ignored app may be skipped.").font(.caption).foregroundStyle(.secondary)
                Picker("Keep up to", selection: $settings.clipboardHistoryLimit) {
                    ForEach([50, 100, 300, 500, 1000], id: \.self) { Text("\($0) entries").tag($0) }
                }.disabled(!settings.clipboardHistoryEnabled)
                LabeledContent("Stored") {
                    HStack(spacing: 10) {
                        Text(summary).font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
                        Button("Clear Unpinned") { clipboard.clear() }.controlSize(.small).disabled(unpinned == 0)
                    }
                }
            }
            Section("Search") {
                Toggle("Personalized ranking", isOn: $settings.personalizedRankingEnabled)
                Toggle("Only search home folder", isOn: $settings.fileSearchInHomeOnly)
                LabeledContent("Ranking data") {
                    Button("Reset") {
                        environment.usage.clearLearnedData()
                        environment.host.showHUD("Reset ranking data", symbol: "checkmark.circle.fill")
                    }.controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { launchAtLogin = SMAppService.mainApp.status == .enabled }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in launchAtLogin = SMAppService.mainApp.status == .enabled }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = error.localizedDescription }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

struct ScriptSettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var scripts: ScriptCommandStore

    var body: some View {
        Form {
            Section("Folder") {
                HStack(spacing: 8) {
                    TextField("Path", text: $settings.scriptDirectoryPath, prompt: Text("~/Library/Application Support/XCast/Script Commands")).onSubmit { scripts.reload() }
                    Button("Choose…") {
                        if let url = FileDialogs.chooseFolder(initial: scripts.directory) { settings.scriptDirectoryPath = url.path; scripts.reload() }
                    }
                }
                HStack(spacing: 8) {
                    Button("Open in Finder") { scripts.prepareDirectory(); NSWorkspace.shared.open(scripts.directory) }
                    Button("Reload") { scripts.reload() }
                    Spacer()
                }
            }
            Section("Scripts (\(scripts.commands.count))") {
                if scripts.commands.isEmpty {
                    HStack {
                        Text("No script commands found.").foregroundStyle(.secondary)
                        Spacer(minLength: 12)
                        Button("Create Sample") { scripts.prepareDirectory(); scripts.reload() }.controlSize(.small)
                    }.padding(.vertical, 2)
                } else {
                    ForEach(scripts.commands) { cmd in
                        HStack(spacing: 10) {
                            if let icon = cmd.icon, !icon.isEmpty { Text(icon).font(.system(size: 15)).frame(width: 22) }
                            else { XCastIconBadge(symbol: "terminal", color: .indigo, size: 22) }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(cmd.title)
                                Text((cmd.path as NSString).abbreviatingWithTildeInPath).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                            Spacer(minLength: 8)
                            Text(cmd.mode.rawValue).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.primary.opacity(0.06)))
                            Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: cmd.path)]) } label: { Image(systemName: "folder") }
                                .buttonStyle(.borderless).foregroundStyle(.secondary).help("Reveal in Finder")
                        }
                    }
                }
            }
        }
        .formStyle(.grouped).onAppear { scripts.reload() }
    }
}

struct PermissionsSettingsView: View {
    @ObservedObject var registry: ModuleRegistry
    let permissions: PermissionCenter
    @State private var statuses: [Permission: Permission.Status] = [:]

    private var needs: [(permission: Permission, reasons: [(String, String)])] {
        var map: [Permission: [(String, String)]] = [.accessibility: [("XCast", "Paste, window management, and snippets")]]
        for m in registry.active { for p in m.permissions { map[p.permission, default: []].append((m.name, p.reason)) } }
        return Permission.allCases.compactMap { p in map[p].map { (p, $0) } }
    }

    var body: some View {
        Form {
            Section {
                ForEach(needs, id: \.permission.id) { need in
                    let status = statuses[need.permission] ?? permissions.status(of: need.permission)
                    HStack(alignment: .top, spacing: 12) {
                        XCastIconBadge(symbol: need.permission.symbol, color: .blue, size: 26).padding(.top, 1)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(need.permission.title).font(.system(size: 13, weight: .semibold))
                            ForEach(Array(need.reasons.enumerated()), id: \.offset) { _, r in
                                (Text(r.0).fontWeight(.medium) + Text(" · \(r.1)")).font(.system(size: 11.5)).foregroundStyle(.secondary)
                            }
                            if status == .denied {
                                HStack(spacing: 6) {
                                    Button("Open Settings") { need.permission.openSystemSettings() }
                                    if need.permission.canReset { Button("Reset") { permissions.reset(need.permission); refreshSoon() } }
                                    if need.permission.needsRelaunchAfterGranting { Button("Relaunch") { Permission.relaunch() } }
                                }.controlSize(.small).padding(.top, 4)
                            }
                        }
                        Spacer(minLength: 12)
                        switch status {
                        case .granted: pill("Allowed", .green)
                        case .denied: pill("Off", .orange)
                        case .notDetermined: Button("Allow") { permissions.request(need.permission); refreshSoon() }.buttonStyle(.borderedProminent).controlSize(.small)
                        }
                    }.padding(.vertical, 3)
                }
            }
        }
        .formStyle(.grouped).onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(2.5)); if !Task.isCancelled { refresh() } } }
    }

    private func pill(_ title: String, _ color: Color) -> some View {
        Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(color.opacity(0.14)))
    }

    private func refresh() {
        permissions.refreshNotificationStatus()
        let updated = Dictionary(uniqueKeysWithValues: Permission.allCases.map { ($0, permissions.status(of: $0)) })
        if statuses != updated { statuses = updated }
    }

    private func refreshSoon() { MainThread.after(0.6) { refresh() } }
}
