import SwiftUI

struct SkylineLyricsView: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var accessibilityVoiceOverEnabled
    @Environment(AppSettings.self) private var settings

    var songID: Int = 0
    var songTitle: String = ""
    var artistName: String = ""
    let artworkURL: URL?
    let lyrics: [LyricLine]
    let errorMessage: String?
    let highlightedLyricID: LyricLine.ID?
    var autoMixTransition: FoliaTrackTransitionContext? = nil
    var onSelectFoliaMode: ((FoliaMode) -> Void)? = nil
    let onExit: () -> Void

    @State private var controlsAreVisible = true
    @State private var controlsGeneration = 0
    @State private var accentRGB = ArtworkAccentColorProvider.fallback
    @State private var lastValidLyricIndex: Int?
    @State private var previousSongID: Int?
    @State private var handoffTransition: FoliaTrackTransitionContext?
    @State private var handoffGeneration = 0
    @State private var wasAutoMixActive = false

    private var displayedTransition: FoliaTrackTransitionContext? {
        autoMixTransition ?? handoffTransition
    }

    private var transitionPalette: FoliaThemePalette {
        FoliaThemePalette(
            background: accentRGB * 0.14,
            primaryText: SIMD3(1, 1, 1),
            secondaryText: SIMD3(0.84, 0.86, 0.90),
            accent: accentRGB,
            glow: accentRGB,
            meshColors: Array(repeating: accentRGB, count: 6),
            keywordPalette: Array(repeating: accentRGB, count: 3)
        )
    }

    var body: some View {
        Group {
            if #available(iOS 27.1, *) {
                ArrangementView {
                    focusedLyrics
                } secondary: {
                    ambientLyrics
                }
                .arrangementViewStyle(.overlay)
            } else {
                ZStack {
                    ambientLyrics
                    focusedLyrics
                }
            }
        }
        .background {
            skylineBackground
                .ignoresSafeArea(.container)
        }
        .accessibilityAction(named: L10n.string("ui.lyrics.return_standard")) {
            onExit()
        }
        .keepsScreenAwake(settings.skylineLyrics.keepsScreenAwake)
        .onAppear {
            previousSongID = songID
            updateLastValidLyricIndex()
            scheduleControlsToHide()
        }
        .onChange(of: highlightedLyricID) {
            updateLastValidLyricIndex()
        }
        .onChange(of: lyrics) {
            updateLastValidLyricIndex()
        }
        .onChange(of: autoMixTransition != nil) { _, active in
            if active {
                wasAutoMixActive = true
            }
        }
        .onChange(of: songID) { oldID, newID in
            lastValidLyricIndex = nil
            updateLastValidLyricIndex()
            let priorID = previousSongID ?? oldID
            previousSongID = newID
            if priorID != 0, newID != 0, priorID != newID, (!songTitle.isEmpty || artworkURL != nil) {
                let followedAutoMix = wasAutoMixActive || (autoMixTransition?.incomingSongID == newID)
                wasAutoMixActive = false
                withAnimation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.32)) {
                    handoffTransition = FoliaTrackTransitionContext(
                        incomingSongID: newID,
                        incomingTitle: songTitle,
                        incomingArtist: artistName,
                        incomingArtworkURL: artworkURL,
                        progress: nil,
                        isAutoMix: followedAutoMix
                    )
                }
                handoffGeneration &+= 1
            }
        }
        .task(id: handoffGeneration) {
            guard handoffTransition != nil else { return }
            let holdDuration: TimeInterval = (handoffTransition?.isAutoMix == true) ? 0.8 : 1.4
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
        .task(id: artworkURL) {
            let sampledColor = await ArtworkAccentColorProvider.shared.accentColor(
                for: artworkURL
            )
            guard !Task.isCancelled else { return }
            withAnimation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.8)) {
                accentRGB = sampledColor
            }
        }
        .onChange(of: accessibilityVoiceOverEnabled) { _, voiceOverEnabled in
            if voiceOverEnabled {
                controlsGeneration += 1
                controlsAreVisible = true
            } else {
                scheduleControlsToHide()
            }
        }
        .task(id: controlsGeneration) {
            guard controlsAreVisible, !accessibilityVoiceOverEnabled else { return }
            do {
                try await Task.sleep(for: .seconds(5))
            } catch {
                return
            }
            withAnimation(accessibilityReduceMotion ? nil : .easeOut(duration: 0.3)) {
                controlsAreVisible = false
            }
        }
    }

    private var focusedLyrics: some View {
        ZStack {
            GeometryReader { proxy in
                Group {
                    if let activeIndex = activeLyricIndex {
                        currentLyrics(at: activeIndex, in: proxy.size)
                    } else {
                        unavailableContent
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .contentShape(.rect)
                .clipped()
                .opacity(displayedTransition != nil ? 0.25 : 1.0)
                .scaleEffect(displayedTransition != nil && !accessibilityReduceMotion ? 0.97 : 1.0)
                .animation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.4), value: displayedTransition != nil)
                .onTapGesture {
                    toggleControls()
                }
            }

            if let transition = displayedTransition {
                let upcomingLine = transition.isAutoMix ? nil : lyrics.first(where: { $0.text.contains { $0.isLetter || $0.isNumber } })?.text
                FoliaTrackTransitionCard(
                    context: transition,
                    palette: transitionPalette,
                    upcomingLineText: upcomingLine,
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
                .allowsHitTesting(false)
            }

            exitControl
        }
    }

    private var ambientLyrics: some View {
        GeometryReader { proxy in
            if let activeIndex = activeLyricIndex {
                SkylineAmbientLyricsView(
                    line: lyrics[activeIndex],
                    size: proxy.size,
                    accentColor: accentColor,
                    baseFontSize: CGFloat(settings.skylineLyrics.ambientFontSize),
                    maximumCharacters: settings.skylineLyrics.ambientMaximumCharacters,
                    maximumVisibleTexts: settings.skylineLyrics.ambientMaximumVisibleTexts,
                    opacityScale: settings.skylineLyrics.ambientOpacity,
                    blurScale: CGFloat(settings.skylineLyrics.ambientBlur),
                    maximumTilt: settings.skylineLyrics.ambientMaximumTilt,
                    driftScale: CGFloat(settings.skylineLyrics.ambientDrift),
                    transitionDuration: ambientTransitionDuration(at: activeIndex)
                )
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var skylineBackground: some View {
        ZStack {
            Color.black.opacity(0.88)

            RadialGradient(
                colors: [
                    accentColor.opacity(0.10),
                    .clear,
                ],
                center: UnitPoint(x: 0.5, y: 0.38),
                startRadius: 0,
                endRadius: 420
            )
            .blendMode(.plusLighter)

            LinearGradient(
                colors: [
                    .black.opacity(0.14),
                    .clear,
                    .black.opacity(0.56),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .accessibilityHidden(true)
    }

    private func currentLyrics(
        at activeIndex: Int,
        in size: CGSize
    ) -> some View {
        let preferences = settings.skylineLyrics
        let fontScale = CGFloat(
            preferences.currentLyricFontSize / settings.lyricsFontSize
        )
        let currentLyricsSpacing = CGFloat(preferences.currentLyricsSpacing)
        let nextLyricFontSize = CGFloat(preferences.nextLyricFontSize)
        let currentLyricsWidth = CGFloat(preferences.currentLyricsWidth)
        let hasSyllableSyncedLyrics = lyrics.contains { $0.isSyllableSynced }
        let usesPseudoTiming = settings.lyricsPseudoWordByWord
            && !hasSyllableSyncedLyrics

        return SkylineCentralLyricsView(
            lyrics: lyrics,
            activeIndex: activeIndex,
            usesPseudoTiming: usesPseudoTiming,
            fontScale: fontScale,
            currentLyricFontSize: CGFloat(preferences.currentLyricFontSize),
            nextLyricFontSize: nextLyricFontSize,
            nextLyricOpacity: preferences.nextLyricOpacity,
            spacing: currentLyricsSpacing,
            size: CGSize(width: size.width * currentLyricsWidth, height: size.height),
            accentColor: accentColor,
            maximumPlaybackScale: CGFloat(
                preferences.currentLyricMaximumScale
            )
        )
        .shadow(color: accentColor.opacity(0.28), radius: 10)
        .position(x: size.width * 0.5, y: size.height * 0.5)
    }

    private var accentColor: Color {
        Color(
            red: accentRGB.x,
            green: accentRGB.y,
            blue: accentRGB.z
        )
    }

    @ViewBuilder
    private var unavailableContent: some View {
        if let errorMessage, lyrics.isEmpty {
            ContentUnavailableView(
                "ui.lyrics.empty",
                systemImage: "quote.bubble",
                description: Text(errorMessage)
            )
            .foregroundStyle(.white)
        } else if !songTitle.isEmpty || artworkURL != nil {
            FoliaInterludeHeroView(
                songTitle: songTitle,
                artistName: artistName,
                artworkURL: artworkURL,
                palette: transitionPalette,
                visualTime: 0,
                progress: nil,
                audio: .zero,
                prefersSerif: false,
                reduceMotion: accessibilityReduceMotion
            )
        } else {
            ProgressView("ui.lyrics.loading")
                .tint(.white)
                .foregroundStyle(.white)
        }
    }

    private var exitControl: some View {
        GeometryReader { proxy in
            let corners = proxy.containerCornerInsets
            let topInset = max(12, corners.topTrailing.height + 6)
            let trailingInset = max(12, corners.topTrailing.width + 6)

            VStack {
                HStack(spacing: 10) {
                    Spacer()

                    if let onSelectFoliaMode {
                        Menu {
                            FoliaFullScreenThemeMenuContent(
                                isSkylineSelected: true,
                                supportsSkyline: true,
                                selectedFoliaMode: settings.foliaLyrics.mode,
                                selectedBackgroundStyle: settings.foliaLyrics.backgroundStyle,
                                onSelectSkyline: {
                                    scheduleControlsToHide()
                                },
                                onSelectFoliaMode: { mode in
                                    onSelectFoliaMode(mode)
                                },
                                onSelectBackground: { bg in
                                    settings.foliaLyrics.backgroundStyle = bg
                                }
                            )
                        } label: {
                            Image(systemName: "sparkles.rectangle.stack")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(.ultraThinMaterial, in: .circle)
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .tint(.white)
                        .menuOrder(.fixed)
                        .accessibilityLabel("ui.fullscreen_lyrics.switch_theme")
                    }

                    Button(action: onExit) {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.title3.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .background(.ultraThinMaterial, in: .circle)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("ui.lyrics.return_standard")
                }

                Spacer()
            }
            .padding(.top, topInset)
            .padding(.trailing, trailingInset)
            .padding(.leading, 12)
            .padding(.bottom, 12)
        }
        .opacity(controlsAreVisible ? 1 : 0)
        .allowsHitTesting(controlsAreVisible)
        .accessibilityHidden(!controlsAreVisible)
        .animation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.25), value: controlsAreVisible)
    }

    private var activeLyricIndex: Int? {
        if let highlightedLyricID,
           let index = lyrics.firstIndex(where: { $0.id == highlightedLyricID }) {
            return index
        }
        if let lastValidLyricIndex, lyrics.indices.contains(lastValidLyricIndex) {
            return lastValidLyricIndex
        }
        return lyrics.indices.first
    }

    private func updateLastValidLyricIndex() {
        if let highlightedLyricID,
           let index = lyrics.firstIndex(where: { $0.id == highlightedLyricID }) {
            lastValidLyricIndex = index
        }
    }

    private func ambientTransitionDuration(at activeIndex: Int) -> TimeInterval {
        let followingIndex = activeIndex + 1
        let availableDuration = lyrics.indices.contains(followingIndex)
            ? lyrics[followingIndex].time - lyrics[activeIndex].time
            : lyrics[activeIndex].duration
        guard let availableDuration,
              availableDuration.isFinite,
              availableDuration > 0 else {
            return 0.82
        }
        return min(max(availableDuration * 0.65, 0.08), 0.82)
    }

    private func toggleControls() {
        withAnimation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.25)) {
            controlsAreVisible.toggle()
        }
        if controlsAreVisible {
            scheduleControlsToHide()
        } else {
            controlsGeneration += 1
        }
    }

    private func scheduleControlsToHide() {
        controlsGeneration += 1
    }

}
