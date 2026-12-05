import SwiftUI
import XCastKit

struct SectionHeader: View {
    let title: String, expanded: Bool, toggle: () -> Void, addCommand: () -> Void, addDivider: () -> Void
    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary); Spacer()
            Button(action: toggle) {
                Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).frame(width: 20, height: 20)
            }.buttonStyle(.plain).help(expanded ? "Collapse" : "Expand")
            Menu { Button("Command", action: addCommand); Button("Divider", action: addDivider) } label: {
                Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).frame(width: 20, height: 20)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Add")
        }.padding(.horizontal, 8).frame(height: 34)
    }
}

struct CommandListRow: View {
    @Binding var cmd: Command
    let axis: Axis, selected: Bool, select: () -> Void, remove: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 0) {
            MiniIcon(cmd: cmd, axis: axis, selected: selected).frame(width: 25, height: 15).padding(.leading, 8)
            if cmd.kind != .divider { Text(cmd.name).font(.system(size: 13)).foregroundColor(selected ? .white : .primary).lineLimit(1).padding(.leading, 9) }
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                if hover || !cmd.inGreenButtonMenu { glyph(.green, $cmd.inGreenButtonMenu) }
                if hover || !cmd.inMenuBar { glyph(.menuBar, $cmd.inMenuBar) }
                if hover {
                    Button(action: remove) { RemoveGlyph(selected: selected) }.buttonStyle(.plain)
                        .disabled(cmd.kind == .special).opacity(cmd.kind == .special ? 0.35 : 1).help(cmd.kind == .special ? "Can’t be removed" : "Remove")
                }
            }.padding(.trailing, 8)
        }
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(selected ? Color.accentColor : (hover ? Color.primary.opacity(0.06) : .clear)))
        .contentShape(Rectangle()).onTapGesture(perform: select).onHover { hover = $0 }
    }

    private func glyph(_ kind: VisGlyph.Kind, _ on: Binding<Bool>) -> some View {
        Button { on.wrappedValue.toggle() } label: { VisGlyph(kind: kind, on: on.wrappedValue, selected: selected) }
            .buttonStyle(.plain).help((on.wrappedValue ? "Visible in " : "Not visible in ") + (kind == .green ? "green button menu" : "menu bar"))
    }
}

struct VisGlyph: View {
    enum Kind { case green, menuBar }
    let kind: Kind, on: Bool, selected: Bool
    @State private var over = false
    var body: some View {
        let tint: Color = selected ? .white : (on ? (over ? (kind == .green ? Theme.green : Theme.blue) : .secondary.opacity(0.75)) : (over ? Theme.blue : .secondary.opacity(0.4)))
        ZStack {
            RoundedRectangle(cornerRadius: 4.5).fill(tint.opacity(selected && !on ? 0.5 : 1)).frame(width: 16, height: 16)
            Canvas { ctx, _ in
                let c = selected ? Color.accentColor : Color(nsColor: .windowBackgroundColor)
                if kind == .green { ctx.fill(Path(ellipseIn: CGRect(x: 3.5, y: 3.5, width: 4, height: 4)), with: .color(c)) }
                else { for y in [4.0, 7.5, 11.0] { ctx.fill(Path(roundedRect: CGRect(x: 3.5, y: y, width: 9, height: 1.6), cornerRadius: 0.8), with: .color(c)) } }
                if !on { var p = Path(); p.move(to: CGPoint(x: 1, y: 15)); p.addLine(to: CGPoint(x: 15, y: 1)); ctx.stroke(p, with: .color(tint), lineWidth: 2) }
            }.frame(width: 16, height: 16)
        }.onHover { over = $0 }
    }
}

