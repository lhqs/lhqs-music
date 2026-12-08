import AppKit
import Foundation
import MediaPlayer

@MainActor
public final class MediaRemoteController {
    private weak var coordinator: PlayerCoordinator?
    private let artworkCache: ArtworkCache
    private var commandTokens: [Any] = []

    private var cachedArtworkHash: String?
    private var cachedMediaArtwork: MPMediaItemArtwork?

    public init(coordinator: PlayerCoordinator, artworkCache: ArtworkCache) {
        self.coordinator = coordinator
        self.artworkCache = artworkCache
        self.commandTokens = Self.registerCommands(controller: coordinator, onHandled: { [weak self] in
            self?.updateNowPlaying()
        })
    }

    public func updateNowPlaying() {
        guard let coordinator else { return }
        let playback = coordinator.playback
        let infoCenter = MPNowPlayingInfoCenter.default()

        guard let track = playback.currentTrack else {
            infoCenter.nowPlayingInfo = nil
            infoCenter.playbackState = .stopped
            cachedArtworkHash = nil
            cachedMediaArtwork = nil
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
            if hash == cachedArtworkHash, let cached = cachedMediaArtwork {
                info[MPMediaItemPropertyArtwork] = cached
            } else {
                // Load MPMediaItemArtwork off the Main Thread to keep track switching instant
                let url = artworkCache.thumbnailURL(for: hash)
                let expectedTrackId = track.id
                cachedArtworkHash = hash
                cachedMediaArtwork = nil
                Task.detached(priority: .utility) { [weak self] in
                    let artwork = Self.makeArtwork(from: url)
                    await MainActor.run { [weak self] in
                        guard let self,
                              self.cachedArtworkHash == hash,
                              self.coordinator?.playback.currentTrack?.id == expectedTrackId else { return }
                        self.cachedMediaArtwork = artwork
                        if let artwork {
                            var updated = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                            updated[MPMediaItemPropertyArtwork] = artwork
                            MPNowPlayingInfoCenter.default().nowPlayingInfo = updated
                        }
                    }
                }
            }
        } else {
            cachedArtworkHash = nil
            cachedMediaArtwork = nil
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

    // Must be nonisolated: MPNowPlayingInfoCenter invokes requestHandler on its private background queue.
    nonisolated public static func makeArtwork(from url: URL) -> MPMediaItemArtwork? {
        guard let data = try? Data(contentsOf: url),
              let image = NSImage(data: data) else {
            return nil
        }
        return MPMediaItemArtwork(boundsSize: image.size) { _ in
            NSImage(data: data) ?? NSImage()
        }
    }

    // Must be nonisolated: MPRemoteCommandCenter invokes target blocks on a background queue.
    nonisolated private static func registerCommands(
        controller coordinator: PlayerCoordinator,
        onHandled: @escaping @Sendable @MainActor () -> Void
    ) -> [Any] {
        let center = MPRemoteCommandCenter.shared()

        let playTarget = center.playCommand.addTarget { [weak coordinator] _ in
            Task { @MainActor [weak coordinator] in
                guard let coord = coordinator else { return }
                if coord.playback.status == .paused {
                    coord.playback.resume()
                } else if coord.playback.status == .stopped, let track = coord.queue.currentTrack {
                    coord.playback.play(track: track)
                }
                onHandled()
            }
            return .success
        }

        let pauseTarget = center.pauseCommand.addTarget { [weak coordinator] _ in
            Task { @MainActor [weak coordinator] in
                coordinator?.playback.pause()
                onHandled()
            }
            return .success
        }

        let toggleTarget = center.togglePlayPauseCommand.addTarget { [weak coordinator] _ in
            Task { @MainActor [weak coordinator] in
                coordinator?.playback.togglePlayPause()
                onHandled()
            }
            return .success
        }

        let nextTarget = center.nextTrackCommand.addTarget { [weak coordinator] _ in
            Task { @MainActor [weak coordinator] in
                coordinator?.playNext()
                onHandled()
            }
            return .success
        }

        let prevTarget = center.previousTrackCommand.addTarget { [weak coordinator] _ in
            Task { @MainActor [weak coordinator] in
                coordinator?.playPrevious()
                onHandled()
            }
            return .success
        }

        let seekTarget = center.changePlaybackPositionCommand.addTarget { [weak coordinator] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let targetSeconds = posEvent.positionTime
            Task { @MainActor [weak coordinator] in
                coordinator?.playback.seek(to: targetSeconds)
                onHandled()
            }
            return .success
        }

        return [playTarget, pauseTarget, toggleTarget, nextTarget, prevTarget, seekTarget]
    }
}
