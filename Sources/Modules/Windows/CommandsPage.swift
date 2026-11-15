import SwiftUI
import XCastKit

// Commands page: master list on the left, detail cards on the right.

private let cellPitch: CGFloat = 13
private let cellSize: CGFloat = 11
private let targetBlue = Color(red: 0.2, green: 0.5, blue: 0.98)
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
            // Left column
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

            // Right column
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

struct SectionHeader: View {
    let title: String, expanded: Bool
    let toggle: () -> Void, addCommand: () -> Void, addDivider: () -> Void
    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 15, weight: .semibold))
            Spacer()
            Button(action: toggle) {
                Image(systemName: expanded ? "chevron.down.circle.fill" : "chevron.right.circle.fill").font(.system(size: 19))
                    .symbolRenderingMode(.palette).foregroundStyle(Color(white: 0.16), Theme.control)
            }.buttonStyle(.plain).help(expanded ? "Collapse" : "Expand")
            Menu {
                Button("Command", action: addCommand)
                Button("Divider", action: addDivider)
            } label: { Image(systemName: "plus.circle.fill").font(.system(size: 19)).symbolRenderingMode(.palette).foregroundStyle(Color(white: 0.16), Theme.control) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Add")
        }
        .padding(.horizontal, 9).frame(height: 40)
    }
}

// MARK: - List rows

struct CommandListRow: View {
    @Binding var cmd: Command
    let axis: Axis
    let selected: Bool
    let select: () -> Void
    let remove: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 0) {
            MiniIcon(cmd: cmd, axis: axis, selected: selected).frame(width: 25, height: 15).padding(.leading, 10)
            if cmd.kind != .divider { Text(cmd.name).font(.system(size: 13)).foregroundColor(selected ? .white : .primary).padding(.leading, 10) }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                if hover || !cmd.inGreenButtonMenu { glyph(.green, $cmd.inGreenButtonMenu, shown: true) }
                if hover || !cmd.inMenuBar { glyph(.menuBar, $cmd.inMenuBar, shown: true) }
                if hover {
                    Button(action: remove) { RemoveGlyph(selected: selected) }.buttonStyle(.plain)
                        .disabled(cmd.kind == .special).opacity(cmd.kind == .special ? 0.35 : 1)
                        .help(cmd.kind == .special ? "Can’t be removed" : "Remove")
                }
            }.padding(.trailing, 8)
        }
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Theme.blue : (hover ? Theme.listItemHover : .clear)))
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .onHover { hover = $0 }
    }

    private func glyph(_ kind: VisGlyph.Kind, _ on: Binding<Bool>, shown: Bool) -> some View {
        Button { on.wrappedValue.toggle() } label: { VisGlyph(kind: kind, on: on.wrappedValue, selected: selected) }
            .buttonStyle(.plain)
            .help(kind == .green ? (on.wrappedValue ? "Visible in green button menu" : "Not visible in green button menu")
                                 : (on.wrappedValue ? "Visible in menu bar" : "Not visible in menu bar"))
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

/// The small rounded-square glyphs shown on a row: green-button menu (window dot) and menu bar (lines).
struct VisGlyph: View {
    enum Kind { case green, menuBar }
    let kind: Kind, on: Bool, selected: Bool
    @State private var over = false
    var body: some View {
        // Light grey while the row is hovered; the glyph itself lights up (green / blue) under the pointer.
        let tint: Color = selected ? .white : (on ? (over ? (kind == .green ? Theme.green : Theme.blue) : Color(white: 0.72)) : (over ? Theme.blue : Color(white: 0.45)))
        ZStack {
            RoundedRectangle(cornerRadius: 4.5).fill(tint.opacity(selected && !on ? 0.5 : 1)).frame(width: 16, height: 16)
            Canvas { ctx, size in
                let c = selected ? Theme.blue : Color(white: 0.15)
                if kind == .green {
                    ctx.fill(Path(ellipseIn: CGRect(x: 3.5, y: 3.5, width: 4, height: 4)), with: .color(c))
                } else {
                    for y in [4.0, 7.5, 11.0] { ctx.fill(Path(roundedRect: CGRect(x: 3.5, y: y, width: 9, height: 1.6), cornerRadius: 0.8), with: .color(c)) }
                }
                if !on { var p = Path(); p.move(to: CGPoint(x: 1, y: 15)); p.addLine(to: CGPoint(x: 15, y: 1)); ctx.stroke(p, with: .color(tint), lineWidth: 2) }
            }.frame(width: 16, height: 16)
        }
        .onHover { over = $0 }
    }
}

struct MiniIcon: View {
    let cmd: Command, axis: Axis, selected: Bool
    var body: some View {
        let (cols, rows) = Grid.size(axis)
        let fg: Color = selected ? .white : targetBlue
        let bg: Color = selected ? Color.white.opacity(0.35) : Color(red: 0.21, green: 0.3, blue: 0.5)
        let w: CGFloat = axis == .horizontal ? 25 : 15, h: CGFloat = axis == .horizontal ? 15 : 25
        Group {
            if cmd.kind == .divider {
                Capsule().fill(selected ? Color.white : Color(white: 0.42)).frame(width: 25, height: 4)
            } else if cmd.kind == .special {
                ZStack {
                    RoundedRectangle(cornerRadius: 3).fill(bg)
                    Image(systemName: Self.symbol(cmd.special)).font(.system(size: 12, weight: .bold)).foregroundColor(fg)
                }.frame(width: w, height: h)
            } else {
                Canvas { ctx, size in
                    ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 3), with: .color(bg))
                    let cw = size.width / CGFloat(cols), rh = size.height / CGFloat(rows)
                    for g in cmd.target {
                        ctx.fill(Path(roundedRect: CGRect(x: CGFloat(g.x) * cw, y: CGFloat(g.y) * rh, width: CGFloat(g.w) * cw, height: CGFloat(g.h) * rh).insetBy(dx: 0.3, dy: 0.3), cornerRadius: 2), with: .color(fg))
                    }
                }.frame(width: w, height: h)
            }
        }
    }
    static func symbol(_ s: SpecialType?) -> String {
        switch s {
        case .nextDisplay: return "arrowshape.right.fill"
        case .previousDisplay: return "arrowshape.left.fill"
        case .center: return "arrow.down.right.and.arrow.up.left"
        case .restore: return "arrow.uturn.backward"
        case .stayOnTop: return "pin.fill"
        case .none: return "circle"
        }
    }
}

