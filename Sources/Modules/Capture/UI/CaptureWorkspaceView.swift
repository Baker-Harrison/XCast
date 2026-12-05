import AppKit
import SwiftUI
import XCastKit

struct CaptureWorkspaceView: View {
    let services: CaptureServices
    @ObservedObject private var history: History
    @State private var filter: Filter = .all

    enum Filter: String, CaseIterable {
        case all = "All", images = "Screenshots", recordings = "Recordings"
    }

    private static let triggers: [(String, HotkeyAction)] = [
        ("Area", .captureArea), ("Window", .captureWindow), ("Screen", .captureFullscreen),
        ("Scroll", .scrolling), ("OCR", .ocr), ("Video", .recordVideo), ("GIF", .recordGIF),
    ]

    init(services: CaptureServices) {
        self.services = services
        self.history = services.history
    }

    private var filtered: [CaptureItem] {
        switch filter {
        case .all: return history.items
        case .images: return history.items.filter { $0.kind == .image }
        case .recordings: return history.items.filter { $0.kind != .image }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            RecordingBannerView(flow: services.recordingFlow, ui: services.recordingFlow.ui)
            HStack(spacing: 6) {
                ForEach(Self.triggers, id: \.1) { title, action in
                    Button { services.performFromLauncher(action) } label: {
                        VStack(spacing: 3) {
                            Image(systemName: action.symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.pink)
                            Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                        }
                        .frame(width: 48, height: 38)
                        .xcastCard(radius: 8)
                    }
                    .buttonStyle(.plain)
                    .help(action.title)
                }
                Spacer(minLength: 8)
                Picker("", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 230)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)

            Rectangle().fill(Color.primary.opacity(0.06)).frame(height: 1)
            galleryContent
        }
    }

    @ViewBuilder
    private var galleryContent: some View {
        if filtered.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "photo.on.rectangle.angled").font(.system(size: 28, weight: .light)).foregroundStyle(.tertiary)
                Text("No captures yet").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                Text("Use the quick triggers above or your capture shortcuts.").font(.system(size: 11.5)).foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(filtered) { item in
                        CaptureGalleryTile(item: item, services: services)
                    }
                }
                .padding(14)
            }
        }
    }
}

private struct RecordingBannerView: View {
    let flow: RecordingFlow
    @ObservedObject var ui: RecordingUIState

    var body: some View {
        if ui.phase == .recording || ui.phase == .paused {
            let paused = ui.phase == .paused
            HStack(spacing: 12) {
                XCastStatusDot(color: XCastAccent.recording, size: 8)
                Text(paused ? "Recording Paused" : "Recording Screen").font(.system(size: 12.5, weight: .semibold))
                Text(formatDuration(ui.elapsed))
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(XCastAccent.recording)
                Spacer()
                Button(paused ? "Resume" : "Pause") { flow.togglePause() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .xcastCard(radius: 6)
                Button("Stop") { Task { await flow.stop() } }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(XCastAccent.recording))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(XCastAccent.recording.opacity(0.12))
        }
    }
}

private struct CaptureGalleryTile: View {
    let item: CaptureItem
    let services: CaptureServices
    @State private var thumb: NSImage?
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                Rectangle().fill(Color.black.opacity(0.24))
                if let thumb {
                    Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: CaptureModule.kindSymbol(item.kind)).font(.system(size: 24)).foregroundStyle(.secondary)
                }
            }
            .frame(height: 116)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if item.kind != .image {
                    Text(item.kind == .gif ? "GIF" : "VIDEO")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2.5)
                        .background(Capsule().fill(Color.black.opacity(0.72)))
                        .padding(6)
                }
            }
            .overlay(alignment: .topLeading) {
                if hovering {
                    HStack(spacing: 5) {
                        overlayButton("doc.on.doc", help: "Copy") { services.copy(item, hud: true) }
                        if item.kind == .image {
                            overlayButton("pencil", help: "Annotate") { services.open(item) }
                            overlayButton("pin", help: "Pin to Screen") { services.pin(item) }
                        }
                        overlayButton("trash", help: "Delete", destructive: true) { services.trash(item) }
                    }
                    .padding(6)
                    .transition(.opacity)
                }
            }

            HStack {
                Text(item.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.primary).lineLimit(1)
                Spacer()
                Text("\(item.width)×\(item.height)").font(.system(size: 10)).monospacedDigit().foregroundStyle(.tertiary)
            }
        }
        .padding(7)
        .xcastCard(selected: hovering, radius: 10)
        .onHover { inside in withAnimation(.easeOut(duration: 0.1)) { hovering = inside } }
        .onTapGesture(count: 2) { services.open(item) }
        .onDrag { NSItemProvider(contentsOf: services.history.shareURL(item)) ?? NSItemProvider() }
        .task(id: item.id) {
            services.history.thumbnail(item) { thumb = $0 }
        }
    }

    private func overlayButton(_ symbol: String, help: String, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(destructive ? Color.red : Color.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.black.opacity(0.72)))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