struct MiniIcon: View {
    let cmd: Command, axis: Axis, selected: Bool
    private static let syms: [SpecialType: String] = [
        .nextDisplay: "arrowshape.right.fill", .previousDisplay: "arrowshape.left.fill",
        .center: "arrow.down.right.and.arrow.up.left", .restore: "arrow.uturn.backward", .stayOnTop: "pin.fill",
    ]
    var body: some View {
        let (cols, rows) = Grid.size(axis), fg: Color = selected ? .white : targetBlue, bg: Color = selected ? .white.opacity(0.35) : targetBlue.opacity(0.18)
        let (w, h): (CGFloat, CGFloat) = axis == .horizontal ? (25, 15) : (15, 25)
        if cmd.kind == .divider {
            Capsule().fill(selected ? Color.white : Color.secondary.opacity(0.45)).frame(width: 25, height: 4)
        } else if cmd.kind == .special {
            ZStack { RoundedRectangle(cornerRadius: 3).fill(bg); Image(systemName: Self.symbol(cmd.special)).font(.system(size: 11, weight: .bold)).foregroundColor(fg) }.frame(width: w, height: h)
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
    static func symbol(_ s: SpecialType?) -> String { s.flatMap { syms[$0] } ?? "circle" }
}

struct DetailCard<Content: View>: View {
    let title: String
    var toggle: Binding<Bool>? = nil
    @ViewBuilder let content: Content

    init(title: String, toggle: Binding<Bool>? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.toggle = toggle; self.content = content()
    }
    init(title: String, isOn: Binding<Bool>) where Content == EmptyView {
        self.title = title; self.toggle = isOn; self.content = EmptyView()
    }

    var body: some View {
        let hasBody = Content.self != EmptyView.self
        VStack(alignment: .leading, spacing: hasBody ? 12 : 0) {
            HStack {
                Text(title).font(.system(size: 13, weight: .medium)); Spacer()
                if let t = toggle { Toggle(title, isOn: t).toggleStyle(.switch).labelsHidden().controlSize(.small) }
            }
            if hasBody { content }
        }
        .padding(.horizontal, 14).padding(.vertical, hasBody ? 14 : 10).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1))
    }
}

struct CommandDetail: View {
    @Binding var cmd: Command
    let axis: Axis, all: [Command]

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if cmd.kind == .custom {
                    DetailCard(title: "Intended window size and position") { TargetGrid(segments: $cmd.target, axis: axis).frame(maxWidth: .infinity) }
                }
                if cmd.kind != .divider {
                    DetailCard(title: "Keyboard shortcut", toggle: Binding(get: { cmd.shortcutEnabled && cmd.shortcut != nil }, set: { cmd.shortcutEnabled = $0 && cmd.shortcut != nil })) {
                        ShortcutPill(shortcut: $cmd.shortcut, enabled: $cmd.shortcutEnabled, cmdID: cmd.id)
                    }
                }
                if cmd.kind == .custom {
                    DetailCard(title: "Activation area for dragging", toggle: Binding(get: { cmd.activationOff != true }, set: { cmd.activationOff = $0 ? nil : true })) {
                        ActivationGrid(segments: $cmd.activation, axis: axis, others: all.filter { $0.id != cmd.id }.flatMap(\.activation), dimmed: cmd.activationOff == true).frame(maxWidth: .infinity)
                    }
                }
                DetailCard(title: "Visible in green button menu", isOn: $cmd.inGreenButtonMenu)
                DetailCard(title: "Visible in menu bar", isOn: $cmd.inMenuBar)
            }.padding(16)
        }
    }
}

struct TargetGrid: View {
    @Binding var segments: [GridRect]; let axis: Axis; @State private var anchor: (Int, Int)?
    var body: some View {
        let (cols, rows) = Grid.size(axis), w = CGFloat(cols) * cellPitch, h = CGFloat(rows) * cellPitch
        let box = segments.first.map { segments.dropFirst().reduce($0) { r, s in let x0 = min(r.x, s.x), y0 = min(r.y, s.y); return GridRect(x0, y0, max(r.x + r.w, s.x + s.w) - x0, max(r.y + r.h, s.y + s.h) - y0) } }
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                for r in 0..<rows { for c in 0..<cols {
                    let on = box.map { c >= $0.x && c < $0.x + $0.w && r >= $0.y && r < $0.y + $0.h } ?? false
                    ctx.fill(Path(roundedRect: CGRect(x: CGFloat(c) * cellPitch, y: CGFloat(r) * cellPitch, width: cellSize, height: cellSize), cornerRadius: 3), with: .color(on ? targetBlue : Color.primary.opacity(0.12)))
                } }
            }.frame(width: w, height: h).gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let clamp: (CGFloat, Int) -> Int = { min(max(Int($0 / cellPitch), 0), $1 - 1) }
                let c = clamp(v.location.x, cols), r = clamp(v.location.y, rows), start = anchor ?? (clamp(v.startLocation.x, cols), clamp(v.startLocation.y, rows))
                anchor = start; segments = [GridRect(min(start.0, c), min(start.1, r), abs(start.0 - c) + 1, abs(start.1 - r) + 1)]
            }.onEnded { _ in anchor = nil })
            if let b = box {
                FractionBadge(text: reduced(b.w, cols)).position(x: (CGFloat(b.x) + CGFloat(b.w) / 2) * cellPitch, y: -15)
                FractionBadge(text: reduced(b.h, rows)).position(x: -15, y: (CGFloat(b.y) + CGFloat(b.h) / 2) * cellPitch)
            }
        }.frame(width: w, height: h).padding(.top, 26).padding(.bottom, 16)
    }
}