// MARK: - Detail

struct DetailCard<Content: View>: View {
    let title: String
    var toggle: Binding<Bool>? = nil
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(title).font(.system(size: 13))
                Spacer()
                if let t = toggle { BlueToggle(isOn: t) }
            }
            content
        }
        .padding(.horizontal, 14).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border, lineWidth: 1))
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

struct CommandDetail: View {
    @Binding var cmd: Command
    let axis: Axis
    let all: [Command]

    var body: some View {
        ScrollView {
            VStack(spacing: 19) {
                if cmd.kind == .custom {
                    DetailCard(title: "Intended window size and position") {
                        TargetGrid(segments: $cmd.target, axis: axis).frame(maxWidth: .infinity)
                    }
                }
                if cmd.kind != .divider {
                    DetailCard(title: "Keyboard shortcut", toggle: Binding(get: { cmd.shortcutEnabled && cmd.shortcut != nil },
                                                                           set: { cmd.shortcutEnabled = $0 && cmd.shortcut != nil })) {
                        ShortcutPill(shortcut: $cmd.shortcut, enabled: $cmd.shortcutEnabled, cmdID: cmd.id)
                    }
                }
                if cmd.kind == .custom {
                    DetailCard(title: "Activation area for dragging", toggle: Binding(get: { cmd.activationOff != true }, set: { cmd.activationOff = $0 ? nil : true })) {
                        ActivationGrid(segments: $cmd.activation, axis: axis, others: all.filter { $0.id != cmd.id }.flatMap { $0.activation }, dimmed: cmd.activationOff == true)
                            .frame(maxWidth: .infinity)
                    }
                }
                if cmd.kind != .custom || true {
                    DetailCard(title: "Visible in green button menu", toggle: $cmd.inGreenButtonMenu) { EmptyView() }.padding(.vertical, -6)
                    DetailCard(title: "Visible in menu bar", toggle: $cmd.inMenuBar) { EmptyView() }.padding(.vertical, -6)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 18)
        }
    }
}

// MARK: - Grids

private func reduced(_ n: Int, _ d: Int) -> String {
    func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
    let g = max(gcd(n, d), 1)
    let (a, b) = (n / g, d / g)
    let sup = ["0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹"]
    let sub = ["0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉"]
    if a == 1 && b == 2 { return "½" }; if a == 1 && b == 3 { return "⅓" }; if a == 2 && b == 3 { return "⅔" }
    if a == 1 && b == 4 { return "¼" }; if a == 3 && b == 4 { return "¾" }
    return String("\(a)").map { sup[String($0)] ?? "" }.joined() + "⁄" + String("\(b)").map { sub[String($0)] ?? "" }.joined()
}

/// Drag a rectangle over the grid to define the intended window frame; fractions of width/height are labelled.
struct TargetGrid: View {
    @Binding var segments: [GridRect]
    let axis: Axis
    @State private var anchor: (Int, Int)?

