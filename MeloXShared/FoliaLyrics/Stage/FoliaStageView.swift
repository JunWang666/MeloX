import CoreGraphics
import SwiftUI

struct FoliaStageView<QueueContent: View>: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var accessibilityVoiceOverEnabled
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    #endif

    let songID: Int
    let songTitle: String
    let artistName: String
    let artworkURL: URL?
    let duration: TimeInterval
    let lines: [LyricLine]
    let errorMessage: String?
    let isPlaying: Bool
    let isLoading: Bool
    let lyricsAdvanceTime: TimeInterval
    @Bindable var preferences: FoliaLyricsPreferences
    var preferredVisualizerFPS: Double = 60
    let playbackTimeProvider: (Date) -> TimeInterval
    let beatPulseProvider: (TimeInterval) -> Double
    let spectrumProvider: () -> (low: Float, mid: Float, high: Float, overall: Float)
    let onTogglePlayback: () -> Void
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onSeek: (TimeInterval) -> Void
    var isFavorite: Bool = false
    var onToggleFavorite: (() -> Void)? = nil
    var hasQueueTab: Bool = true
    var isLibraryLoggedIn: Bool = false
    var isLoadingPlaylists: Bool = false
    var playlists: [FoliaPlaylistOption] = []
    var onAddToPlaylistID: ((Int) async throws -> Void)? = nil
    var onRefreshPlaylists: (() async -> Void)? = nil
    var volume: Double? = nil
    var onSetVolume: ((Double) -> Void)? = nil
    var usesSystemVolumeSlider: Bool = false
    var onSwitchFullScreenStyle: (() -> Void)? = nil
    var initialPlayerExpanded: Bool = false
    var autoMixTransition: FoliaTrackTransitionContext? = nil
    let onExit: () -> Void
    @ViewBuilder var queueContent: () -> QueueContent

    @State private var document: FoliaLyricDocument = .empty()
    @State private var sourcePalette: FoliaThemePalette = .fallback
    @State private var targetPalette: FoliaThemePalette = .fallback
    @State private var incomingThemePalette: FoliaThemePalette?
    @State private var incomingThemeArtworkURL: URL?
    @State private var paletteTransitionStart: Date?
    @State private var coverImage: CGImage?
    @State private var previousSongID: Int?
    @State private var handoffTransition: FoliaTrackTransitionContext?
    @State private var handoffGeneration = 0
    @State private var wasAutoMixActive = false
    @State private var controlsVisible = true
    @State private var hudActivityToken = 0
    @State private var isScrubbing = false
    @State private var isPlayerExpanded = false
    @State private var seekRevision = 0
    @State private var visualClockOrigin = Date()
    @State private var isLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var thermalState = ProcessInfo.processInfo.thermalState

    private var displayedTransition: FoliaTrackTransitionContext? {
        autoMixTransition ?? handoffTransition
    }

    private var incomingBlendPalette: FoliaThemePalette? {
        guard let autoMixTransition,
              autoMixTransition.incomingArtworkURL == incomingThemeArtworkURL else {
            return nil
        }
        return incomingThemePalette
    }

    private var incomingBlendProgress: Double? {
        autoMixTransition?.progress
    }

    private var transitionDisplayPalette: FoliaThemePalette {
        if let incoming = incomingBlendPalette, let raw = incomingBlendProgress {
            let t = FoliaDeterministicRandom.easeInOutCubic(FoliaDeterministicRandom.clamped(raw, to: 0...1))
            return FoliaThemePalette.lerp(targetPalette, incoming, t: t)
        }
        return targetPalette
    }

    private var paletteTransitionDuration: TimeInterval { 0.85 }
    private var hudAutoHideDelay: TimeInterval { 6.0 }

    private var effectiveLuminanceReduced: Bool {
        #if os(iOS)
        isLuminanceReduced
        #else
        false
        #endif
    }

    private var isReducedQuality: Bool {
        isLowPowerModeEnabled || thermalState == .serious || thermalState == .critical
    }

    private var suppressParticles: Bool {
        thermalState == .critical
    }

    private var backdropInterval: TimeInterval {
        if accessibilityReduceMotion { return 0.5 }
        if thermalState == .critical || !isPlaying { return 0.85 / 12.0 }
        if isLowPowerModeEnabled || thermalState == .serious { return 0.85 / 15.0 }
        return 0.85 / 20.0
    }

    private var pausesBackdrop: Bool {
        scenePhase != .active || effectiveLuminanceReduced || (!isPlaying && accessibilityReduceMotion)
    }

    private var visualizerInterval: TimeInterval {
        if accessibilityReduceMotion { return 0.5 }
        if thermalState == .critical { return 0.85 / 15.0 }
        if isLowPowerModeEnabled || thermalState == .serious { return 0.85 / 30.0 }
        let cappedFPS = min(max(preferredVisualizerFPS, 24), 60)
        return 0.85 / cappedFPS
    }

    private var pausesVisualizer: Bool {
        scenePhase != .active || effectiveLuminanceReduced || !isPlaying
    }

    var body: some View {
        ZStack {
            // Tier 2: Visualizer layer (pauses completely when paused/backgrounded)
            FoliaVisualizerStageLayer(
                songTitle: songTitle,
                artistName: artistName,
                artworkURL: artworkURL,
                errorMessage: errorMessage,
                isPlaying: isPlaying,
                lyricsAdvanceTime: lyricsAdvanceTime,
                document: document,
                sourcePalette: sourcePalette,
                targetPalette: targetPalette,
                incomingPalette: incomingBlendPalette,
                incomingBlendProgress: incomingBlendProgress,
                paletteTransitionStart: paletteTransitionStart,
                paletteTransitionDuration: paletteTransitionDuration,
                coverImage: coverImage,
                visualClockOrigin: visualClockOrigin,
                interval: visualizerInterval,
                isPaused: pausesVisualizer,
                seekRevision: seekRevision,
                preferences: preferences,
                playbackTimeProvider: playbackTimeProvider,
                beatPulseProvider: beatPulseProvider,
                spectrumProvider: spectrumProvider,
                onSeek: onSeek
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .opacity(displayedTransition != nil ? 0.36 : 1.0)
            .scaleEffect(displayedTransition != nil && !accessibilityReduceMotion ? 0.97 : 1.0)
            .animation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.42), value: displayedTransition != nil)
            .allowsHitTesting(false)

            // Tier 3: Subtitle overlay layer (4 Hz while playing, 0 Hz while paused)
            FoliaSubtitleStageLayer(
                isPlaying: isPlaying,
                lyricsAdvanceTime: lyricsAdvanceTime,
                document: document,
                targetPalette: transitionDisplayPalette,
                isPaused: pausesVisualizer,
                seekRevision: seekRevision,
                preferences: preferences,
                playbackTimeProvider: playbackTimeProvider
            )
            .opacity((isPlayerExpanded || displayedTransition != nil) ? 0.10 : 1)
            .animation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.28), value: isPlayerExpanded || displayedTransition != nil)
            .allowsHitTesting(false)

            // Continuous cover/title transition card for AutoMix crossfades and track switches
            if let transition = displayedTransition {
                let upcomingLine = transition.isAutoMix ? nil : document.lines.first(where: \.hasReadableText)?.text
                FoliaTrackTransitionCard(
                    context: transition,
                    palette: transitionDisplayPalette,
                    upcomingLineText: upcomingLine,
                    prefersSerif: preferences.prefersSerifTypography,
                    reduceMotion: accessibilityReduceMotion
                )
                .id(transition.incomingSongID)
                .transition(
                    accessibilityReduceMotion
                        ? .opacity
                        : .asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.94)),
                            removal: .opacity.combined(with: .scale(scale: 1.04))
                        )
                )
                .zIndex(5)
                .allowsHitTesting(false)
            }

            // Dedicated static tap layer outside all TimelineViews so taps never drop.
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
                .contentShape(.rect)
                .onTapGesture {
                    toggleControls()
                }

            // Static 0 Hz HUD controls layer
            FoliaHUDControlsView(
                songID: songID,
                songTitle: songTitle,
                artistName: artistName,
                artworkURL: artworkURL,
                accentColor: targetPalette.accentColor,
                isPlaying: isPlaying,
                isLoading: isLoading,
                isControlsVisible: controlsVisible,
                duration: max(duration, document.duration),
                preferences: preferences,
                isScrubbing: $isScrubbing,
                isPlayerExpanded: $isPlayerExpanded,
                playbackTimeProvider: playbackTimeProvider,
                onUserActivity: registerHUDActivity,
                onTogglePlayback: onTogglePlayback,
                onPrevious: onPrevious,
                onNext: onNext,
                onSeek: { seconds in
                    onSeek(seconds)
                    seekRevision &+= 1
                },
                isFavorite: isFavorite,
                onToggleFavorite: onToggleFavorite,
                hasQueueTab: hasQueueTab,
                isLibraryLoggedIn: isLibraryLoggedIn,
                isLoadingPlaylists: isLoadingPlaylists,
                playlists: playlists,
                onAddToPlaylistID: onAddToPlaylistID,
                onRefreshPlaylists: onRefreshPlaylists,
                volume: volume,
                onSetVolume: onSetVolume,
                usesSystemVolumeSlider: usesSystemVolumeSlider,
                onSwitchFullScreenStyle: onSwitchFullScreenStyle,
                onExit: onExit,
                queueContent: queueContent
            )
            .opacity(controlsVisible ? 1 : 0)
            .allowsHitTesting(controlsVisible)
            .accessibilityHidden(!controlsVisible)
            .animation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.25), value: controlsVisible)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if preferences.mode.usesSharedBackdrop {
                // Tier 1: Low-frequency full-bleed backdrop layer (12–20 FPS)
                FoliaBackdropStageLayer(
                    isPlaying: isPlaying,
                    lyricsAdvanceTime: lyricsAdvanceTime,
                    document: document,
                    sourcePalette: sourcePalette,
                    targetPalette: targetPalette,
                    incomingPalette: incomingBlendPalette,
                    incomingBlendProgress: incomingBlendProgress,
                    paletteTransitionStart: paletteTransitionStart,
                    paletteTransitionDuration: paletteTransitionDuration,
                    coverImage: coverImage,
                    visualClockOrigin: visualClockOrigin,
                    interval: backdropInterval,
                    isPaused: pausesBackdrop,
                    isReducedQuality: isReducedQuality,
                    suppressParticles: suppressParticles,
                    seekRevision: seekRevision,
                    preferences: preferences,
                    playbackTimeProvider: playbackTimeProvider,
                    beatPulseProvider: beatPulseProvider,
                    spectrumProvider: spectrumProvider
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)
            } else {
                Color.black
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            rebuildDocument()
            previousSongID = songID
            if initialPlayerExpanded, !isPlayerExpanded {
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    isPlayerExpanded = true
                }
            }
            scheduleHUDAutoHide()
        }
        .onChange(of: autoMixTransition != nil) { _, active in
            if active {
                wasAutoMixActive = true
            }
        }
        .onChange(of: songID) { oldID, newID in
            rebuildDocument()
            registerHUDActivity()
            let priorID = previousSongID ?? oldID
            previousSongID = newID
            if priorID != 0, newID != 0, priorID != newID {
                let followedAutoMix = wasAutoMixActive || (autoMixTransition?.incomingSongID == newID)
                wasAutoMixActive = false
                triggerHandoffTransition(
                    songID: newID,
                    title: songTitle,
                    artist: artistName,
                    artworkURL: artworkURL,
                    followedAutoMix: followedAutoMix
                )
            }
        }
        .task(id: handoffGeneration) {
            guard handoffTransition != nil else { return }
            let nowTime = max(0, playbackTimeProvider(Date()) + lyricsAdvanceTime)
            let alreadyStartedLyrics = !document.isEmpty && FoliaRuntimeState.resolve(document: document, at: nowTime).activeLine != nil
            let holdDuration: TimeInterval
            if handoffTransition?.isAutoMix == true {
                holdDuration = 0.8
            } else if alreadyStartedLyrics {
                holdDuration = 0.9
            } else {
                holdDuration = 1.6
            }
            do {
                try await Task.sleep(for: .seconds(holdDuration))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            withAnimation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.45)) {
                handoffTransition = nil
            }
        }
        .task(id: autoMixTransition?.incomingArtworkURL) {
            await preloadIncomingArtworkTheme()
        }
        .onChange(of: lines) {
            rebuildDocument()
        }
        .onChange(of: duration) {
            rebuildDocument()
        }
        .onChange(of: preferences.mode) {
            if controlsVisible {
                scheduleHUDAutoHide()
            }
        }
        .onChange(of: preferences.backgroundStyle) {
            if controlsVisible {
                scheduleHUDAutoHide()
            }
        }
        .onChange(of: isPlayerExpanded) { _, expanded in
            if !expanded && controlsVisible {
                scheduleHUDAutoHide()
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: Notification.Name.NSProcessInfoPowerStateDidChange)
        ) { _ in
            isLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onReceive(
            NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)
        ) { _ in
            thermalState = ProcessInfo.processInfo.thermalState
        }
        .task(id: artworkURL) {
            await loadArtworkTheme()
        }
        .task(id: hudActivityToken) {
            guard controlsVisible,
                  !isScrubbing,
                  !isPlayerExpanded,
                  !accessibilityVoiceOverEnabled else {
                return
            }
            do {
                try await Task.sleep(for: .seconds(hudAutoHideDelay))
            } catch {
                return
            }
            guard !Task.isCancelled,
                  !isScrubbing,
                  !isPlayerExpanded else { return }
            withAnimation(accessibilityReduceMotion ? nil : .easeOut(duration: 0.32)) {
                controlsVisible = false
                isPlayerExpanded = false
            }
        }
        .background {
            keyboardShortcutLayer
        }
    }

    private var keyboardShortcutLayer: some View {
        ZStack {
            ForEach(Array(FoliaMode.allCases.prefix(9).enumerated()), id: \.element.id) { idx, mode in
                Button("") {
                    preferences.mode = mode
                    registerHUDActivity()
                }
                .keyboardShortcut(KeyEquivalent(Character("\(idx + 1)")), modifiers: [])
            }
            Button("") {
                preferences.mode = preferences.mode.previous()
                registerHUDActivity()
            }
            .keyboardShortcut("[", modifiers: [])
            Button("") {
                preferences.mode = preferences.mode.next()
                registerHUDActivity()
            }
            .keyboardShortcut("]", modifiers: [])
            Button("") {
                preferences.backgroundStyle = preferences.backgroundStyle.next()
                registerHUDActivity()
            }
            .keyboardShortcut("b", modifiers: [])
            Button("") {
                toggleControls()
            }
            .keyboardShortcut("h", modifiers: [])
            Button("") {
                onExit()
            }
            .keyboardShortcut(.escape, modifiers: [])
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func rebuildDocument() {
        document = FoliaLyricDocument(
            songID: songID,
            songTitle: songTitle,
            artistName: artistName,
            lines: lines,
            duration: duration
        )
    }

    private func resolvedPalette(at date: Date) -> FoliaThemePalette {
        guard let start = paletteTransitionStart, !accessibilityReduceMotion else {
            return targetPalette
        }
        let elapsed = date.timeIntervalSince(start)
        if elapsed >= paletteTransitionDuration {
            return targetPalette
        }
        let t = FoliaDeterministicRandom.easeInOutCubic(elapsed / paletteTransitionDuration)
        return FoliaThemePalette.lerp(sourcePalette, targetPalette, t: t)
    }

    private func loadArtworkTheme() async {
        if let cached = ArtworkAccentColorProvider.cachedDetailAssets(for: artworkURL) {
            applyAssets(cached)
            return
        }
        let assets = await ArtworkAccentColorProvider.shared.detailAssets(
            for: artworkURL,
            fallbackPrefersDarkAppearance: true
        )
        guard !Task.isCancelled else { return }
        applyAssets(assets)
    }

    private func applyAssets(_ assets: ArtworkDetailAssets) {
        let extracted = FoliaThemePalette.extract(from: assets)
        let now = Date()
        sourcePalette = resolvedPalette(at: now)
        targetPalette = extracted
        paletteTransitionStart = accessibilityReduceMotion ? nil : now
        coverImage = assets.blurredBackdropImage
    }

    private func preloadIncomingArtworkTheme() async {
        guard let url = autoMixTransition?.incomingArtworkURL else {
            incomingThemePalette = nil
            incomingThemeArtworkURL = nil
            return
        }
        if let cached = ArtworkAccentColorProvider.cachedDetailAssets(for: url) {
            incomingThemePalette = FoliaThemePalette.extract(from: cached)
            incomingThemeArtworkURL = url
            return
        }
        let assets = await ArtworkAccentColorProvider.shared.detailAssets(
            for: url,
            fallbackPrefersDarkAppearance: true
        )
        guard !Task.isCancelled else { return }
        incomingThemePalette = FoliaThemePalette.extract(from: assets)
        incomingThemeArtworkURL = url
    }

    private func triggerHandoffTransition(
        songID: Int,
        title: String,
        artist: String,
        artworkURL: URL?,
        followedAutoMix: Bool
    ) {
        guard !title.isEmpty || artworkURL != nil else { return }
        withAnimation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.32)) {
            handoffTransition = FoliaTrackTransitionContext(
                incomingSongID: songID,
                incomingTitle: title,
                incomingArtist: artist,
                incomingArtworkURL: artworkURL,
                progress: nil,
                isAutoMix: followedAutoMix
            )
        }
        handoffGeneration &+= 1
    }

    private func toggleControls() {
        if isPlayerExpanded {
            isPlayerExpanded = false
            scheduleHUDAutoHide()
            return
        }
        withAnimation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.25)) {
            controlsVisible.toggle()
        }
        if controlsVisible {
            scheduleHUDAutoHide()
        }
    }

    private func registerHUDActivity() {
        if !controlsVisible {
            withAnimation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.22)) {
                controlsVisible = true
            }
        }
        scheduleHUDAutoHide()
    }

    private func scheduleHUDAutoHide() {
        hudActivityToken &+= 1
    }
}