struct ActivationGrid: View {
    @Binding var segments: [GridRect]; let axis: Axis, others: [GridRect], dimmed: Bool; @State private var painting: Bool?
    var body: some View {
        let (cols, rows) = Grid.size(axis), mine = GridEditor.cells(segments), theirs = GridEditor.cells(others)
        Canvas { ctx, _ in
            func cap(_ g: GridRect, _ color: Color) {
                ctx.fill(Path(roundedRect: CGRect(x: CGFloat(g.x) * cellPitch - 1, y: CGFloat(g.y) * cellPitch - 1, width: CGFloat(g.w) * cellPitch, height: CGFloat(g.h) * cellPitch), cornerRadius: 8), with: .color(color))
            }
            for g in others { cap(g, Color.primary.opacity(0.14)) }
            for g in segments { cap(g, dimmed ? Color.secondary.opacity(0.35) : targetBlue) }
            for r in 0..<rows { for c in 0..<cols {
                let k = GridEditor.key(c, r), active = mine.contains(k) && !dimmed
                ctx.fill(Path(ellipseIn: CGRect(x: CGFloat(c) * cellPitch + cellSize / 2 - 1.5, y: CGFloat(r) * cellPitch + cellSize / 2 - 1.5, width: 3, height: 3)),
                         with: .color(active ? Color.white.opacity(0.85) : Color.secondary.opacity(theirs.contains(k) ? 0.55 : 0.35)))
            } }
        }.frame(width: CGFloat(cols) * cellPitch, height: CGFloat(rows) * cellPitch).padding(10).padding(.top, 8).padding(.bottom, 12).opacity(dimmed ? 0.6 : 1)
        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
            guard !dimmed else { return }
            let c = Int((v.location.x - 10) / cellPitch), r = Int((v.location.y - 18) / cellPitch), k = GridEditor.key(c, r)
            guard c >= 0, r >= 0, c < cols, r < rows, !theirs.contains(k) else { return }
            var on = mine; let paint = painting ?? !on.contains(k); painting = paint
            if paint { on.insert(k) } else { on.remove(k) }
            segments = GridEditor.segments(from: on, cols: cols, rows: rows)
        }.onEnded { _ in painting = nil })
    }
}

struct ShortcutPill: View {
    @Binding var shortcut: Shortcut?; @Binding var enabled: Bool
    let cmdID: UUID
    @EnvironmentObject var s: Store; @EnvironmentObject var hotKeys: HotKeyCenter
    @State private var recording = false; @State private var taken = false; @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: { recording ? stop() : start() }) {
                Text(recording ? "Type a shortcut (⎋ cancels, ⌫ clears)" : taken ? "This combination is taken" : ((enabled ? shortcut?.pillText : nil) ?? "Click to set shortcut"))
                    .font(.system(size: 13, weight: .medium)).foregroundColor(taken ? Theme.red : (recording ? .accentColor : (enabled ? .primary : .secondary)))
                    .frame(maxWidth: .infinity).frame(height: 28).background(Capsule().fill(Color(nsColor: .textBackgroundColor)))
                    .overlay(Capsule().strokeBorder(recording ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: recording ? 1.5 : 1))
            }.buttonStyle(.plain).onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }.onDisappear { stop() }
            if enabled, let sc = shortcut, hotKeys.unavailable.contains(sc) {
                Text("Another app is using this shortcut, so it won’t work until you change it.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func start() {
        recording = true; taken = false; s.recordingShortcut = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in handle(keyCode: e.keyCode, flags: e.modifierFlags); return nil }
    }

    private func handle(keyCode: UInt16, flags: NSEvent.ModifierFlags) {
        if keyCode == 53 { stop(); return }
        if keyCode == 51 && flags.intersection([.command, .control, .option, .shift]).isEmpty { shortcut = nil; enabled = false; stop(); return }
        let mods = HotKeyCombo.carbonModifiers(from: flags)
        guard mods != 0 else { NSSound.beep(); return }
        let new = Shortcut(keyCode: UInt32(keyCode), carbonModifiers: mods)
        let set = s.horizontalCommands.contains { $0.id == cmdID } ? s.horizontalCommands : s.verticalCommands
        if set.contains(where: { $0.id != cmdID && $0.shortcutEnabled && $0.shortcut == new }) { taken = true; stop(clearTaken: false); return }
        shortcut = new; enabled = true; stop()
    }

    private func stop(clearTaken: Bool = true) {
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        if recording { s.recordingShortcut = false }
        recording = false; if clearTaken { taken = false }
    }
}
