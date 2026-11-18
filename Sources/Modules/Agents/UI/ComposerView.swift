import AppKit
import SwiftUI

struct ComposerView: View {
    @Binding var draft: String
    @Binding var options: LaunchOptions
    let catalog: AgentModelCatalog
    @ObservedObject var preferences: AgentPreferences
    var isWorking: Bool
    var focusRequest: Int
    var warning: String?
    var placeholder = "Ask anything. @ files, / commands"
    var onSend: () -> Void
    var onStop: () -> Void
    var onEscape: () -> Bool = { false }

    @State private var height = ComposerTextView.minimumHeight
    @State private var isPickerOpen = false

    private var canSend: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                if draft.isEmpty {
                    Text(placeholder)
                        .font(.system(size: 14))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 2)
                        .allowsHitTesting(false)
                }
                ComposerTextView(text: $draft, height: $height, focusRequest: focusRequest,
                                 onSubmit: { if canSend { onSend() } }, onEscape: onEscape)
                    .frame(height: height)
            }
            HStack(spacing: 14) {
                Button(action: attachFiles) {
                    Image(systemName: "paperclip").font(.system(size: 15))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Mention files (@path)")
                if let warning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                modelButton
                Button(action: startDictation) {
                    Image(systemName: "mic").font(.system(size: 15))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Dictate")
                sendButton
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(AgentTheme.surface))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(AgentTheme.hairline))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }

    private var modelButton: some View {
        Button { isPickerOpen.toggle() } label: {
            HStack(spacing: 6) {
                ClaudeMark(size: 15)
                Text(catalog.displayName(for: options.model)).foregroundStyle(.primary)
                Text(options.effort.title).foregroundStyle(.secondary)
                if options.ultracode {
                    Image(systemName: "point.3.connected.trianglepath.dotted").foregroundStyle(AgentTheme.accent)
                }
                if options.speed == .fast {
                    Image(systemName: "bolt.fill").foregroundStyle(.yellow)
                }
                if options.permissionMode != .auto {
                    Image(systemName: options.permissionMode.symbol).foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 13.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("m", modifiers: [.command, .shift])
        .help("Model, reasoning and permissions (⇧⌘M)")
        .accessibilityLabel("Model \(catalog.displayName(for: options.model)), reasoning \(options.effort.title)")
        .popover(isPresented: $isPickerOpen, arrowEdge: .bottom) {
            ModelPickerView(options: $options, catalog: catalog, preferences: preferences)
        }
    }

    private var sendButton: some View {
        Button {
            if isWorking && !canSend { onStop() } else if canSend { onSend() }
        } label: {
            Image(systemName: isWorking && !canSend ? "stop.fill" : "arrow.up")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Circle().fill(LinearGradient(colors: [AgentTheme.accent, AgentTheme.accent.opacity(0.7)],
                                                         startPoint: .top, endPoint: .bottom)))
                .opacity(canSend || isWorking ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!canSend && !isWorking)
        .help(isWorking && !canSend ? "Stop (⌘.)" : "Send (↵)")
        .accessibilityLabel(isWorking && !canSend ? "Stop" : "Send")
    }

    private func attachFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        guard panel.runModal() == .OK else { return }
        let mentions = panel.urls.map { "@" + $0.path.replacingOccurrences(of: " ", with: "\\ ") }.joined(separator: " ")
        draft += (draft.isEmpty || draft.hasSuffix(" ") ? "" : " ") + mentions + " "
    }

    private func startDictation() {
        NSApp.sendAction(Selector(("startDictation:")), to: nil, from: nil)
    }
}
