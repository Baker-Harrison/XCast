import SwiftUI
import XCastKit

let cellPitch: CGFloat = 13
let cellSize: CGFloat = 11
let targetBlue = Color(red: 0.2, green: 0.5, blue: 0.98)

struct CommandsView: View {
    @EnvironmentObject var s: Store
    @State private var selection: UUID?
    @State private var open: [Axis: Bool] = [.horizontal: true, .vertical: false]
    @State private var removing: (Axis, Command)?
    @State private var renaming = false

    private func binding(_ a: Axis) -> Binding<[Command]> { a == .horizontal ? $s.horizontalCommands : $s.verticalCommands }

    private func find(_ id: UUID?) -> (Axis, Command)? {
        guard let id else { return nil }
        for a in [Axis.horizontal, .vertical] { if let c = s.commands(a).first(where: { $0.id == id }) { return (a, c) } }
        return nil
    }

    private func commandBinding(axis: Axis, id: UUID) -> Binding<Command>? {
        guard let initial = s.commands(axis).first(where: { $0.id == id }) else { return nil }
        return Binding(get: { s.commands(axis).first { $0.id == id } ?? initial }, set: { updated in
            var list = s.commands(axis); guard let i = list.firstIndex(where: { $0.id == id }) else { return }
            list[i] = updated; binding(axis).wrappedValue = list
        })
    }

    var body: some View {
        let selected = find(selection)
        HStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach([Axis.horizontal, .vertical], id: \.self) { axis in
                        SectionHeader(title: axis == .horizontal ? "Horizontal" : "Vertical", expanded: open[axis] ?? true,
                                      toggle: { withAnimation(.easeOut(duration: 0.15)) { open[axis] = !(open[axis] ?? true) } },
                                      addCommand: { add(axis, divider: false) }, addDivider: { add(axis, divider: true) })
                        if open[axis] ?? true {
                            ForEach(s.commands(axis).filter { !$0.isHiddenFeature }) { cmd in
                                if let b = commandBinding(axis: axis, id: cmd.id) {
                                    CommandListRow(cmd: b, axis: axis, selected: selection == cmd.id,
                                                   select: { selection = cmd.id }, remove: { removing = (axis, cmd) })
                                }
                            }
                        }
                    }
                }.padding(.horizontal, 10).padding(.bottom, 12)
            }
            .frame(width: 210).background(Color(nsColor: .controlBackgroundColor).opacity(0.45))

            Divider()

            VStack(spacing: 0) {
                HStack {
                    if let (a, cmd) = selected, cmd.kind == .custom, renaming, let b = commandBinding(axis: a, id: cmd.id) {
                        TextField("Command", text: b.name).textFieldStyle(.roundedBorder)
                            .font(.system(size: 14, weight: .semibold)).frame(maxWidth: 240).onSubmit { renaming = false }
                    } else {
                        Text(selected?.1.displayName ?? "").font(.system(size: 14, weight: .semibold)).foregroundStyle(.primary)
                            .onTapGesture(count: 2) { if selected?.1.kind == .custom { renaming = true } }
                            .help("Double-click to rename custom command")
                    }
                    Spacer()
                }.padding(.horizontal, 18).frame(height: 38)
                Divider()
                Group {
                    if let (a, cmd) = selected, let b = commandBinding(axis: a, id: cmd.id) {
                        CommandDetail(cmd: b, axis: a, all: s.commands(a)).id(cmd.id)
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "rectangle.split.2x2").font(.system(size: 28)).foregroundStyle(.tertiary)
                            Text("Select a command to customize its layout and shortcut.").foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onChange(of: selection) { _, _ in renaming = false }
        .onAppear { if selection == nil { selection = s.horizontalCommands.first?.id } }
        .alert(removing?.1.kind == .divider ? "Delete this divider?" : "Remove Command",
               isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Remove", role: .destructive) {
                if let (a, c) = removing {
                    var list = s.commands(a); let idx = list.firstIndex { $0.id == c.id }
                    list.removeAll { $0.id == c.id }; binding(a).wrappedValue = list
                    if selection == c.id {
                        selection = idx.flatMap { list.isEmpty ? nil : list[min($0, list.count - 1)].id }
                            ?? s.horizontalCommands.first?.id ?? s.verticalCommands.first?.id
                    }
                }
                removing = nil
            }
            Button("Cancel", role: .cancel) { removing = nil }
        } message: { Text("You are about to permanently remove this \(removing?.1.kind == .divider ? "divider" : "command").") }
    }

    private func add(_ axis: Axis, divider: Bool) {
        let c = divider ? Command.divider() : Command(custom: "Command")
        binding(axis).wrappedValue.append(c); open[axis] = true; selection = c.id
    }
}

struct RemoveGlyph: View {
    let selected: Bool
    var body: some View {
        ZStack {
            Circle().fill(selected ? Color.white.opacity(0.85) : Color.secondary.opacity(0.25)).frame(width: 16, height: 16)
            Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundColor(selected ? .accentColor : .secondary)
        }
    }
}

func reduced(_ n: Int, _ d: Int) -> String {
    func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
    let g = max(gcd(n, d), 1), (a, b) = (n / g, d / g)
    switch (a, b) {
    case (1, 2): return "½"; case (1, 3): return "⅓"; case (2, 3): return "⅔"; case (1, 4): return "¼"; case (3, 4): return "¾"
    default:
        let sup = Array("⁰¹²³⁴⁵⁶⁷⁸⁹"), sub = Array("₀₁₂₃₄₅₆₇₈₉")
        return "\(String("\(a)".compactMap { $0.wholeNumberValue.map { sup[$0] } }))⁄\(String("\(b)".compactMap { $0.wholeNumberValue.map { sub[$0] } }))"
    }
}

struct FractionBadge: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium)).foregroundColor(.white)
            .frame(minWidth: 16, minHeight: 16).padding(.horizontal, 2).background(RoundedRectangle(cornerRadius: 5).fill(targetBlue))
    }
}
