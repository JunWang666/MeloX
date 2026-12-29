import Foundation
import Observation

@MainActor
final class DesktopLyricsSynchronizer {
    private let player: PlayerStore
    private let settings: AppSettings
    private let lyrics: LyricsStore
    private var currentRequest: Request?
    private var currentPreloadRequest: PreloadRequest?
    private var synchronizationTask: Task<Void, Never>?

    init(player: PlayerStore, settings: AppSettings, lyrics: LyricsStore) {
        self.player = player
        self.settings = settings
        self.lyrics = lyrics
        observeChanges()
    }

    deinit {
        synchronizationTask?.cancel()
    }

    private func cacheTag(
        preference: LyricSourcePreference,
        amllEnabled: Bool,
        qqMusicEnabled: Bool,
        customSource: CustomLyricsSource?
    ) -> String {
        let customID = preference == .custom ? (customSource?.id.uuidString ?? "none") : ""
        return "\(preference.rawValue)|\(amllEnabled)|\(qqMusicEnabled)|\(customID)"
    }

    private func observeChanges() {
        let player = self.player
        let (request, preloadRequest) = withObservationTracking {
            let customSource = settings.lyricsSourcePreference == .custom ? settings.customLyrics.selected : nil
            let tag = cacheTag(
                preference: settings.lyricsSourcePreference,
                amllEnabled: settings.lyricsAMLLSourceEnabled,
                qqMusicEnabled: settings.lyricsQQMusicSourceEnabled,
                customSource: customSource
            )
            let upcoming = player.autoMixIncomingSong ?? player.nextUpcomingSong
            return (
                Request(
                    songID: player.currentSong?.id,
                    sourcePreference: settings.lyricsSourcePreference,
                    amllEnabled: settings.lyricsAMLLSourceEnabled,
                    qqMusicEnabled: settings.lyricsQQMusicSourceEnabled,
                    customSource: customSource
                ),
                PreloadRequest(songID: upcoming?.id, cacheTag: tag)
            )
        } onChange: { [weak self] in
            // Re-arm after the observed property has finished changing.
            Task { @MainActor [weak self] in
                self?.observeChanges()
            }
        }

        if request != currentRequest {
            currentRequest = request
            synchronizationTask?.cancel()

            let song = player.currentSong
            let lyricSong = song?.isPodcastProgram == true ? nil : song
            let lyrics = self.lyrics
            let tag = preloadRequest.cacheTag
            synchronizationTask = Task {
                guard !Task.isCancelled else { return }
                await lyrics.load(for: lyricSong, cacheTag: tag)
                guard !Task.isCancelled else { return }
                player.setNowPlayingLyrics(lyrics.lyrics, for: lyricSong?.id)
                lyrics.preload(
                    for: player.autoMixIncomingSong ?? player.nextUpcomingSong,
                    cacheTag: tag
                )
            }
        }

        if preloadRequest != currentPreloadRequest {
            currentPreloadRequest = preloadRequest
            lyrics.preload(
                for: player.autoMixIncomingSong ?? player.nextUpcomingSong,
                cacheTag: preloadRequest.cacheTag
            )
        }
    }

    private struct Request: Equatable {
        let songID: Int?
        let sourcePreference: LyricSourcePreference
        let amllEnabled: Bool
        let qqMusicEnabled: Bool
        let customSource: CustomLyricsSource?
    }

    private struct PreloadRequest: Equatable {
        let songID: Int?
        let cacheTag: String
    }
}