private func foliaResolvePalette(
    source: FoliaThemePalette,
    target: FoliaThemePalette,
    incoming: FoliaThemePalette? = nil,
    incomingBlendProgress: Double? = nil,
    start: Date?,
    duration: TimeInterval,
    at date: Date,
    reduceMotion: Bool
) -> FoliaThemePalette {
    let base: FoliaThemePalette
    if let start, !reduceMotion {
        let elapsed = date.timeIntervalSince(start)
        if elapsed >= duration {
            base = target
        } else {
            let t = FoliaDeterministicRandom.easeInOutCubic(elapsed / duration)
            base = FoliaThemePalette.lerp(source, target, t: t)
        }
    } else {
        base = target
    }
    if let incoming, let raw = incomingBlendProgress {
        let t = FoliaDeterministicRandom.easeInOutCubic(FoliaDeterministicRandom.clamped(raw, to: 0...1))
        return FoliaThemePalette.lerp(base, incoming, t: t)
    }
    return base
}

// MARK: - Tier 1: Backdrop (12–20 FPS)

private struct FoliaBackdropStageLayer: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    let isPlaying: Bool
    let lyricsAdvanceTime: TimeInterval
    let document: FoliaLyricDocument
    let sourcePalette: FoliaThemePalette
    let targetPalette: FoliaThemePalette
    let incomingPalette: FoliaThemePalette?
    let incomingBlendProgress: Double?
    let paletteTransitionStart: Date?
    let paletteTransitionDuration: TimeInterval
    let coverImage: CGImage?
    let visualClockOrigin: Date
    let interval: TimeInterval
    let isPaused: Bool
    let isReducedQuality: Bool
    let suppressParticles: Bool
    let seekRevision: Int
    @Bindable var preferences: FoliaLyricsPreferences
    let playbackTimeProvider: (Date) -> TimeInterval
    let beatPulseProvider: (TimeInterval) -> Double
    let spectrumProvider: () -> (low: Float, mid: Float, high: Float, overall: Float)

    var body: some View {
        let _ = seekRevision
        TimelineView(.animation(minimumInterval: interval, paused: isPaused)) { timeline in
            let now = timeline.date
            let rawPlayback = playbackTimeProvider(now)
            let visualTime = now.timeIntervalSince(visualClockOrigin)
            let palette = foliaResolvePalette(
                source: sourcePalette,
                target: targetPalette,
                incoming: incomingPalette,
                incomingBlendProgress: incomingBlendProgress,
                start: paletteTransitionStart,
                duration: paletteTransitionDuration,
                at: now,
                reduceMotion: accessibilityReduceMotion
            )
            let spectrum: (low: Float, mid: Float, high: Float, overall: Float) = isPlaying ? spectrumProvider() : (0, 0, 0, 0)
            let beat = isPlaying ? beatPulseProvider(rawPlayback) : 0
            let audio = FoliaAudioEnergy.sample(
                playbackTime: rawPlayback,
                isPlaying: isPlaying,
                spectrumLow: spectrum.low,
                spectrumMid: spectrum.mid,
                spectrumHigh: spectrum.high,
                spectrumOverall: spectrum.overall,
                beatPulse: beat,
                activeLine: nil
            )

            FoliaBackdropView(
                style: preferences.backgroundStyle,
                palette: palette,
                coverImage: coverImage,
                visualTime: visualTime,
                audio: audio,
                showsGeometricParticles: preferences.showsGeometricParticles && !suppressParticles,
                songSeed: document.seed,
                reduceMotion: accessibilityReduceMotion,
                isReducedQuality: isReducedQuality,
                monetBackgroundFullOverlay: preferences.monetBackgroundFullOverlay,
                nomandEffect: preferences.nomandEffect
            )
        }
    }
}

