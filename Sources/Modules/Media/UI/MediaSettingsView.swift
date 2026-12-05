import SwiftUI
import XCastKit

struct MediaSettingsView: View {
    @ObservedObject var controller: SpotifyController
    @ObservedObject var settingsStore: SettingsStore<MediaSettings>

    init(controller: SpotifyController) {
        self.controller = controller
        self.settingsStore = controller.settingsStore
    }

    var body: some View {
        Form {
            Section("Launcher") {
                Toggle("Show Spotify Now Playing card at the top of the launcher", isOn: $settingsStore.value.showNowPlayingHighlight)
                Text("Displays album art, live playback progress, and clickable media controls whenever Spotify has an active track.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Menu Bar") {
                Toggle("Show the current track in the menu bar while playing", isOn: $settingsStore.value.showInMenuBar)
            }
            Section("Spotify Status") {
                HStack(spacing: 12) {
                    SpotifyArtworkView(artwork: controller.artwork, size: 42, cornerRadius: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(controller.snapshot?.trackName ?? "Not Connected")
                            .font(.system(size: 13, weight: .semibold))
                        Text(controller.snapshot?.subtitle ?? "Launch Spotify to control playback from XCast.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("Open Spotify") { controller.openSpotify() }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { controller.refreshNow() }
    }
}
