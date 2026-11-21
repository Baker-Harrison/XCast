import SwiftUI
import XCastKit

let cellPitch: CGFloat = 13

let cellSize: CGFloat = 11

let targetBlue = Color(red: 0.2, green: 0.5, blue: 0.98)

private let toggleBlue = Color(red: 0.2, green: 0.37, blue: 0.84)

struct CommandsView: View {
    @EnvironmentObject var s: Store
    @State private var selection: UUID?
    @State private var open: [Axis: Bool] = [.horizontal: true, .vertical: false]
    @State private var removing: (Axis, Command)?
    @State private var renaming = false

    private func commands(for a: Axis) -> [Command] { a == .horizontal ? s.horizontalCommands : s.verticalCommands }
    private func binding(_ a: Axis) -> Binding<[Command]> { a == .horizontal ? $s.horizontalCommands : $s.verticalCommands }

    private func find(_ id: UUID?) -> (Axis, Command)? {
        guard let id else { return nil }
        if let cmd = s.horizontalCommands.first(where: { $0.id == id }) { return (.horizontal, cmd) }
        if let cmd = s.verticalCommands.first(where: { $0.id == id }) { return (.vertical, cmd) }
        return nil
    }

    private func commandBinding(axis: Axis, id: UUID) -> Binding<Command>? {
        guard let initial = commands(for: axis).first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { commands(for: axis).first(where: { $0.id == id }) ?? initial },
            set: { updated in
                var list = commands(for: axis)
                guard let index = list.firstIndex(where: { $0.id == id }) else { return }
                list[index] = updated
                binding(axis).wrappedValue = list
            }
        )
    }

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach([Axis.horizontal, .vertical], id: \.self) { axis in
                        SectionHeader(title: axis == .horizontal ? "Horizontal" : "Vertical", expanded: open[axis] ?? true,
                                      toggle: { withAnimation(.easeOut(duration: 0.15)) { open[axis] = !(open[axis] ?? true) } },
                                      addCommand: { add(axis, divider: false) }, addDivider: { add(axis, divider: true) })
                        if open[axis] ?? true {
                            ForEach(commands(for: axis).filter { !$0.isHiddenFeature }) { cmd in
                                if let cmdBinding = commandBinding(axis: axis, id: cmd.id) {
                                    CommandListRow(cmd: cmdBinding, axis: axis, selected: selection == cmd.id,
                                                   select: { selection = cmd.id }, remove: { removing = (axis, cmd) })
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }
            .frame(width: 210)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.45))

            Divider()

            VStack(spacing: 0) {
                HStack {
                    if let (a, cmd) = find(selection), cmd.kind == .custom, renaming,
                       let cmdBinding = commandBinding(axis: a, id: cmd.id) {
                        TextField("Command", text: cmdBinding.name)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: 240)
                            .onSubmit { renaming = false }
                    } else {
                        Text(headerTitle)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.primary)
                            .onTapGesture(count: 2) {
                                if let (_, cmd) = find(selection), cmd.kind == .custom { renaming = true }
                            }
                            .help("Double-click to rename custom command")
                    }
                    Spacer()
                }
                .padding(.horizontal, 18)
                .frame(height: 38)
                Divider()
                Group {
                    if let (a, cmd) = find(selection), let cmdBinding = commandBinding(axis: a, id: cmd.id) {
                        CommandDetail(cmd: cmdBinding, axis: a, all: commands(for: a))
                            .id(cmd.id)
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "rectangle.split.2x2")
                                .font(.system(size: 28))
                                .foregroundStyle(.tertiary)
                            Text("Select a command to customize its layout and shortcut.")
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onChange(of: selection) { _, _ in renaming = false }
        .onAppear { if selection == nil { selection = s.horizontalCommands.first?.id } }
        .alert(removing?.1.kind == .divider ? "Delete this divider?" : "Remove Command",
               isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Remove", role: .destructive) {
                if let (a, c) = removing {
                    var list = commands(for: a)
                    let idx = list.firstIndex(where: { $0.id == c.id })
                    list.removeAll { $0.id == c.id }
                    binding(a).wrappedValue = list
                    if selection == c.id {
                        if let idx, !list.isEmpty {
                            selection = list[min(idx, list.count - 1)].id
                        } else {
                            selection = s.horizontalCommands.first?.id ?? s.verticalCommands.first?.id
                        }
                    }
                }
                removing = nil
            }
            Button("Cancel", role: .cancel) { removing = nil }
        } message: { Text(removing?.1.kind == .divider ? "You are about to permanently remove this divider." : "You are about to permanently remove this command.") }
    }

    private var headerTitle: String {
        guard let (_, cmd) = find(selection) else { return "" }
        return cmd.displayName
    }

    private func add(_ axis: Axis, divider: Bool) {
        let c = divider ? Command.divider() : Command(custom: "Command")
        binding(axis).wrappedValue.append(c)
        open[axis] = true
        selection = c.id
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

struct BlueToggle: View {
    @Binding var isOn: Bool
    var body: some View {
        Button { withAnimation(.easeOut(duration: 0.12)) { isOn.toggle() } } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(isOn ? toggleBlue : Color.secondary.opacity(0.25))
                Circle().fill(Color.white).frame(width: 11, height: 11).padding(.horizontal, 2.5)
            }.frame(width: 26, height: 15)
        }.buttonStyle(.plain)
    }
}

func reduced(_ n: Int, _ d: Int) -> String {
    func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
    let g = max(gcd(n, d), 1)
    let (a, b) = (n / g, d / g)
    let sup = ["0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹"]
    let sub = ["0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉"]
    if a == 1 && b == 2 { return "½" }; if a == 1 && b == 3 { return "⅓" }; if a == 2 && b == 3 { return "⅔" }
    if a == 1 && b == 4 { return "¼" }; if a == 3 && b == 4 { return "¾" }
    return String("\(a)").map { sup[String($0)] ?? "" }.joined() + "⁄" + String("\(b)").map { sub[String($0)] ?? "" }.joined()
}

struct FractionBadge: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium)).foregroundColor(.white)
            .frame(minWidth: 16, minHeight: 16).padding(.horizontal, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(targetBlue))
    }
}