// MARK: - Tier 2: Visualizer (24–60 FPS playing, 0 FPS paused)

private struct FoliaVisualizerStageLayer: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    let songTitle: String
    let artistName: String
    let artworkURL: URL?
    let errorMessage: String?
    let isPlaying: Bool
    let lyricsAdvanceTime: TimeInterval
    let document: FoliaLyricDocument
    let sourcePalette: FoliaThemePalette
    let targetPalette: FoliaThemePalette
    let incomingPalette: FoliaThemePalette?
    let incomingBlendProgress: Double?
    let paletteTransitionStart: Date?
    let paletteTransitionDuration: TimeInterval
    let coverImage: CGImage?
    let visualClockOrigin: Date
    let interval: TimeInterval
    let isPaused: Bool
    let seekRevision: Int
    @Bindable var preferences: FoliaLyricsPreferences
    let playbackTimeProvider: (Date) -> TimeInterval
    let beatPulseProvider: (TimeInterval) -> Double
    let spectrumProvider: () -> (low: Float, mid: Float, high: Float, overall: Float)
    let onSeek: (TimeInterval) -> Void

    var body: some View {
        let _ = seekRevision
        TimelineView(.animation(minimumInterval: interval, paused: isPaused)) { timeline in
            let now = timeline.date
            let rawPlayback = playbackTimeProvider(now)
            let playbackTime = max(0, rawPlayback + lyricsAdvanceTime)
            let visualTime = now.timeIntervalSince(visualClockOrigin)
            let runtime = FoliaRuntimeState.resolve(document: document, at: playbackTime)
            let palette = foliaResolvePalette(
                source: sourcePalette,
                target: targetPalette,
                incoming: incomingPalette,
                incomingBlendProgress: incomingBlendProgress,
                start: paletteTransitionStart,
                duration: paletteTransitionDuration,
                at: now,
                reduceMotion: accessibilityReduceMotion
            )
            let spectrum: (low: Float, mid: Float, high: Float, overall: Float) = isPlaying ? spectrumProvider() : (0, 0, 0, 0)
            let beat = isPlaying ? beatPulseProvider(rawPlayback) : 0
            let audio = FoliaAudioEnergy.sample(
                playbackTime: rawPlayback,
                isPlaying: isPlaying,
                spectrumLow: spectrum.low,
                spectrumMid: spectrum.mid,
                spectrumHigh: spectrum.high,
                spectrumOverall: spectrum.overall,
                beatPulse: beat,
                activeLine: runtime.activeLine
            )

            let input = FoliaVisualizerInput(
                document: document,
                runtime: runtime,
                playbackTime: playbackTime,
                visualTime: visualTime,
                palette: palette,
                audio: audio,
                intensity: preferences.animationIntensity,
                fontScale: preferences.fontScale,
                glowIntensity: preferences.glowIntensity,
                prefersSerif: preferences.prefersSerifTypography,
                luminousEnableWordRotation: preferences.luminousEnableWordRotation,
                partitaShowsGuideLines: preferences.partitaShowsGuideLines,
                pendoloShowsClockworkDecor: preferences.pendoloShowsClockworkDecor,
                pendoloShowsCoverInDial: preferences.pendoloShowsCoverInDial,
                claddaghEllipseTiltDegrees: preferences.claddaghEllipseTiltDegrees,
                dioramaShowsWaterReflection: preferences.dioramaShowsWaterReflection,
                dioramaShowsParticleField: preferences.dioramaShowsParticleField,
                artworkURL: artworkURL,
                monetMirrorsLayout: preferences.monetMirrorsLayout,
                monetUsesSquarePortrait: preferences.monetUsesSquarePortrait,
                monetUsesLineSpectrum: preferences.monetUsesLineSpectrum,
                cappellaShowsEmoMessages: preferences.cappellaShowsEmoMessages,
                sonnetShowsOuterFrame: preferences.sonnetShowsOuterFrame,
                temperaHighContrastBlocks: preferences.temperaHighContrastBlocks,
                nebbiaScene: preferences.nebbiaScene,
                metaphorInvertColors: preferences.metaphorInvertColors,
                hanabiShowsCollage: preferences.hanabiShowsCollage,
                tuneScene: preferences.tuneScene,
                machiScene: preferences.machiScene,
                coverImage: coverImage,
                isPlaying: isPlaying,
                reduceMotion: accessibilityReduceMotion,
                onSeek: onSeek
            )

            let showsInterludeHero = (errorMessage != nil && document.isEmpty)
                || (document.isEmpty && !preferences.mode.rendersWithoutLyrics)
                || (!preferences.mode.rendersDuringInterlude && runtime.displayLine == nil)

            Group {
                if errorMessage != nil && document.isEmpty {
                    emptyOrInstrumentalLayer(palette: palette, visualTime: visualTime, audio: audio, progress: nil, upcomingLineText: nil)
                } else if showsInterludeHero {
                    emptyOrInstrumentalLayer(
                        palette: palette,
                        visualTime: visualTime,
                        audio: audio,
                        progress: document.isEmpty ? nil : runtime.interludeProgress,
                        upcomingLineText: runtime.upcomingLines.first?.text
                    )
                } else {
                    visualizerContent(input: input)
                        .id(preferences.mode)
                        .transition(modeSwitchTransition)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .animation(
                accessibilityReduceMotion ? nil : .easeInOut(duration: 0.42),
                value: preferences.mode
            )
            .animation(
                accessibilityReduceMotion ? nil : .easeInOut(duration: 0.36),
                value: showsInterludeHero
            )
        }
    }

    @ViewBuilder
    private func visualizerContent(input: FoliaVisualizerInput) -> some View {
        switch preferences.mode {
        case .luminous:
            FoliaLuminousVisualizer(input: input)
        case .fume:
            FoliaFumeVisualizer(input: input)
        case .mindscape:
            FoliaMindscapeVisualizer(input: input)
        case .partita:
            FoliaPartitaVisualizer(input: input)
        case .tilt:
            FoliaTiltVisualizer(input: input)
        case .pendolo:
            FoliaPendoloVisualizer(input: input)
        case .claddagh:
            FoliaCladdaghVisualizer(input: input)
        case .diorama:
            FoliaDioramaVisualizer(input: input)
        case .monet:
            FoliaMonetVisualizer(input: input)
        case .cappella:
            FoliaCappellaVisualizer(input: input)
        case .still:
            FoliaStillVisualizer(input: input)
        case .miro:
            FoliaMiroVisualizer(input: input)
        case .sonnet:
            FoliaSonnetVisualizer(input: input)
        case .tempera:
            FoliaTemperaVisualizer(input: input)
        case .lumiere:
            FoliaLumiereVisualizer(input: input)
        case .nebbia:
            FoliaNebbiaVisualizer(input: input)
        case .metaphor:
            FoliaMetaphorVisualizer(input: input)
        case .hanabi:
            FoliaHanabiVisualizer(input: input)
        case .tune:
            FoliaTuneVisualizer(input: input)
        case .machi:
            FoliaMachiVisualizer(input: input)
        }
    }

    @ViewBuilder
    private func emptyOrInstrumentalLayer(
        palette: FoliaThemePalette,
        visualTime: TimeInterval,
        audio: FoliaAudioEnergy,
        progress: Double?,
        upcomingLineText: String?
    ) -> some View {
        if let errorMessage, document.isEmpty {
            ContentUnavailableView(
                "ui.lyrics.empty",
                systemImage: "sparkles.rectangle.stack",
                description: Text(errorMessage)
            )
            .foregroundStyle(.white)
        } else {
            FoliaInterludeHeroView(
                songTitle: songTitle,
                artistName: artistName,
                artworkURL: artworkURL,
                upcomingLineText: upcomingLineText,
                palette: palette,
                visualTime: visualTime,
                progress: progress,
                audio: audio,
                prefersSerif: preferences.prefersSerifTypography,
                reduceMotion: accessibilityReduceMotion
            )
        }
    }

    private var modeSwitchTransition: AnyTransition {
        if accessibilityReduceMotion {
            return .opacity
        }
        return .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.96)),
            removal: .opacity.combined(with: .scale(scale: 1.04))
        )
    }
}

