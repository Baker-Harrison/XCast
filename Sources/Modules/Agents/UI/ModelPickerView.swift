import SwiftUI

struct ModelPickerView: View {
    @Binding var options: LaunchOptions
    let catalog: AgentModelCatalog
    @ObservedObject var preferences: AgentPreferences

    enum Rail { case favorites, claude }

    @State private var rail: Rail = .claude
    @State private var search = ""
    @State private var showsMore = false
    @FocusState private var searchFocused: Bool

    private var selectedModel: AgentModel { catalog.model(for: options.model) }

    private var listed: [AgentModel] {
        if !search.isEmpty { return catalog.matching(search) }
        switch rail {
        case .favorites: return preferences.favoriteModels.map { catalog.model(for: $0) }
        case .claude: return showsMore ? catalog.featured + catalog.others : catalog.featured
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                railView
                Divider()
                modelColumn
                Divider()
                reasoningColumn
            }
            Divider()
            footer
        }
        .frame(width: 560, height: 390)
        .onAppear { searchFocused = true }
    }

    private var railView: some View {
        VStack(spacing: 14) {
            railButton(.favorites, help: "Favorites") {
                Image(systemName: "star.fill").font(.system(size: 17))
            }
            railButton(.claude, help: "Claude") { ClaudeMark(size: 22) }
            Spacer()
        }
        .padding(.top, 14)
        .frame(width: 54)
    }

    private func railButton<Label: View>(_ target: Rail, help: String, @ViewBuilder label: () -> Label) -> some View {
        Button { rail = target; search = "" } label: {
            label().frame(width: 36, height: 36).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            if rail == target {
                Capsule().fill(AgentTheme.accent).frame(width: 3, height: 22).offset(x: 9)
            }
        }
        .help(help)
    }

    private var modelColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search models...", text: $search)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($searchFocused)
                    .onSubmit { pickFirstMatch() }
            }
            .padding(.vertical, 10)
            .overlay(alignment: .bottom) { Rectangle().fill(AgentTheme.accent.opacity(searchFocused ? 0.9 : 0.3)).frame(height: 1) }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(listed.enumerated()), id: \.element.id) { index, model in
                        modelRow(model, index: index)
                    }
                    if listed.isEmpty { emptyState }
                    if search.isEmpty && rail == .claude && !catalog.others.isEmpty {
                        Button(showsMore ? "Show less" : "Show more") { showsMore.toggle() }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 8)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var emptyState: some View {
        if !search.isEmpty {
            Button { select(search.trimmingCharacters(in: .whitespaces)) } label: {
                Label("Use model “\(search)”", systemImage: "plus.circle").padding(10)
            }
            .buttonStyle(.plain)
        } else if rail == .favorites {
            Text("Star a model to keep it here.")
                .foregroundStyle(.secondary)
                .padding(12)
        }
    }

    private func modelRow(_ model: AgentModel, index: Int) -> some View {
        let isSelected = model.value == options.model
        let isFavorite = preferences.favoriteModels.contains(model.value)
        return Button { select(model.value) } label: {
            HStack(spacing: 10) {
                ClaudeMark(size: 17)
                Text(model.menuTitle).font(.system(size: 14))
                if isSelected { Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)) }
                Spacer()
                Button { preferences.toggleFavorite(model.value) } label: {
                    Image(systemName: isFavorite ? "star.fill" : "star").font(.system(size: 11))
                        .foregroundStyle(isFavorite ? .yellow : .secondary)
                }
                .buttonStyle(.plain)
                .help(isFavorite ? "Remove from favorites" : "Add to favorites")
                if index < 9 {
                    Text("⌘\(index + 1)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5).fill(AgentTheme.subtle))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 7).fill(isSelected ? AgentTheme.subtle : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(index < 9 ? KeyEquivalent(Character("\(index + 1)")) : KeyEquivalent("0"), modifiers: index < 9 ? .command : [.command, .option, .control])
        .help(model.summary)
    }

    private var reasoningColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Reasoning").foregroundStyle(.secondary)
                Spacer()
                Text(selectedModel.displayName).foregroundStyle(.secondary).lineLimit(1)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            Divider().padding(.horizontal, 12)
            if selectedModel.efforts.isEmpty && catalog.models.contains(where: { $0.value == selectedModel.value }) {
                Text("This model has no reasoning levels.")
                    .font(.system(size: 12)).foregroundStyle(.secondary).padding(16)
            } else {
                VStack(spacing: 2) {
                    ForEach(ReasoningEffort.allCases) { effort in effortRow(effort) }
                }
                .padding(.horizontal, 6)
                .padding(.top, 8)
            }
            Spacer()
        }
        .frame(width: 190)
    }

    private func effortRow(_ effort: ReasoningEffort) -> some View {
        let supported = selectedModel.efforts.isEmpty || selectedModel.efforts.contains(effort)
        return Button { options.effort = effort } label: {
            HStack {
                Text(effort.title).font(.system(size: 14))
                Spacer()
                if options.effort == effort { Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)) }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!supported)
        .opacity(supported ? 1 : 0.4)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                speedButton(.standard, title: "Standard", symbol: nil)
                speedButton(.fast, title: "Fast", symbol: "bolt.fill")
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 9).fill(AgentTheme.subtle))
            Button { options.ultracode.toggle() } label: {
                Label("Ultracode", systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 13))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 9).fill(options.ultracode ? AgentTheme.accent.opacity(0.25) : AgentTheme.subtle))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(options.ultracode ? AgentTheme.accent : .clear))
            }
            .buttonStyle(.plain)
            .help("Standing multi-agent workflows for every task")
            .accessibilityAddTraits(options.ultracode ? .isSelected : [])
            Spacer()
            Menu {
                ForEach(AgentPermissionMode.allCases) { mode in
                    Button { options.permissionMode = mode } label: {
                        Label("\(mode.title) — \(mode.explanation)", systemImage: mode.symbol)
                    }
                }
            } label: {
                Label(options.permissionMode.title, systemImage: options.permissionMode.symbol).font(.system(size: 13))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(options.permissionMode.explanation)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func speedButton(_ speed: AgentSpeed, title: String, symbol: String?) -> some View {
        let available = speed == .standard || selectedModel.supportsFast
        return Button { options.speed = speed } label: {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(options.speed == speed ? AgentTheme.surface : .clear))
        }
        .buttonStyle(.plain)
        .disabled(!available)
        .opacity(available ? 1 : 0.4)
        .help(available ? title : "\(selectedModel.displayName) has no fast mode")
    }

    private func pickFirstMatch() {
        if let first = listed.first { select(first.value) } else if !search.isEmpty { select(search) }
    }

    private func select(_ value: String) {
        options.model = value
        let model = catalog.model(for: value)
        if !model.supportsFast { options.speed = .standard }
        if !model.efforts.isEmpty, !model.efforts.contains(options.effort) {
            let order = ReasoningEffort.allCases
            let current = order.firstIndex(of: options.effort) ?? 0
            options.effort = model.efforts.last { (order.firstIndex(of: $0) ?? 0) <= current } ?? model.efforts.first ?? options.effort
        }
    }
}
