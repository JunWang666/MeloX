import SwiftUI

struct ExternalDisplayLyricsView: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(PlayerStore.self) private var player
    @Environment(LyricsStore.self) private var lyricsStore
    @Environment(AppSettings.self) private var settings

    @State private var highlightedLyricID: LyricLine.ID?
    @State private var isObservingAudioSpectrum = false

    private var currentSong: Song? {
        player.currentSong
    }

    private var resolvedLyrics: [LyricLine] {
        guard let song = currentSong else { return [] }
        if lyricsStore.songID == song.id {
            return lyricsStore.lyrics
        }
        return lyricsStore.preloadedLyrics(for: song.id) ?? []
    }

    private var needsAudioSpectrum: Bool {
        guard let song = currentSong, !song.isPodcastProgram else { return false }
        return settings.lyricsStyle != .textPV
            && settings.fullScreenLyricsStyle == .folia
            && player.isPlaying
            && !accessibilityReduceMotion
    }

    private var beatAnalysisTaskID: ExternalBeatTaskID {
        ExternalBeatTaskID(
            songID: currentSong?.id,
            isPlaybackReady: !player.isLoading,
            isEnabled: settings.lyricsStyle != .textPV
                && settings.fullScreenLyricsStyle == .folia
                && currentSong?.isPodcastProgram != true
        )
    }

    private var upcomingTrack: FoliaUpcomingTrack? {
        guard let song = currentSong else { return nil }
        let candidate: Song? = {
            if let incoming = player.autoMixIncomingSong, incoming.id != song.id {
                return incoming
            }
            return player.nextUpcomingSong
        }()
        guard let nextSong = candidate,
              !nextSong.isPodcastProgram,
              nextSong.id != song.id else {
            return nil
        }
        let nextLines = lyricsStore.preloadedLyrics(for: nextSong.id) ?? []
        let isAutoMix = player.autoMixIncomingSong?.id == nextSong.id && player.autoMixTransitionProgress != nil
        return FoliaUpcomingTrack(
            songID: nextSong.id,
            title: nextSong.name,
            artist: nextSong.artistText,
            artworkURL: nextSong.album?.artworkURL,
            duration: max(TimeInterval(nextSong.durationMS) / 1_000, 1),
            lines: nextLines,
            lyricsAdvanceTime: settings.effectiveLyricsAdvanceTime(for: nextLines),
            autoMixProgress: isAutoMix ? player.autoMixTransitionProgress : nil,
            autoMixIncomingStartTime: isAutoMix ? player.autoMixIncomingStartTime : nil,
            autoMixDuration: isAutoMix ? player.autoMixTransitionDuration : nil
        )
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let song = currentSong, !song.isPodcastProgram {
                if settings.lyricsStyle == .textPV {
                    TextPVLyricsView(
                        lyrics: resolvedLyrics,
                        errorMessage: lyricsStore.errorMessage,
                        highlightedLyricID: highlightedLyricID,
                        onToggleInterface: {}
                    )
                } else if settings.fullScreenLyricsStyle == .folia {
                    FoliaStageView(
                        songID: song.id,
                        songTitle: song.name,
                        artistName: song.artistText,
                        artworkURL: song.album?.artworkURL,
                        duration: max(player.duration, TimeInterval(song.durationMS) / 1_000, 1),
                        lines: resolvedLyrics,
                        errorMessage: lyricsStore.errorMessage,
                        isPlaying: player.isPlaying,
                        isLoading: player.isLoading,
                        lyricsAdvanceTime: settings.effectiveLyricsAdvanceTime(for: resolvedLyrics),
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
                        onTogglePlayback: {},
                        onPrevious: {},
                        onNext: {},
                        onSeek: { _ in },
                        hasQueueTab: false,
                        upcomingTrack: upcomingTrack,
                        showsInteractiveHUD: false,
                        ignoresScenePhasePause: true,
                        onExit: {},
                        queueContent: { EmptyView() }
                    )
                } else {
                    SkylineLyricsView(
                        songID: song.id,
                        songTitle: song.name,
                        artistName: song.artistText,
                        artworkURL: song.album?.artworkURL,
                        lyrics: resolvedLyrics,
                        errorMessage: lyricsStore.errorMessage,
                        highlightedLyricID: highlightedLyricID,
                        showsControls: false,
                        onExit: {}
                    )
                }
            } else if let song = currentSong {
                FoliaInterludeHeroView(
                    songTitle: song.name,
                    artistName: song.artistText,
                    artworkURL: song.album?.artworkURL,
                    upcomingLineText: nil,
                    palette: .fallback,
                    visualTime: 0,
                    progress: nil,
                    audio: .zero,
                    prefersSerif: settings.foliaLyrics.prefersSerifTypography,
                    reduceMotion: accessibilityReduceMotion
                )
            } else {
                standbyView
            }
        }
        .ignoresSafeArea()
        .background {
            NowPlayingLyricSynchronizer(
                lyrics: resolvedLyrics,
                highlightedLyricID: $highlightedLyricID
            )
        }
        .task(id: beatAnalysisTaskID) {
            guard beatAnalysisTaskID.isEnabled,
                  beatAnalysisTaskID.isPlaybackReady,
                  beatAnalysisTaskID.songID != nil else {
                return
            }
            await player.analyzeCurrentSongBeats()
        }
        .onChange(of: needsAudioSpectrum, initial: true) { _, shouldObserve in
            updateAudioSpectrumObservation(shouldObserve)
        }
        .onDisappear {
            updateAudioSpectrumObservation(false)
        }
    }

    private var standbyView: some View {
        VStack(spacing: 18) {
            Image(systemName: "music.note")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(.white.opacity(0.45))

            Text("ui.external_display_lyrics.standby")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.68))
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

private struct ExternalBeatTaskID: Equatable {
    let songID: Int?
    let isPlaybackReady: Bool
    let isEnabled: Bool
}
