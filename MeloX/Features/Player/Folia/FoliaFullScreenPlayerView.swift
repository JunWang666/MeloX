import SwiftUI

struct FoliaFullScreenPlayerView: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(PlayerStore.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(LyricsStore.self) private var lyricsStore
    @Environment(AppSettings.self) private var settings
    #if DEBUG
    @Environment(\.previewFoliaPlayerExpanded) private var previewFoliaPlayerExpanded
    #endif

    let song: Song
    let lyrics: [LyricLine]
    let errorMessage: String?
    var onSwitchToSkyline: (() -> Void)? = nil
    let onDismiss: () -> Void

    @Namespace private var queueArtworkNamespace
    @State private var isObservingAudioSpectrum = false

    private var needsAudioSpectrum: Bool {
        player.isPlaying && scenePhase == .active && !accessibilityReduceMotion
    }

    private var initiallyExpanded: Bool {
        #if DEBUG
        if previewFoliaPlayerExpanded { return true }
        #endif
        #if DEBUG && targetEnvironment(simulator)
        return MeloXDesignPreview.isEnabled
            && ProcessInfo.processInfo.environment["MELOX_UI_FOLIA_EXPANDED"] == "1"
        #else
        return false
        #endif
    }

    private var autoMixTransition: FoliaTrackTransitionContext? {
        guard let progress = player.autoMixTransitionProgress else { return nil }
        let incoming = player.autoMixIncomingSong
        let title = incoming?.name ?? player.autoMixIncomingSongName ?? ""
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
        library.ownedPlaylists.map { playlist in
            FoliaPlaylistOption(
                id: playlist.id,
                name: playlist.name,
                trackCount: playlist.trackCount,
                artworkURL: playlist.artworkURL
            )
        }
    }

    var body: some View {
        FoliaStageView(
            songID: song.id,
            songTitle: song.name,
            artistName: song.artistText,
            artworkURL: song.album?.artworkURL,
            duration: max(player.duration, TimeInterval(song.durationMS) / 1_000, 1),
            lines: lyrics,
            errorMessage: errorMessage,
            isPlaying: player.isPlaying,
            isLoading: player.isLoading,
            lyricsAdvanceTime: settings.effectiveLyricsAdvanceTime(for: lyrics),
            preferences: settings.foliaLyrics,
            preferredVisualizerFPS: min(Double(settings.lyricsRefreshRate.rawValue), 60),
            playbackTimeProvider: { date in
                player.estimatedProgress(at: date)
            },
            beatPulseProvider: { playbackTime in
                player.currentBeatTimeline?.vignettePulse(at: playbackTime) ?? 0
            },
            spectrumProvider: {
                let s = player.currentAudioSpectrum
                return (s.low, s.mid, s.high, s.overall)
            },
            onTogglePlayback: { player.togglePlayback() },
            onPrevious: { Task { await player.previous() } },
            onNext: { Task { await player.next() } },
            onSeek: { seconds in player.seek(to: seconds) },
            isFavorite: library.contains(song: song),
            onToggleFavorite: (song.id > 0 && !song.isPodcastProgram)
                ? { library.toggle(song: song) }
                : nil,
            hasQueueTab: true,
            isLibraryLoggedIn: library.isLoggedIn,
            isLoadingPlaylists: library.phase == .loading,
            playlists: playlistOptions,
            onAddToPlaylistID: (song.id > 0 && !song.isPodcastProgram)
                ? { playlistID in
                    guard let playlist = library.ownedPlaylists.first(where: { $0.id == playlistID }) else { return }
                    try await library.add(song: song, to: playlist)
                }
                : nil,
            onRefreshPlaylists: { await library.refresh(force: true) },
            volume: settings.playerVolumeControlMode == .independent ? player.volume : nil,
            onSetVolume: settings.playerVolumeControlMode == .independent
                ? { player.setVolume($0) }
                : nil,
            usesSystemVolumeSlider: settings.playerVolumeControlMode == .system,
            onSwitchFullScreenStyle: onSwitchToSkyline,
            initialPlayerExpanded: initiallyExpanded,
            autoMixTransition: autoMixTransition,
            onExit: onDismiss,
            queueContent: {
                NowPlayingQueuePage(
                    song: song,
                    presentation: .tablet,
                    artworkNamespace: queueArtworkNamespace,
                    isActive: true,
                    usesArtworkTransition: false,
                    showsSongHeader: false,
                    isCompactCard: true
                )
            }
        )
        .keepsScreenAwake(settings.foliaLyrics.keepsScreenAwake)
        .onChange(of: needsAudioSpectrum, initial: true) { _, shouldObserve in
            updateAudioSpectrumObservation(shouldObserve)
        }
        .onDisappear {
            updateAudioSpectrumObservation(false)
        }
    }

    private func updateAudioSpectrumObservation(_ shouldObserve: Bool) {
        guard shouldObserve != isObservingAudioSpectrum else { return }
        isObservingAudioSpectrum = shouldObserve
        if shouldObserve {
            player.beginAudioSpectrumObservation()
        } else {
            player.endAudioSpectrumObservation()
        }
    }
}