    var body: some View {
        let (cols, rows) = Grid.size(axis)
        let w = CGFloat(cols) * cellPitch, h = CGFloat(rows) * cellPitch
        let box = bounds()
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                for r in 0..<rows { for c in 0..<cols {
                    let on = box.map { c >= $0.x && c < $0.x + $0.w && r >= $0.y && r < $0.y + $0.h } ?? false
                    ctx.fill(Path(roundedRect: CGRect(x: CGFloat(c) * cellPitch, y: CGFloat(r) * cellPitch, width: cellSize, height: cellSize), cornerRadius: 3),
                             with: .color(on ? targetBlue : Color(white: on ? 0.3 : 0.235)))
                } }
            }
            .frame(width: w, height: h)
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let c = min(max(Int(v.location.x / cellPitch), 0), cols - 1), r = min(max(Int(v.location.y / cellPitch), 0), rows - 1)
                if anchor == nil { anchor = (min(max(Int(v.startLocation.x / cellPitch), 0), cols - 1), min(max(Int(v.startLocation.y / cellPitch), 0), rows - 1)) }
                let a = anchor!
                segments = [GridRect(min(a.0, c), min(a.1, r), abs(a.0 - c) + 1, abs(a.1 - r) + 1)]
            }.onEnded { _ in anchor = nil })
            if let b = box {
                FractionBadge(text: reduced(b.w, cols)).position(x: (CGFloat(b.x) + CGFloat(b.w) / 2) * cellPitch, y: -15)
                FractionBadge(text: reduced(b.h, rows)).position(x: -15, y: (CGFloat(b.y) + CGFloat(b.h) / 2) * cellPitch)
            }
        }
        .frame(width: w, height: h).padding(.top, 30).padding(.bottom, 28)
    }

    private func bounds() -> GridRect? {
        guard let f = segments.first else { return nil }
        var r = f
        for s in segments.dropFirst() {
            let x0 = min(r.x, s.x), y0 = min(r.y, s.y), x1 = max(r.x + r.w, s.x + s.w), y1 = max(r.y + r.h, s.y + s.h)
            r = GridRect(x0, y0, x1 - x0, y1 - y0)
        }
        return r
    }
}

struct FractionBadge: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium)).foregroundColor(.white)
            .frame(minWidth: 16, minHeight: 16).padding(.horizontal, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(targetBlue))
    }
}

/// Dotted grid of drag activation cells; other commands' areas show as grey capsules, this command's as blue.
struct ActivationGrid: View {
    @Binding var segments: [GridRect]
    let axis: Axis
    let others: [GridRect]
    let dimmed: Bool
    @State private var painting: Bool?

