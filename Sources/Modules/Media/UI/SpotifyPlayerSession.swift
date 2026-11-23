import AppKit
import Carbon.HIToolbox
import SwiftUI
import XCastKit

@MainActor
final class SpotifyPlayerSession {
    let hosted: HostedEditor
    private let controller: SpotifyController
    private let host: XCastHosting
    private let openMiniPlayer: () -> Void

    init(controller: SpotifyController, host: XCastHosting, openMiniPlayer: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.controller = controller
        self.host = host
        self.openMiniPlayer = openMiniPlayer

        var sessionRef: SpotifyPlayerSession?
        let rootView = SpotifyPlayerView(
            controller: controller,
            onPopOut: {
                sessionRef?.popOutToMiniPlayer()
            },
            onCopyLink: {
                sessionRef?.copyTrackLink()
            }
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.sizingOptions = []
        hosted = HostedEditor(
            title: "Now Playing",
            preferredSize: CGSize(width: 740, height: 474),
            contentView: hostingView,
            footerHints: [
                .init(keys: "Space", label: "Play / Pause"),
                .init(keys: "⌘← ⌘→", label: "Track"),
                .init(keys: "P", label: "Mini Player")
            ],
            focus: {},
            handleKey: { event in
                sessionRef?.handleKey(event) ?? false
            },
            handleEscape: { .exit },
            saveChanges: {},
            didClose: {
                onClose()
            }
        )
        sessionRef = self
    }

    private func popOutToMiniPlayer() {
        openMiniPlayer()
        host.dismissEditor(hosted)
    }

    private func copyTrackLink() {
        if let msg = controller.copyTrackLink() {
            host.showHUD(msg, symbol: "link")
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let keyCode = Int(event.keyCode)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if flags == .command {
            switch keyCode {
            case kVK_LeftArrow:
                controller.previousTrack()
                return true
            case kVK_RightArrow:
                controller.nextTrack()
                return true
            default:
                break
            }
            if chars == "c" {
                copyTrackLink()
                return true
            }
        }

        guard flags.isEmpty else { return false }

        switch keyCode {
        case kVK_Space:
            controller.playPause()
            return true
        case kVK_LeftArrow:
            controller.seek(by: -10)
            return true
        case kVK_RightArrow:
            controller.seek(by: 10)
            return true
        case kVK_UpArrow:
            controller.adjustVolume(by: 10)
            return true
        case kVK_DownArrow:
            controller.adjustVolume(by: -10)
            return true
        default:
            break
        }

        switch chars {
        case "n":
            controller.nextTrack()
            return true
        case "b":
            controller.previousTrack()
            return true
        case "m":
            let muted = controller.toggleMute()
            host.showHUD(muted ? "Spotify muted" : "Spotify unmuted", symbol: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
            return true
        case "s":
            let on = controller.toggleShuffle()
            host.showHUD(on ? "Shuffle on" : "Shuffle off", symbol: "shuffle")
            return true
        case "r":
            let on = controller.toggleRepeat()
            host.showHUD(on ? "Repeat on" : "Repeat off", symbol: "repeat")
            return true
        case "p":
            popOutToMiniPlayer()
            return true
        case "o":
            controller.openSpotify()
            return true
        default:
            return false
        }
    }
}
