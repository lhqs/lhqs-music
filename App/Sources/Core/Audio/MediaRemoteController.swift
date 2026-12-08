import AppKit
import Foundation
import MediaPlayer

@MainActor
public final class MediaRemoteController {
    private weak var coordinator: PlayerCoordinator?
    private let artworkCache: ArtworkCache
    private var commandTokens: [Any] = []

    public init(coordinator: PlayerCoordinator, artworkCache: ArtworkCache) {
        self.coordinator = coordinator
        self.artworkCache = artworkCache
        registerCommands()
    }

    public func updateNowPlaying() {
        guard let coordinator else { return }
        let playback = coordinator.playback
        let infoCenter = MPNowPlayingInfoCenter.default()

        guard let track = playback.currentTrack else {
            infoCenter.nowPlayingInfo = nil
            infoCenter.playbackState = .stopped
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: max(playback.duration, track.duration),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: playback.currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: playback.status == .playing ? 1.0 : 0.0
        ]

        if let hash = track.artworkHash {
            let url = artworkCache.thumbnailURL(for: hash)
            if let image = NSImage(contentsOf: url) {
                let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                info[MPMediaItemPropertyArtwork] = artwork
            }
        }

        infoCenter.nowPlayingInfo = info
        switch playback.status {
        case .playing:
            infoCenter.playbackState = .playing
        case .paused, .loading:
            infoCenter.playbackState = .paused
        case .stopped:
            infoCenter.playbackState = .stopped
        }
    }

    private func registerCommands() {
        let center = MPRemoteCommandCenter.shared()

        let playTarget = center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let coord = self?.coordinator else { return }
                if coord.playback.status == .paused {
                    coord.playback.resume()
                } else if coord.playback.status == .stopped, let track = coord.queue.currentTrack {
                    coord.playback.play(track: track)
                }
                self?.updateNowPlaying()
            }
            return .success
        }

        let pauseTarget = center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.coordinator?.playback.pause()
                self?.updateNowPlaying()
            }
            return .success
        }

        let toggleTarget = center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.coordinator?.playback.togglePlayPause()
                self?.updateNowPlaying()
            }
            return .success
        }

        let nextTarget = center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.coordinator?.playNext()
                self?.updateNowPlaying()
            }
            return .success
        }

        let prevTarget = center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.coordinator?.playPrevious()
                self?.updateNowPlaying()
            }
            return .success
        }

        let seekTarget = center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let targetSeconds = posEvent.positionTime
            Task { @MainActor [weak self] in
                self?.coordinator?.playback.seek(to: targetSeconds)
                self?.updateNowPlaying()
            }
            return .success
        }

        commandTokens = [playTarget, pauseTarget, toggleTarget, nextTarget, prevTarget, seekTarget]
    }
}
