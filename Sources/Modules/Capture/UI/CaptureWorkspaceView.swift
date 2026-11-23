import AppKit
import SwiftUI
import XCastKit

struct CaptureWorkspaceView: View {
    let services: CaptureServices
    @ObservedObject private var history: History
    @ObservedObject private var recordingUI: RecordingUIState
    @State private var filter: Filter = .all

    enum Filter: String, CaseIterable {
        case all = "All"
        case images = "Screenshots"
        case recordings = "Recordings"
    }

    init(services: CaptureServices) {
        self.services = services
        self.history = services.history
        self.recordingUI = services.recordingFlow.ui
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
            if services.recordingFlow.isRecording {
                recordingBanner
            }
            actionStrip
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 1)
            galleryContent
        }
    }

    private var recordingBanner: some View {
        let flow = services.recordingFlow
        let paused = recordingUI.phase == .paused
        return HStack(spacing: 12) {
            XCastStatusDot(color: XCastAccent.recording, size: 8)
            Text(paused ? "Recording Paused" : "Recording Screen")
                .font(.system(size: 12.5, weight: .semibold))
            Text(flow.elapsedString)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(XCastAccent.recording)
            Spacer()
            Button(paused ? "Resume" : "Pause") { flow.togglePause() }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .xcastCard(radius: 6)
            Button("Stop") { Task { await flow.stop() } }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(XCastAccent.recording))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(XCastAccent.recording.opacity(0.12))
    }

    private var actionStrip: some View {
        HStack(spacing: 6) {
            quickTrigger("Area", symbol: "rectangle.dashed", action: .captureArea)
            quickTrigger("Window", symbol: "macwindow", action: .captureWindow)
            quickTrigger("Screen", symbol: "display", action: .captureFullscreen)
            quickTrigger("Scroll", symbol: "arrow.up.and.down.text.horizontal", action: .scrolling)
            quickTrigger("OCR", symbol: "text.viewfinder", action: .ocr)
            quickTrigger("Video", symbol: "record.circle", action: .recordVideo)
            quickTrigger("GIF", symbol: "photo.stack", action: .recordGIF)

            Spacer(minLength: 8)

            Picker("", selection: $filter) {
                ForEach(Filter.allCases, id: \.self) { f in
                    Text(f.rawValue).tag(f)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 230)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private func quickTrigger(_ title: String, symbol: String, action: HotkeyAction) -> some View {
        Button {
            services.performFromLauncher(action)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.pink)
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 48, height: 38)
            .xcastCard(radius: 8)
        }
        .buttonStyle(.plain)
        .help(action.title)
    }

    @ViewBuilder
    private var galleryContent: some View {
        if filtered.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(.tertiary)
                Text("No captures yet")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("Use the quick triggers above or your capture shortcuts.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(filtered) { item in
                        CaptureGalleryTile(item: item, services: services, history: history)
                    }
                }
                .padding(14)
            }
        }
    }
}

private struct CaptureGalleryTile: View {
    let item: CaptureItem
    let services: CaptureServices
    @ObservedObject var history: History
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                Rectangle().fill(Color.black.opacity(0.24))
                if let thumb = history.thumbnail(item) {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: CaptureModule.kindSymbol(item.kind))
                        .font(.system(size: 24))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 116)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if item.kind != .image {
                    Text(item.kind == .gif ? "GIF" : "VIDEO")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(Color.black.opacity(0.72)))
                        .padding(6)
                }
            }
            .overlay(alignment: .topLeading) {
                if hovering {
                    HStack(spacing: 5) {
                        overlayButton("doc.on.doc", help: "Copy") { copy() }
                        if item.kind == .image {
                            overlayButton("pencil", help: "Annotate") { open() }
                            overlayButton("pin", help: "Pin to Screen") { pin() }
                        }
                        overlayButton("trash", help: "Delete", destructive: true) { delete() }
                    }
                    .padding(6)
                    .transition(.opacity)
                }
            }

            HStack {
                Text(item.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer()
                Text("\(item.width)×\(item.height)")
                    .font(.system(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(7)
        .xcastCard(selected: hovering, radius: 10)
        .onHover { inside in withAnimation(.easeOut(duration: 0.1)) { hovering = inside } }
        .onTapGesture(count: 2) { open() }
        .onDrag { NSItemProvider(contentsOf: history.shareURL(item)) ?? NSItemProvider() }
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

    private func open() {
        if item.kind == .image, let img = history.image(item) {
            services.annotator.open(image: img, item: item)
        } else if item.kind == .video {
            services.videoEditor.open(item)
        } else {
            NSWorkspace.shared.open(history.shareURL(item))
        }
    }

    private func copy() {
        if item.kind == .image, let img = history.image(item) {
            services.clipboard.copy(img)
        } else {
            services.clipboard.copyFile(history.shareURL(item))
        }
        services.showHUD("Copied")
    }

    private func pin() {
        if let img = history.image(item) {
            services.pins.pin(img, scale: CGFloat(item.scale))
        }
    }

    private func delete() {
        if let saved = item.savedURL, FileManager.default.fileExists(atPath: saved.path) {
            try? FileManager.default.trashItem(at: saved, resultingItemURL: nil)
        }
        history.delete(item)
    }
}
