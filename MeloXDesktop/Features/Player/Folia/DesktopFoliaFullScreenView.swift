import SwiftUI

struct DesktopFoliaFullScreenView: View {
    @Environment(DesktopAppModel.self) private var model
    let onDismiss: () -> Void

    private var autoMixTransition: FoliaTrackTransitionContext? {
        guard let progress = model.player.autoMixTransitionProgress else { return nil }
        let incoming = model.player.autoMixIncomingSong
        let title = incoming?.name ?? model.player.autoMixIncomingSongName ?? ""
        guard !title.isEmpty || incoming != nil else { return nil }
        return FoliaTrackTransitionContext(
            incomingSongID: incoming?.id ?? -1,
            incomingTitle: title,
            incomingArtist: incoming?.artistText ?? "",
            incomingArtworkURL: incoming?.album?.artworkURL,
            progress: progress,
            isAutoMix: true
        )
    }

    private var playlistOptions: [FoliaPlaylistOption] {
        model.library.ownedPlaylists.map { playlist in
            FoliaPlaylistOption(
                id: playlist.id,
                name: playlist.name,
                trackCount: playlist.trackCount,
                artworkURL: playlist.artworkURL
            )
        }
    }

    var body: some View {
        let song = model.player.currentSong
        let lyrics = model.lyrics.lyrics

        FoliaStageView(
            songID: song?.id ?? 0,
            songTitle: song?.name ?? "",
            artistName: song?.artistText ?? "",
            artworkURL: song?.album?.artworkURL,
            duration: max(model.player.duration, TimeInterval(song?.durationMS ?? 0) / 1_000, 1),
            lines: lyrics,
            errorMessage: model.lyrics.errorMessage,
            isPlaying: model.player.isPlaying,
            isLoading: model.player.isLoading,
            lyricsAdvanceTime: model.settings.effectiveLyricsAdvanceTime(for: lyrics),
            preferences: model.settings.foliaLyrics,
            playbackTimeProvider: { date in
                model.player.estimatedProgress(at: date)
            },
            beatPulseProvider: { playbackTime in
                model.player.currentBeatTimeline?.vignettePulse(at: playbackTime) ?? 0
            },
            spectrumProvider: { (0, 0, 0, 0) },
            onTogglePlayback: { model.player.togglePlayback() },
            onPrevious: { Task { await model.player.previous() } },
            onNext: { Task { await model.player.next() } },
            onSeek: { seconds in model.player.seek(to: seconds) },
            isFavorite: song.map { model.library.contains(song: $0) } ?? false,
            onToggleFavorite: song.flatMap { s in s.id > 0 ? { model.library.toggle(song: s) } : nil },
            hasQueueTab: true,
            isLibraryLoggedIn: model.library.isLoggedIn,
            isLoadingPlaylists: model.library.phase == .loading,
            playlists: playlistOptions,
            onAddToPlaylistID: song.flatMap { s in
                guard s.id > 0 else { return nil }
                return { playlistID in
                    guard let playlist = model.library.ownedPlaylists.first(where: { $0.id == playlistID }) else { return }
                    try await model.library.add(song: s, to: playlist)
                }
            },
            onRefreshPlaylists: { await model.library.refresh(force: true) },
            volume: model.playbackVolume.volume,
            onSetVolume: { model.playbackVolume.setVolume($0) },
            autoMixTransition: autoMixTransition,
            onExit: onDismiss,
            queueContent: {
                DesktopQueueView(presentation: .foliaCard)
            }
        )
        .keepsScreenAwake(model.settings.foliaLyrics.keepsScreenAwake && model.player.isPlaying)
        .task(id: song?.id) {
            guard song?.isPodcastProgram != true, !model.player.isLoading else { return }
            await model.player.analyzeCurrentSongBeats()
        }
    }
}
