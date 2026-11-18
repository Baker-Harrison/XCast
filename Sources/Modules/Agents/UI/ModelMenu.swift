import SwiftUI

struct ModelMenu: View {
    @Binding var options: LaunchOptions
    let catalog: AgentModelCatalog
    @State private var showsMore = false

    private var selected: AgentModel { catalog.model(for: options.model) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("Model")
            VStack(spacing: 1) {
                ForEach(Array(catalog.featured.enumerated()), id: \.element.id) { index, model in
                    modelRow(model, shortcut: index < 4 ? index + 1 : nil)
                }
                if showsMore {
                    ForEach(catalog.others) { model in modelRow(model, shortcut: nil, compact: true) }
                }
                if !catalog.others.isEmpty {
                    Button { withAnimation(.easeOut(duration: 0.15)) { showsMore.toggle() } } label: {
                        HStack {
                            Text(showsMore ? "Fewer models" : "More models")
                            Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                                .rotationEffect(.degrees(showsMore ? 180 : 0))
                            Spacer()
                        }
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 6)
            divider
            sectionTitle("Reasoning")
            EffortScale(effort: $options.effort, supported: selected.efforts)
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
            divider
            VStack(spacing: 2) {
                toggleRow("Fast mode", detail: selected.supportsFast ? "Quicker replies on \(selected.displayName)" : "Not available on \(selected.displayName)",
                          symbol: "bolt.fill", tint: .yellow,
                          isOn: Binding(get: { options.speed == .fast }, set: { options.speed = $0 ? .fast : .standard }))
                    .disabled(!selected.supportsFast)
                toggleRow("Ultracode", detail: "Multi-agent workflows", symbol: "point.3.connected.trianglepath.dotted",
                          tint: AgentTheme.accent, isOn: $options.ultracode)
            }
            .padding(.horizontal, 6)
            divider
            HStack {
                Label("Permissions", systemImage: options.permissionMode.symbol).font(.system(size: 12.5))
                Spacer()
                Picker("", selection: $options.permissionMode) {
                    ForEach(AgentPermissionMode.allCases) { mode in Text(mode.title).tag(mode) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            Text(options.permissionMode.explanation)
                .font(.system(size: 11)).foregroundStyle(.tertiary)
                .padding(.horizontal, 14).padding(.bottom, 12)
        }
        .frame(width: 310)
        .padding(.top, 6)
    }

    private var divider: some View { Divider().padding(.vertical, 6).padding(.horizontal, 12) }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold)).tracking(0.5)
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 4)
    }

    private func modelRow(_ model: AgentModel, shortcut: Int?, compact: Bool = false) -> some View {
        let isSelected = model.value == options.model
        return Button { select(model) } label: {
            HStack(spacing: 10) {
                ClaudeMark(size: compact ? 12 : 15).opacity(compact ? 0.6 : 1)
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.displayName).font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    if !compact { Text(model.summary).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 6)
                if isSelected {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(AgentTheme.accent)
                } else if let shortcut {
                    Text("⌘\(shortcut)").font(.system(size: 10.5)).foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, compact ? 5 : 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isSelected ? AgentTheme.accent.opacity(0.14) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(shortcut.map { KeyEquivalent(Character("\($0)")) } ?? KeyEquivalent("0"),
                          modifiers: shortcut == nil ? [.command, .control, .option, .shift] : .command)
    }

    private func toggleRow(_ title: String, detail: String, symbol: String, tint: Color, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(tint).frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12.5))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: isOn).toggleStyle(.switch).controlSize(.mini).labelsHidden()
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
    }

    private func select(_ model: AgentModel) {
        options.model = model.value
        if !model.supportsFast { options.speed = .standard }
        if !model.efforts.isEmpty, !model.efforts.contains(options.effort) {
            let order = ReasoningEffort.allCases
            let current = order.firstIndex(of: options.effort) ?? 0
            options.effort = model.efforts.last { (order.firstIndex(of: $0) ?? 0) <= current } ?? model.efforts.first ?? options.effort
        }
    }
}

struct EffortScale: View {
    @Binding var effort: ReasoningEffort
    let supported: [ReasoningEffort]

    var body: some View {
        let levels = ReasoningEffort.allCases
        let selectedIndex = levels.firstIndex(of: effort) ?? 0
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                ForEach(Array(levels.enumerated()), id: \.element) { index, level in
                    let available = supported.isEmpty || supported.contains(level)
                    Button { effort = level } label: {
                        Capsule()
                            .fill(index <= selectedIndex ? AgentTheme.accent.opacity(0.35 + 0.65 * Double(index + 1) / Double(levels.count)) : AgentTheme.subtle)
                            .frame(height: 6)
                            .contentShape(Rectangle().inset(by: -6))
                    }
                    .buttonStyle(.plain)
                    .disabled(!available)
                    .opacity(available ? 1 : 0.35)
                    .help(level.title)
                    .accessibilityLabel("Reasoning \(level.title)")
                }
            }
            HStack {
                Text(effort.title).font(.system(size: 12.5, weight: .medium))
                Spacer()
                Text(Self.caption(effort)).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }

    static func caption(_ effort: ReasoningEffort) -> String {
        switch effort {
        case .low: "Fastest, lightest thinking"
        case .medium: "Balanced"
        case .high: "Thinks things through"
        case .xhigh: "Deep thinking"
        case .max: "Thinks as long as it needs"
        }
    }
}
