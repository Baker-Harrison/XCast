import AppKit
import SwiftUI
import XCastKit

struct CaptureHoverButtonStyle: ButtonStyle {
    var radius: CGFloat = 8
    var selected = false
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        BodyView(label: configuration.label, pressed: configuration.isPressed, radius: radius, selected: selected, prominent: prominent)
    }

    private struct BodyView: View {
        @Environment(\.colorScheme) private var scheme
        let label: ButtonStyleConfiguration.Label
        let pressed: Bool
        let radius: CGFloat
        let selected: Bool
        let prominent: Bool
        @State private var hovering = false

        var body: some View {
            label
                .foregroundStyle(selected || prominent ? XCastSurface.invertedInk(for: scheme) : Color.primary)
                .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill))
                .overlay(prominent ? RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Color.white.opacity(0.18), lineWidth: 1) : nil)
                .scaleEffect(prominent && pressed ? 0.97 : 1)
                .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.1), value: hovering)
        }

        private var fill: Color {
            if prominent || selected { return XCastSurface.invertedFill(for: scheme).opacity(pressed ? 0.8 : 1) }
            return Color.primary.opacity(pressed ? 0.16 : hovering ? 0.09 : 0.0001)
        }
    }
}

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
                    Button { model.tool = t } label: {
                        Image(systemName: t.symbol).font(.system(size: 13, weight: .medium)).frame(width: 28, height: 28)
                    }
                    .buttonStyle(CaptureHoverButtonStyle(selected: model.tool == t))
                    .help(t.title)
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))

            HStack(spacing: 2) {
                Button { showColors.toggle() } label: {
                    Circle().fill(Color(nsColor: model.color)).frame(width: 18, height: 18)
                        .overlay(Circle().stroke(Color.primary.opacity(0.3), lineWidth: 1))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(CaptureHoverButtonStyle())
                .help("Color")
                .popover(isPresented: $showColors) { ColorPalette(model: model) }

                Button { showWidth.toggle() } label: { Image(systemName: "lineweight").frame(width: 30, height: 30) }
                    .buttonStyle(CaptureHoverButtonStyle())
                    .help("Stroke & text size")
                    .popover(isPresented: $showWidth) { SizePopover(model: model) }
            }

            if model.cropPending {
                Button("Reset") { model.canvas?.resetCrop() }
                Button("Apply Crop") { model.canvas?.applyCrop() }.keyboardShortcut(.defaultAction)
            }

            Spacer(minLength: 8)

            HStack(spacing: 2) {
                Button { model.canvas?.undo() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 30, height: 30) }
                    .buttonStyle(CaptureHoverButtonStyle()).disabled(!model.canUndo).help("Undo")
                Button { model.canvas?.redo() } label: { Image(systemName: "arrow.uturn.forward").frame(width: 30, height: 30) }
                    .buttonStyle(CaptureHoverButtonStyle()).disabled(!model.canRedo).help("Redo")
            }

            if model.saveFailed {
                Button("Retry Save") { session.save() }.foregroundStyle(.red)
            }
            Menu {
                Button("Pin to Screen") { session.pin() }
                Button("Save As…") { session.saveAs() }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 16))
            }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Image actions")

            Button { session.done() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold))
                    Text("Done").font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 14).frame(height: 30)
            }
            .buttonStyle(CaptureHoverButtonStyle(prominent: true))
            .help("Done")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) { Divider().opacity(0.6) }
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
