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

    private func binding(_ a: Axis) -> Binding<[Command]> { a == .horizontal ? $s.horizontalCommands : $s.verticalCommands }
    private func find(_ id: UUID?) -> (Axis, Int)? {
        guard let id = id else { return nil }
        if let i = s.horizontalCommands.firstIndex(where: { $0.id == id }) { return (.horizontal, i) }
        if let i = s.verticalCommands.firstIndex(where: { $0.id == id }) { return (.vertical, i) }
        return nil
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach([Axis.horizontal, .vertical], id: \.self) { axis in
                            SectionHeader(title: axis == .horizontal ? "Horizontal" : "Vertical", expanded: open[axis] ?? true,
                                          toggle: { withAnimation(.easeOut(duration: 0.15)) { open[axis] = !(open[axis] ?? true) } },
                                          addCommand: { add(axis, divider: false) }, addDivider: { add(axis, divider: true) })
                            if open[axis] ?? true {
                                ForEach(binding(axis).wrappedValue.filter { !$0.isHiddenFeature }) { cmd in
                                    if let idx = binding(axis).wrappedValue.firstIndex(where: { $0.id == cmd.id }) {
                                        CommandListRow(cmd: binding(axis)[idx], axis: axis, selected: selection == cmd.id,
                                                       select: { selection = cmd.id }, remove: { removing = (axis, cmd) })
                                    }
                                }
                            }
                        }
                    }.padding(.horizontal, 10).padding(.bottom, 12)
                }
            }
            .frame(width: 220).background(Theme.listBackground)
            Rectangle().fill(Theme.divider.opacity(0.5)).frame(width: 1)

            VStack(spacing: 0) {
                HStack {
                    if let (a, i) = find(selection), binding(a).wrappedValue[i].kind == .custom, renaming {
                        TextField("Command", text: binding(a)[i].name).textFieldStyle(.plain)
                            .font(.system(size: 15, weight: .semibold)).onSubmit { renaming = false }
                    } else {
                        Text(headerTitle).font(.system(size: 15, weight: .semibold))
                            .onTapGesture(count: 2) { if let (a, i) = find(selection), binding(a).wrappedValue[i].kind == .custom { renaming = true } }
                            .help("Rename")
                    }
                    Spacer()
                }
                .foregroundColor(Theme.welcomeText).padding(.leading, 22).frame(height: 40).background(Theme.toolbar)
                Rectangle().fill(Theme.divider.opacity(0.5)).frame(height: 1)
                Group {
                    if let (a, i) = find(selection) { CommandDetail(cmd: binding(a)[i], axis: a, all: binding(a).wrappedValue).id(selection) }
                    else { Color.clear }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.background)
            }
        }
        .onChange(of: selection) { renaming = false }
        .onAppear { if selection == nil { selection = s.horizontalCommands.first?.id } }
        .alert(removing?.1.kind == .divider ? "Delete this divider?" : "Remove Command",
               isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Remove", role: .destructive) {
                if let (a, c) = removing { binding(a).wrappedValue.removeAll { $0.id == c.id }; if selection == c.id { selection = nil } }
                removing = nil
            }
            Button("Cancel", role: .cancel) { removing = nil }
        } message: { Text(removing?.1.kind == .divider ? "You are about to permanently remove this divider." : "You are about to permanently remove this command.") }
    }

    private var headerTitle: String {
        guard let (a, i) = find(selection) else { return "" }
        return binding(a).wrappedValue[i].displayName
    }

    private func add(_ axis: Axis, divider: Bool) {
        let c = divider ? Command.divider() : Command(custom: "Command")
        binding(axis).wrappedValue.append(c)
        open[axis] = true; selection = c.id
    }
}

struct RemoveGlyph: View {
    let selected: Bool
    var body: some View {
        ZStack {
            Circle().fill(selected ? Color.white.opacity(0.85) : Color(white: 0.45)).frame(width: 16, height: 16)
            Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundColor(selected ? Theme.blue : Color(white: 0.2))
        }
    }
}

struct BlueToggle: View {
    @Binding var isOn: Bool
    var body: some View {
        Button { withAnimation(.easeOut(duration: 0.12)) { isOn.toggle() } } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(isOn ? toggleBlue : Theme.shortcutField).overlay(Capsule().strokeBorder(Theme.border, lineWidth: isOn ? 0 : 1))
                Circle().fill(Theme.control).frame(width: 11, height: 11).padding(.horizontal, 2.5)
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
