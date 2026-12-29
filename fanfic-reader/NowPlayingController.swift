import MediaPlayer
import UIKit

@MainActor
final class NowPlayingController {
    struct Actions {
        var play: @MainActor () -> Void
        var pause: @MainActor () -> Void
        var toggle: @MainActor () -> Void
        var next: @MainActor () -> Void
        var previous: @MainActor () -> Void
    }

    private var registered: [(command: MPRemoteCommand, token: Any)] = []
    private var bookTitle = ""
    private var artwork: MPMediaItemArtwork?

    func activate(actions: Actions, bookTitle: String, cover: UIImage?) {
        deactivate()
        self.bookTitle = bookTitle
        self.artwork = cover.map(Self.makeArtwork)

        let center = MPRemoteCommandCenter.shared()
        func add(_ command: MPRemoteCommand, _ action: @escaping @MainActor () -> Void) {
            command.isEnabled = true
            let token = command.addTarget { _ in
                Task { @MainActor in action() }
                return .success
            }
            registered.append((command, token))
        }
        add(center.playCommand, actions.play)
        add(center.pauseCommand, actions.pause)
        add(center.togglePlayPauseCommand, actions.toggle)
        add(center.nextTrackCommand, actions.next)
        add(center.previousTrackCommand, actions.previous)
    }

    func update(chapter: String?, isPlaying: Bool) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: chapter ?? bookTitle,
            MPMediaItemPropertyArtist: bookTitle,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyIsLiveStream: true
        ]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = info
        center.playbackState = isPlaying ? .playing : .paused
    }

    func clearInfo() {
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = nil
        center.playbackState = .stopped
    }

    func deactivate() {
        for item in registered {
            item.command.removeTarget(item.token)
            item.command.isEnabled = false
        }
        registered.removeAll()
        clearInfo()
    }

    nonisolated private static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}
