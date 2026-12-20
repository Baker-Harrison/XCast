import AppKit
import QuartzCore
import QuickLookThumbnailing
import SwiftUI
import XCastKit

struct QuickLookOverlay: View {
    let item: ResultItem
    let path: String
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            Rectangle().fill(Color.black.opacity(0.4))
            VStack(spacing: 12) {
                FilePreviewView(path: path, size: 800, cornerRadius: 10).shadow(color: .black.opacity(0.4), radius: 18, y: 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).onDrag { FileDrag.provider(path) }
                HStack(spacing: 8) {
                    Text(item.title).font(.system(size: 13, weight: .semibold))
                    if let sub = item.subtitle { Text(sub).font(.system(size: 12)).foregroundStyle(.secondary) }
                    Spacer()
                }.foregroundStyle(.white)
            }.padding(18)
        }.contentShape(Rectangle()).onTapGesture(perform: onClose)
    }
}

struct DetailPaneView: View {
    let item: ResultItem?

    var body: some View {
        if let view = item?.detail?.view {
            view.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let detail = item?.detail {
            VStack(alignment: .leading, spacing: 0) {
                if let path = detail.previewPath {
                    FilePreviewView(path: path, size: 320, cornerRadius: 8).frame(maxWidth: .infinity, maxHeight: 210).padding([.horizontal, .top], 14)
                }
                if !detail.metadata.isEmpty {
                    Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(detail.metadata.enumerated()), id: \.offset) { _, entry in
                            HStack(spacing: 8) { Text(entry.label).foregroundStyle(.secondary); Spacer(); Text(entry.value).monospacedDigit().foregroundStyle(.secondary).lineLimit(1) }.font(.system(size: 11.5))
                        }
                    }.padding(.horizontal, 14).padding(.vertical, 10)
                }
                ScrollView {
                    Text(detail.text).font(detail.isMonospaced ? .system(size: 12.5, design: .monospaced) : .system(size: 13))
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .topLeading).padding(14)
                }
            }
        } else { Color.clear }
    }
}

struct ActionPanelView: View {
    let item: ResultItem
    let selectedIndex: Int
    var onHover: (Int) -> Void = { _ in }
    let onSelect: (Int) -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(XCastSurface.secondaryInk).lineLimit(1)
                .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 6)
            XCastHairline().padding(.horizontal, 8).padding(.bottom, 4)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(item.actions.enumerated()), id: \.element.id) { index, action in
                            let selected = index == selectedIndex
                            HStack(spacing: 11) {
                                Image(systemName: action.symbol).font(.system(size: 13, weight: .medium)).symbolRenderingMode(.hierarchical).frame(width: 18)
                                    .foregroundStyle(action.isDestructive ? XCastStatus.critical : (selected ? Color.primary : XCastSurface.secondaryInk))
                                Text(action.title).font(.system(size: 13, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(action.isDestructive ? XCastStatus.critical : Color.primary).lineLimit(1)
                                Spacer(minLength: 12)
                                if let s = index == 0 ? "↵" : (index == 1 ? "⌘↵" : action.shortcut?.display) { XCastKeyCap(s, compact: true) }
                            }
                            .padding(.horizontal, 12).frame(height: 36)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(selected ? XCastSurface.selectionFill : Color.clear))
                            .contentShape(Rectangle()).onContinuousHover { if case .active = $0 { onHover(index) } }.id(index).onTapGesture { onSelect(index) }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(action.title)
                            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                            .accessibilityAction { onSelect(index) }
                        }
                    }
                }
                .frame(height: CGFloat(min(8, item.actions.count)) * 38)
                .onChange(of: selectedIndex) { _, idx in proxy.scrollTo(idx) }
            }
        }
        .padding(7).frame(width: 292).xcastElevated(highlighted: true)
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.44 : 0.16), radius: 28, y: 12)
    }
}

struct ToastInlineView: View {
    let toast: Toast
    var body: some View {
        let symbol = switch toast.style {
        case .success: "checkmark.circle.fill"
        case .failure: "xmark.octagon.fill"
        case .info: "info.circle.fill"
        }
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.primary)
            Text(toast.message).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.primary).lineLimit(1)
        }
    }
}

@MainActor
enum FilePreviewCache {
    private static let cache: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.countLimit = 48; c.totalCostLimit = 40 * 1024 * 1024; return c }()
    static func purge() { cache.removeAllObjects() }
    static func cached(_ path: String, pixels: Int) -> NSImage? { cache.object(forKey: "\(pixels):\(path)" as NSString) }

    static func load(_ path: String, pixels: Int, scale: CGFloat) async -> NSImage? {
        if let hit = cached(path, pixels: pixels) { return hit }
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let req = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: path), size: CGSize(width: pixels, height: pixels), scale: scale, representationTypes: .thumbnail)
        guard let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) else { return nil }
        let cg = rep.cgImage, image = NSImage(cgImage: cg, size: CGSize(width: CGFloat(cg.width) / scale, height: CGFloat(cg.height) / scale))
        cache.setObject(image, forKey: "\(pixels):\(path)" as NSString, cost: cg.bytesPerRow * cg.height)
        return image
    }
}

struct FilePreviewView: View {
    let path: String
    var size: CGFloat
    var cornerRadius: CGFloat = 4
    @State private var loadedImage: NSImage?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ZStack {
            if let image = FilePreviewCache.cached(path, pixels: Int(size)) ?? loadedImage {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(Color.primary.opacity(0.08))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: path) {
            let px = Int(size)
            if FilePreviewCache.cached(path, pixels: px) == nil {
                loadedImage = nil; loadedImage = await FilePreviewCache.load(path, pixels: px, scale: displayScale)
            }
        }
    }
}

@MainActor
final class HUD {
    private static var panel: NSPanel?
    private static var hideWork: Task<Void, Never>?

    static func show(_ message: String, symbol: String = "checkmark.circle.fill") {
        hideWork?.cancel(); panel?.orderOut(nil)
        let hosting = NSHostingView(rootView: HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(symbol.contains("exclamation") ? Color.orange : Color.primary)
            Text(message).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.primary).lineLimit(2)
        }.padding(.horizontal, 14).padding(.vertical, 9).background(Capsule().fill(.regularMaterial).shadow(color: .black.opacity(0.28), radius: 14, y: 5))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)).padding(14).fixedSize())
        hosting.wantsLayer = true; hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        let p = NSPanel.floating(frame: NSRect(origin: .zero, size: size), content: hosting,
                                 collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary, .transient], ignoresMouseEvents: true, isCaptureChrome: true)
        if let v = NSScreen.underCursor?.visibleFrame { p.setFrameOrigin(NSPoint(x: (v.midX - size.width / 2).rounded(), y: (v.minY + v.height * 0.14).rounded())) }
        p.alphaValue = 0; p.orderFrontRegardless()
        NSAnimationContext.animate(duration: 0.1) { p.animator().alphaValue = 1 }
        panel = p
        hideWork = Task {
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            NSAnimationContext.animate(duration: 0.14) { p.animator().alphaValue = 0 } completion: { if !Task.isCancelled { p.orderOut(nil) } }
        }
    }
}
