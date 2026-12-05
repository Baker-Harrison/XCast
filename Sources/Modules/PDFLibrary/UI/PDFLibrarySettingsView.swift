import SwiftUI
import XCastKit

struct PDFLibrarySettingsView: View {
    let store: XPDFStore
    let app: XPDFApplication
    @ObservedObject var settings: SettingsStore<PDFLibrarySettings>

    var body: some View {
        let snapshot = settings.value.hasAccessed ? store.snapshot() : nil
        Form {
            Section {
                LabeledContent("XPDF") {
                    Text(app.locate().map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "Not installed")
                        .foregroundStyle(.secondary)
                }
                if let snapshot {
                    LabeledContent("Recent PDFs", value: "\(snapshot.recents.count)")
                    LabeledContent("Study Sets", value: "\(snapshot.studySets.count)")
                }
            }
            Section { Toggle("Include PDFs and Study Sets in search", isOn: $settings.value.showInSearch) }
        }
        .formStyle(.grouped)
    }
}