    var body: some View {
        let (cols, rows) = Grid.size(axis)
        let mine = GridEditor.cells(segments), theirs = GridEditor.cells(others)
        Canvas { ctx, _ in
            func capsule(_ g: GridRect, _ color: Color) {
                let r = CGRect(x: CGFloat(g.x) * cellPitch - 1, y: CGFloat(g.y) * cellPitch - 1, width: CGFloat(g.w) * cellPitch - 2 + 2, height: CGFloat(g.h) * cellPitch - 2 + 2)
                ctx.fill(Path(roundedRect: r, cornerRadius: 8), with: .color(color))
            }
            for g in others { capsule(g, Color(white: 0.278)) }
            for g in segments { capsule(g, dimmed ? Color(white: 0.35) : targetBlue) }
            for r in 0..<rows { for c in 0..<cols {
                let k = GridEditor.key(c, r)
                let dark = mine.contains(k) && !dimmed
                ctx.fill(Path(ellipseIn: CGRect(x: CGFloat(c) * cellPitch + cellSize / 2 - 1.5, y: CGFloat(r) * cellPitch + cellSize / 2 - 1.5, width: 3, height: 3)),
                         with: .color(dark ? Color(white: 0.12) : (theirs.contains(k) ? Color(white: 0.55) : Theme.areaDot)))
            } }
        }
        .frame(width: CGFloat(cols) * cellPitch, height: CGFloat(rows) * cellPitch)
        .padding(10).padding(.top, 12).padding(.bottom, 17)
        .opacity(dimmed ? 0.6 : 1)
        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
            guard !dimmed else { return }
            let c = Int((v.location.x - 10) / cellPitch), r = Int((v.location.y - 22) / cellPitch)
            guard c >= 0, r >= 0, c < cols, r < rows, !theirs.contains(GridEditor.key(c, r)) else { return }
            var on = mine
            let k = GridEditor.key(c, r)
            if painting == nil { painting = !on.contains(k) }
            if painting! { on.insert(k) } else { on.remove(k) }
            segments = GridEditor.segments(from: on, cols: cols, rows: rows)
        }.onEnded { _ in painting = nil })
    }
}

// MARK: - Shortcut pill

struct ShortcutPill: View {
    @Binding var shortcut: Shortcut?
    @Binding var enabled: Bool
    let cmdID: UUID
    @EnvironmentObject var s: Store
    @EnvironmentObject var hotKeys: HotKeyCenter
    @State private var recording = false
    @State private var taken = false
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: { recording ? stop() : start() }) {
                Text(label).font(.system(size: 14)).foregroundColor(taken ? Theme.red : (recording ? .primary : (enabled ? .primary : .secondary)))
                    .frame(maxWidth: .infinity).frame(height: 26)
                    .background(Capsule().fill(Theme.shortcutField))
                    .overlay(Capsule().strokeBorder(recording ? Theme.blue : Theme.border, lineWidth: recording ? 1.5 : 1))
            }.buttonStyle(.plain).onDisappear { stop() }
            if enabled, let sc = shortcut, hotKeys.unavailable.contains(sc) {
                Text("Another app is using this shortcut, so it won’t work until you change it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var label: String {
        if recording { return "Type a shortcut (⎋ cancels, ⌫ clears)" }
        if taken { return "This combination is taken" }
        if let sc = shortcut, enabled { return sc.pillText }
        return "Click to set shortcut"
    }

    private func start() {
        recording = true; taken = false
        s.recordingShortcut = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let keyCode = e.keyCode
            let flags = e.modifierFlags
            MainActor.assumeIsolated { handle(keyCode: keyCode, flags: flags) }
            return nil
        }
    }

    private func handle(keyCode: UInt16, flags: NSEvent.ModifierFlags) {
        if keyCode == 53 { stop(); return }
        if keyCode == 51 && flags.intersection([.command, .control, .option, .shift]).isEmpty { shortcut = nil; enabled = false; stop(); return }
        let mods = HotKeyCombo.carbonModifiers(from: flags)
        guard mods != 0 else { NSSound.beep(); return }
        let new = Shortcut(keyCode: UInt32(keyCode), carbonModifiers: mods)
        let inH = s.horizontalCommands.contains { $0.id == cmdID }
        let set = inH ? s.horizontalCommands : s.verticalCommands
        if set.contains(where: { $0.id != cmdID && $0.shortcutEnabled && $0.shortcut == new }) { taken = true; stop(clearTaken: false); return }
        shortcut = new; enabled = true; stop()
    }

    private func stop(clearTaken: Bool = true) {
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        if recording { s.recordingShortcut = false }
        recording = false
        if clearTaken { taken = false }
    }
}
