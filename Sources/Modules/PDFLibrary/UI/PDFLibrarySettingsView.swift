import SwiftUI
import XCastKit

struct PDFLibrarySettingsView: View {
    let store: XPDFStore
    let app: XPDFApplication
    @ObservedObject var settings: SettingsStore<PDFLibrarySettings>

    var body: some View {
        Form {
            Section {
                LabeledContent("XPDF") {
                    if let appURL = app.locate() {
                        Text((appURL.path as NSString).abbreviatingWithTildeInPath).foregroundStyle(.secondary)
                    } else {
                        Text("Not installed").foregroundStyle(.secondary)
                    }
                }
                if settings.value.hasAccessed {
                    LabeledContent("Recent PDFs", value: "\(store.recents().count)")
                    LabeledContent("Study Sets", value: "\(store.studySets().count)")
                }
            }
            Section {
                Toggle("Include PDFs and Study Sets in search", isOn: $settings.value.showInSearch)
            }
        }
        .formStyle(.grouped)
    }
}
