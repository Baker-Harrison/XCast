import PDFKit
import SwiftUI

struct ReadingPreview: View {
    let document: RecentPDF
    @State private var preview: NSImage?
    @State private var unavailable = false

    var body: some View {
        VStack(spacing: 12) {
            Group {
                if let preview {
                    Image(nsImage: preview).resizable().scaledToFit()
                        .shadow(color: .black.opacity(0.16), radius: 9, y: 3)
                } else if unavailable {
                    Label("Preview unavailable", systemImage: "doc.badge.ellipsis").foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            Text(document.name).font(.headline).lineLimit(2)
            Text(document.subtitle).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
        }
        .padding(22)
        .task(id: document.id) {
            preview = nil
            unavailable = false
            let path = document.path
            let index = document.page ?? 0
            do { try await Task.sleep(for: .milliseconds(90)) } catch { return }
            let data = await Task.detached(priority: .userInitiated) {
                PDFDocument(url: URL(fileURLWithPath: path)).flatMap { pdf -> Data? in
                    guard pdf.pageCount > 0 else { return nil }
                    let page = pdf.page(at: max(0, min(index, pdf.pageCount - 1)))
                    return page?.thumbnail(of: CGSize(width: 680, height: 720), for: .cropBox).tiffRepresentation
                }
            }.value
            guard !Task.isCancelled else { return }
            preview = data.flatMap(NSImage.init(data:))
            unavailable = preview == nil
        }
    }
}
