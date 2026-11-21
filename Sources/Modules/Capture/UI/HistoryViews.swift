import AppKit
import XCastKit
import Synchronization
import AVFoundation
import SwiftUI

@MainActor
final class HistoryWindow {
    unowned let services: CaptureServices
    private(set) var window: NSWindow?
    private var closeObserver: NSObjectProtocol?

    init(services: CaptureServices) {
        self.services = services
    }

    func show() {
        if let w = window {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 600),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = "Capture History"
        w.isReleasedWhenClosed = false
        closeObserver = MainThread.observe(NSWindow.willCloseNotification, object: w) { [weak self] in
            self?.window?.contentView = nil
            self?.window = nil
            if let token = self?.closeObserver { NotificationCenter.default.removeObserver(token) }
            self?.closeObserver = nil
        }
        w.contentView = NSHostingView(rootView: HistoryView(services: services, history: services.history))
        w.center()
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = w
    }

    func close() {
        window?.close()
    }
}

struct HistoryView: View {
    let services: CaptureServices
    @ObservedObject var history: History
    @State private var filter = 0
    private let cols = [GridItem(.adaptive(minimum: 190, maximum: 260), spacing: 14)]

    var filtered: [CaptureItem] {
        switch filter {
        case 1: return history.items.filter { $0.kind == .image }
        case 2: return history.items.filter { $0.kind != .image }
        default: return history.items
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $filter) {
                    Text("All").tag(0)
                    Text("Screenshots").tag(1)
                    Text("Recordings").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(width: 300)
                Spacer()
                Text("\(filtered.count) items").foregroundStyle(.secondary)
                Button("Open Folder") { NSWorkspace.shared.open(history.dir) }
                Button("Clear All", role: .destructive) { history.clear() }
            }
            .padding(.horizontal, 16)
            .padding(.top, 34)
            .padding(.bottom, 10)
            Divider()
            if filtered.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle.angled").font(.system(size: 40)).foregroundStyle(.secondary)
                    Text("No captures yet").foregroundStyle(.secondary)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: cols, spacing: 14) {
                        ForEach(filtered) { item in
                            HistoryCell(item: item, services: services, history: history)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .frame(minWidth: 520, minHeight: 360)
    }
}

struct HistoryCell: View {
    let item: CaptureItem
    let services: CaptureServices
    @ObservedObject var history: History
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.12))
                if let t = history.thumbnail(item) {
                    Image(nsImage: t).resizable().aspectRatio(contentMode: .fit).padding(6)
                }
                if item.kind != .image {
                    Text(item.kind == .gif ? "GIF" : "VIDEO")
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.black.opacity(0.7)).foregroundStyle(.white)
                        .clipShape(Capsule()).padding(8)
                }
            }
            .frame(height: 140)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(hover ? Color.accentColor : .clear, lineWidth: 2))
            Text(item.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
        }
        .onHover { hover = $0 }
        .onTapGesture(count: 2) { open() }
        .onDrag { NSItemProvider(contentsOf: history.shareURL(item)) ?? NSItemProvider() }
        .contextMenu {
            Button("Open") { open() }
            if item.kind == .image {
                Button("Annotate") { if let img = history.image(item) { services.annotator.open(image: img, item: item) } }
                Button("Copy") { if let img = history.image(item) { services.clipboard.copy(img); services.showHUD("Copied") } }
                Button("Pin to Screen") { if let img = history.image(item) { services.pins.pin(img, scale: CGFloat(item.scale)) } }
            } else {
                Button("Copy File") { services.clipboard.copyFile(history.shareURL(item)); services.showHUD("Copied") }
                if item.kind == .video { Button("Edit Video") { services.videoEditor.open(item) } }
            }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([history.shareURL(item)]) }
            Divider()
            Button("Delete", role: .destructive) { history.delete(item) }
        }
    }

    func open() {
        if item.kind == .image, let img = history.image(item) {
            services.annotator.open(image: img, item: item)
        } else if item.kind == .video {
            services.videoEditor.open(item)
        } else {
            NSWorkspace.shared.open(history.shareURL(item))
        }
    }
}