// MARK: - Tier 3: Subtitles (4 Hz playing, 0 Hz paused)

private struct FoliaSubtitleStageLayer: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    let isPlaying: Bool
    let lyricsAdvanceTime: TimeInterval
    let document: FoliaLyricDocument
    let targetPalette: FoliaThemePalette
    let isPaused: Bool
    let seekRevision: Int
    @Bindable var preferences: FoliaLyricsPreferences
    let playbackTimeProvider: (Date) -> TimeInterval

    var body: some View {
        let _ = seekRevision
        if !document.isEmpty && !preferences.mode.rendersOwnSubtitles {
            TimelineView(.animation(minimumInterval: 0.25, paused: isPaused)) { timeline in
                let rawPlayback = playbackTimeProvider(timeline.date)
                let playbackTime = max(0, rawPlayback + lyricsAdvanceTime)
                let runtime = FoliaRuntimeState.resolve(document: document, at: playbackTime)

                VStack {
                    Spacer(minLength: 0)
                    FoliaSubtitleOverlayView(
                        runtime: runtime,
                        palette: targetPalette,
                        showsTranslation: preferences.showsTranslationSubtitle,
                        showsUpcoming: preferences.showsUpcomingSubtitle,
                        showsGlowBackdrop: preferences.showsSubtitleGlowBackdrop,
                        prefersSerif: preferences.prefersSerifTypography,
                        fontScale: preferences.fontScale,
                        reduceMotion: accessibilityReduceMotion
                    )
                    .padding(.bottom, 36)
                }
            }
        }
    }
}
