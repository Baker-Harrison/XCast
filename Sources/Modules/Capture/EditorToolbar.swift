import AppKit
import SwiftUI
import Combine
import XCastKit

struct EditorToolbar: View {
    static let height: CGFloat = 52

    @ObservedObject var model: EditorModel
    let session: EditorSession
    @State private var showColors = false
    @State private var showWidth = false

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 2) {
                ForEach(Tool.allCases) { t in
                    ToolButton(tool: t, isSelected: model.tool == t) { model.tool = t }
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))

            HStack(spacing: 2) {
                IconButton(help: "Color", action: { showColors.toggle() }) {
                    Circle().fill(Color(nsColor: model.color)).frame(width: 18, height: 18)
                        .overlay(Circle().stroke(Color.primary.opacity(0.3), lineWidth: 1))
                }
                .popover(isPresented: $showColors) { ColorPalette(model: model) }
                IconButton(help: "Stroke & text size", action: { showWidth.toggle() }) {
                    Image(systemName: "lineweight")
                }
                .popover(isPresented: $showWidth) { SizePopover(model: model) }
            }

            if model.cropPending {
                Button("Reset") { model.canvas?.resetCrop() }
                Button("Apply Crop") { model.canvas?.applyCrop() }.keyboardShortcut(.defaultAction)
            }

            Spacer(minLength: 8)

            HStack(spacing: 2) {
                IconButton(help: "Undo ⌘Z", action: { model.canvas?.undo() }) { Image(systemName: "arrow.uturn.backward") }
                    .disabled(!model.canUndo)
                IconButton(help: "Redo ⇧⌘Z", action: { model.canvas?.redo() }) { Image(systemName: "arrow.uturn.forward") }
                    .disabled(!model.canRedo)
            }

            HStack(spacing: 8) {
                EditorActionButton(title: "Copy", symbol: "doc.on.doc", style: .secondary, help: "Copy to clipboard ⌘C") { session.copyImage() }
                EditorActionButton(title: "Save", symbol: "square.and.arrow.down", style: .primary, help: "Save ⌘S · Save As ⇧⌘S") { session.save() }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) { Divider().opacity(0.6) }
    }
}

struct EditorActionButton: View {
    enum Style { case primary, secondary }

    let title: String
    let symbol: String
    let style: Style
    let help: String
    let action: () -> Void
    @State private var hovering = false
    @State private var pressed = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                Text(title).font(.system(size: 13, weight: .semibold))
            }
            .padding(.horizontal, 14)
            .frame(height: 30)
            .foregroundStyle(style == .primary ? Color.white : Color.primary)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(style == .primary ? Color.white.opacity(0.18) : Color.primary.opacity(0.12), lineWidth: 1))
            .shadow(color: style == .primary ? Color.accentColor.opacity(hovering ? 0.45 : 0.25) : .clear, radius: 5, y: 1)
            .scaleEffect(pressed ? 0.97 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(PressReportingStyle(pressed: $pressed))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .animation(.easeOut(duration: 0.08), value: pressed)
        .opacity(isEnabled ? 1 : 0.5)
        .help(help)
    }

    private var fill: Color {
        switch style {
        case .primary:
            return Color.accentColor.opacity(pressed ? 0.8 : hovering ? 1 : 0.92)
        case .secondary:
            return Color.primary.opacity(pressed ? 0.16 : hovering ? 0.12 : 0.07)
        }
    }
}

struct ToolButton: View {
    let tool: Tool
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: tool.symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 28, height: 28)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.accentColor : hovering ? Color.primary.opacity(0.08) : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(tool.title)
    }
}

struct IconButton<Label: View>: View {
    let help: String
    var isActive = false
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label()
                .frame(width: 30, height: 30)
                .foregroundStyle(isActive ? Color.accentColor : Color.primary)
                .background(RoundedRectangle(cornerRadius: 8).fill(hovering ? Color.primary.opacity(0.08) : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

struct ColorPalette: View {
    @ObservedObject var model: EditorModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 8), count: 5), spacing: 8) {
                ForEach(0..<EditorModel.palette.count, id: \.self) { i in
                    let c = EditorModel.palette[i]
                    Circle().fill(Color(nsColor: c)).frame(width: 24, height: 24)
                        .overlay(Circle().stroke(Color.primary.opacity(c == model.color ? 0.9 : 0.2), lineWidth: c == model.color ? 2.5 : 1))
                        .onTapGesture { model.color = c }
                }
            }
            ColorPicker("Custom", selection: Binding(get: { Color(nsColor: model.color) }, set: { model.color = NSColor($0) }))
        }
        .padding(14)
    }
}

struct SizePopover: View {
    @ObservedObject var model: EditorModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Stroke width: \(Int(model.lineWidth))").font(.caption)
            Slider(value: $model.lineWidth, in: 1...30)
            Text("Text / counter size: \(Int(model.fontSize))").font(.caption)
            Slider(value: $model.fontSize, in: 10...120)
        }
        .padding(14)
        .frame(width: 220)
    }
}
