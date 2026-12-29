import SwiftUI
import UIKit

struct NowPlayingView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(PlayerStore.self) private var player
    @Environment(AppSettings.self) private var settings
    @Environment(LyricsStore.self) private var lyricsStore

    @State private var page: NowPlayingPage
    @State private var showsLyricsControls = true
    @State private var highlightedLyricID: LyricLine.ID?
    @State private var showsTextPVLandscapeSuggestion = false
    @State private var hasDisplayDivision = false
    @State private var viewportSize = CGSize.zero
    @State private var showsFullScreenLyrics = false
    @Namespace private var pageArtworkNamespace

    init(initialPage: NowPlayingPage = .artwork, initialFullScreenLyrics: Bool = false) {
        _page = State(initialValue: initialPage)
        #if DEBUG && targetEnvironment(simulator)
        if initialFullScreenLyrics || (MeloXDesignPreview.isEnabled && MeloXDesignPreview.initialFullScreenLyrics) {
            _showsFullScreenLyrics = State(initialValue: true)
        }
        #elseif DEBUG
        if initialFullScreenLyrics {
            _showsFullScreenLyrics = State(initialValue: true)
        }
        #endif
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if usesMonochromeLyricsBackground {
                    Color.black
                        .ignoresSafeArea()
                } else {
                    NowPlayingBackground(
                        artworkURL:
                            player.currentSong?
                                .album?
                                .artworkURL,
                        beatTimeline:
                            player.currentBeatTimeline,
                        isBehindLyrics:
                            isShowingLyrics
                    )
                }

                if let song = player.currentSong {
                    if showsFullScreenLyrics, !song.isPodcastProgram {
                        fullScreenLyrics(for: song)
                    } else if usesExpandedLayout {
                        NowPlayingTabletView(
                            page: $page,
                            song: song,
                            hasDisplayDivision: hasDisplayDivision,
                            lyrics: lyrics,
                            lyricError: lyricError,
                            highlightedLyricID: highlightedLyricID,
                            artworkNamespace: pageArtworkNamespace,
                            onDismiss: { dismiss() },
                            onExpandLyrics: enterFullScreenLyrics,
                            onLyricsContentPrepared: {}
                        )
                    } else if usesFullScreenTextPV {
                        TextPVFullScreenPlayerView(
                            page: $page,
                            showsControls: $showsLyricsControls,
                            song: song,
                            lyrics: lyrics,
                            errorMessage: lyricError,
                            highlightedLyricID: highlightedLyricID,
                            onDismiss: { dismiss() },
                            onToggleInterface: toggleLyricsControls
                        )
                        .transition(.opacity)
                    } else {
                        NowPlayingCompactTabView(
                            page: $page,
                            song: song,
                            lyrics: lyrics,
                            lyricError: lyricError,
                            highlightedLyricID: highlightedLyricID,
                            artworkNamespace: pageArtworkNamespace,
                            onDismiss: { dismiss() },
                            onExpandLyrics: enterFullScreenLyrics,
                            onLyricsContentPrepared: {}
                        )
                    }
                } else {
                    ContentUnavailableView("ui.player.no_current_song", systemImage: "music.note")
                        .foregroundStyle(.white)
                }

                if usesFullScreenTextPV,
                   showsTextPVLandscapeSuggestion,
                   proxy.size.width <= proxy.size.height {
                    Label("ui.text_pv.landscape_recommended", systemImage: "rectangle.landscape.rotate")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(.regularMaterial, in: .capsule)
                        .shadow(color: .black.opacity(0.24), radius: 12, y: 5)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .safeAreaPadding(.top, 58)
                        .accessibilityLabel("ui.text_pv.landscape_recommended")
                }
            }
            .overlay(alignment: .top) {
                VStack(spacing: 8) {
                    if let toast = player.modeFeedbackToast {
                        NowPlayingModeToastView(toast: toast)
                            .allowsHitTesting(false)
                            .transition(
                                accessibilityReduceMotion
                                    ? .opacity
                                    : .move(edge: .top)
                                        .combined(with: .opacity)
                                        .combined(with: .scale(scale: 0.92))
                            )
                    }

                    if player.isKaraokeEnabled && player.karaokeStatus.isPreparing {
                        KaraokePreparationToastView(
                            status: player.karaokeStatus,
                            onCancel: { player.cancelKaraokePreparation() }
                        )
                        .transition(
                            accessibilityReduceMotion
                                ? .opacity
                                : .move(edge: .top)
                                    .combined(with: .opacity)
                                    .combined(with: .scale(scale: 0.94))
                        )
                    }
                }
                .safeAreaPadding(.top, topToastPadding)
                .zIndex(50)
            }
            .animation(
                accessibilityReduceMotion
                    ? .easeInOut(duration: 0.18)
                    : .spring(response: 0.34, dampingFraction: 0.82),
                value: player.modeFeedbackToast?.id
            )
            .animation(
                accessibilityReduceMotion
                    ? .easeInOut(duration: 0.18)
                    : .spring(response: 0.34, dampingFraction: 0.82),
                value: player.isKaraokeEnabled && player.karaokeStatus.isPreparing
            )
        }
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            viewportSize = size
        }
        .onGeometryChange(for: Bool.self) { proxy in
            if #available(iOS 27.1, *) {
                // Keep the inner-display layout stable while the fold flattens.
                !proxy.reservedRegions(kind: .division, options: .includeInactive).isEmpty
            } else {
                false
            }
        } action: { hasDivision in
            hasDisplayDivision = hasDivision
        }
        .background {
            NowPlayingLyricSynchronizer(
                lyrics: lyrics,
                highlightedLyricID: $highlightedLyricID
            )
        }
        .keepsScreenAwake(keepsPlayerScreenAwake)
        .preferredColorScheme(.dark)
        .task(id: beatAnalysisTaskID) {
            await loadBeatTimeline()
        }
        .task(id: usesFullScreenTextPV) {
            guard usesFullScreenTextPV else {
                showsTextPVLandscapeSuggestion = false
                return
            }

            withAnimation(accessibilityReduceMotion ? nil : .smooth(duration: 0.25)) {
                showsTextPVLandscapeSuggestion = true
            }
            do {
                try await Task.sleep(for: .seconds(3.2))
            } catch {
                return
            }
            withAnimation(accessibilityReduceMotion ? nil : .easeOut(duration: 0.2)) {
                showsTextPVLandscapeSuggestion = false
            }
        }
        .onChange(of: page) { _, newPage in
            showsLyricsControls = true
            guard settings.rememberNowPlayingPage else { return }
            settings.rememberedNowPlayingPage = newPage.rawValue
        }
        .onChange(of: settings.lyricsStyle) {
            showsLyricsControls = true
        }
        .onChange(of: usesExpandedLayout) {
            showsLyricsControls = true
        }
        .onAppear {
            resetPodcastPageIfNeeded()
        }
        .onDisappear {
            player.dismissModeToast()
        }
        .task(id: player.modeFeedbackToast?.id) {
            guard let toast = player.modeFeedbackToast else { return }
            let duration: Duration = toast.tone == .warning
                ? .milliseconds(2600)
                : .milliseconds(1800)
            do {
                try await Task.sleep(for: duration)
            } catch {
                return
            }
            player.dismissModeToast(id: toast.id)
        }
        .onChange(of: player.currentSong?.id) {
            resetPodcastPageIfNeeded()
        }
    }

    private var beatAnalysisTaskID: NowPlayingBeatAnalysisTaskID {
        NowPlayingBeatAnalysisTaskID(
            songID: player.currentSong?.id,
            isPlaybackReady: !player.isLoading,
            isEnabled:
                (
                    (settings.playerBackgroundStyle == .flowingLight
                        && settings.playerBackgroundBeatEffectsEnabled)
                    || (settings.fullScreenLyricsStyle == .folia
                        && (showsFullScreenLyrics || (isShowingLyrics && !usesExpandedLayout)))
                )
                    && player.currentSong?.isPodcastProgram != true
        )
    }

    private func loadBeatTimeline() async {
        let taskID = beatAnalysisTaskID
        guard taskID.isEnabled else {
            player.clearCurrentSongBeatAnalysis()
            return
        }
        guard taskID.isPlaybackReady, taskID.songID != nil else {
            return
        }

        await player.analyzeCurrentSongBeats()
    }

    private func resetPodcastPageIfNeeded() {
        guard player.currentSong?.isPodcastProgram == true else {
            return
        }
        showsFullScreenLyrics = false
        if page == .lyrics {
            page = usesExpandedLayout ? .queue : .artwork
        }
    }

    @ViewBuilder
    private func fullScreenLyrics(for song: Song) -> some View {
        if settings.lyricsStyle == .textPV {
            TextPVFullScreenPlayerView(
                page: $page,
                showsControls: $showsLyricsControls,
                song: song,
                lyrics: lyrics,
                errorMessage: lyricError,
                highlightedLyricID: highlightedLyricID,
                onDismiss: { showsFullScreenLyrics = false },
                onToggleInterface: toggleLyricsControls
            )
        } else if settings.fullScreenLyricsStyle == .folia {
            FoliaFullScreenPlayerView(
                song: song,
                lyrics: lyrics,
                errorMessage: lyricError,
                onSwitchToSkyline: {
                    withAnimation(accessibilityReduceMotion ? nil : .smooth(duration: 0.35)) {
                        settings.fullScreenLyricsStyle = .skyline
                    }
                },
                onDismiss: { showsFullScreenLyrics = false }
            )
        } else {
            let skylineAutoMix: FoliaTrackTransitionContext? = {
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
            }()
            SkylineLyricsView(
                songID: song.id,
                songTitle: song.name,
                artistName: song.artistText,
                artworkURL: song.album?.artworkURL,
                lyrics: lyrics,
                errorMessage: lyricError,
                highlightedLyricID: highlightedLyricID,
                autoMixTransition: skylineAutoMix,
                onSelectFoliaMode: { mode in
                    settings.foliaLyrics.mode = mode
                    withAnimation(accessibilityReduceMotion ? nil : .smooth(duration: 0.35)) {
                        settings.fullScreenLyricsStyle = .folia
                    }
                },
                onExit: { showsFullScreenLyrics = false }
            )
        }
    }

    private var isShowingLyrics: Bool {
        guard player.currentSong?.isPodcastProgram != true else { return false }
        return usesExpandedLayout ? page != .queue : page == .lyrics
    }

    private var hidesLyricsControls: Bool {
        (showsFullScreenLyrics || page == .lyrics) && !showsLyricsControls
    }

    private var lyrics: [LyricLine] {
        lyricsStore.lyrics
    }

    private var lyricError: String? {
        lyricsStore.errorMessage
    }

    private var keepsPlayerScreenAwake: Bool {
        switch settings.playerScreenAwakeMode {
        case .disabled:
            false
        case .player:
            true
        case .lyrics:
            isShowingLyrics || showsFullScreenLyrics
        case .hiddenLyricsInterface:
            hidesLyricsControls
        }
    }

    private var usesFullScreenTextPV: Bool {
        settings.lyricsStyle == .textPV
            && (showsFullScreenLyrics || (!usesExpandedLayout && page == .lyrics))
    }

    private var topToastPadding: CGFloat {
        let showsCompactHeader = !usesExpandedLayout
            && !showsFullScreenLyrics
            && !usesFullScreenTextPV
            && page != .artwork
        return showsCompactHeader ? 108 : 54
    }

    private var usesExpandedLayout: Bool {
        hasDisplayDivision
            || (viewportSize.width >= 700 && viewportSize.height >= 500)
    }

    private var usesMonochromeLyricsBackground: Bool {
        (isShowingLyrics && settings.lyricsStyle.usesMonochromePlayerBackground)
            || (showsFullScreenLyrics
                && settings.lyricsStyle != .textPV
                && settings.fullScreenLyricsStyle == .folia)
    }

    private func enterFullScreenLyrics() {
        showsLyricsControls = true
        showsFullScreenLyrics = true
    }

    private func toggleLyricsControls() {
        withAnimation(
            accessibilityReduceMotion
                ? nil
                : .smooth(duration: 0.3)
        ) {
            showsLyricsControls.toggle()
        }
    }
}

private struct NowPlayingBeatAnalysisTaskID: Equatable {
    let songID: Int?
    let isPlaybackReady: Bool
    let isEnabled: Bool
}
