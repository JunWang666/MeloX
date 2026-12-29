import CoreGraphics
import SwiftUI

struct FoliaPiPConfig: Equatable, Sendable {
    let mode: FoliaMode
    let backgroundStyle: FoliaBackgroundStyle
    let intensity: FoliaAnimationIntensity
    let fontScale: Double
    let glowIntensity: Double
    let showsGeometricParticles: Bool
    let showsTranslationSubtitle: Bool
    let showsUpcomingSubtitle: Bool
    let showsSubtitleGlowBackdrop: Bool
    let prefersSerifTypography: Bool
    let luminousEnableWordRotation: Bool
    let partitaShowsGuideLines: Bool
    let pendoloShowsClockworkDecor: Bool
    let pendoloShowsCoverInDial: Bool
    let claddaghEllipseTiltDegrees: Double
    let dioramaShowsWaterReflection: Bool
    let dioramaShowsParticleField: Bool
    let monetBackgroundFullOverlay: Bool
    let nomandEffect: FoliaNomandEffect
    let monetMirrorsLayout: Bool
    let monetUsesSquarePortrait: Bool
    let monetUsesLineSpectrum: Bool
    let cappellaShowsEmoMessages: Bool
    let sonnetShowsOuterFrame: Bool
    let temperaHighContrastBlocks: Bool
    let nebbiaScene: FoliaNebbiaScene
    let metaphorInvertColors: Bool
    let hanabiShowsCollage: Bool
    let tuneScene: FoliaTuneScene
    let machiScene: FoliaMachiScene

    @MainActor
    init(from preferences: FoliaLyricsPreferences) {
        mode = preferences.mode
        backgroundStyle = preferences.backgroundStyle
        intensity = preferences.animationIntensity
        fontScale = preferences.fontScale
        glowIntensity = preferences.glowIntensity
        showsGeometricParticles = preferences.showsGeometricParticles
        showsTranslationSubtitle = preferences.showsTranslationSubtitle
        showsUpcomingSubtitle = preferences.showsUpcomingSubtitle
        showsSubtitleGlowBackdrop = preferences.showsSubtitleGlowBackdrop
        prefersSerifTypography = preferences.prefersSerifTypography
        luminousEnableWordRotation = preferences.luminousEnableWordRotation
        partitaShowsGuideLines = preferences.partitaShowsGuideLines
        pendoloShowsClockworkDecor = preferences.pendoloShowsClockworkDecor
        pendoloShowsCoverInDial = preferences.pendoloShowsCoverInDial
        claddaghEllipseTiltDegrees = preferences.claddaghEllipseTiltDegrees
        dioramaShowsWaterReflection = preferences.dioramaShowsWaterReflection
        dioramaShowsParticleField = preferences.dioramaShowsParticleField
        monetBackgroundFullOverlay = preferences.monetBackgroundFullOverlay
        nomandEffect = preferences.nomandEffect
        monetMirrorsLayout = preferences.monetMirrorsLayout
        monetUsesSquarePortrait = preferences.monetUsesSquarePortrait
        monetUsesLineSpectrum = preferences.monetUsesLineSpectrum
        cappellaShowsEmoMessages = preferences.cappellaShowsEmoMessages
        sonnetShowsOuterFrame = preferences.sonnetShowsOuterFrame
        temperaHighContrastBlocks = preferences.temperaHighContrastBlocks
        nebbiaScene = preferences.nebbiaScene
        metaphorInvertColors = preferences.metaphorInvertColors
        hanabiShowsCollage = preferences.hanabiShowsCollage
        tuneScene = preferences.tuneScene
        machiScene = preferences.machiScene
    }
}

struct SkylinePiPConfig: Equatable, Sendable {
    let currentLyricFontSize: Double
    let nextLyricFontSize: Double
    let nextLyricOpacity: Double
    let ambientFontSize: Double
    let ambientMaximumCharacters: Int
    let ambientMaximumVisibleTexts: Int
    let ambientOpacity: Double
    let ambientBlur: Double
    let ambientMaximumTilt: Double
    let baseLyricsFontSize: Double
    let fontWeight: LyricsFontWeight
    let usesPseudoTiming: Bool
    let showsTranslation: Bool

    @MainActor
    init(settings: AppSettings, hasSyllableSyncedLyrics: Bool) {
        let skyline = settings.skylineLyrics
        currentLyricFontSize = skyline.currentLyricFontSize
        nextLyricFontSize = skyline.nextLyricFontSize
        nextLyricOpacity = skyline.nextLyricOpacity
        ambientFontSize = skyline.ambientFontSize
        ambientMaximumCharacters = skyline.ambientMaximumCharacters
        ambientMaximumVisibleTexts = skyline.ambientMaximumVisibleTexts
        ambientOpacity = skyline.ambientOpacity
        ambientBlur = skyline.ambientBlur
        ambientMaximumTilt = skyline.ambientMaximumTilt
        baseLyricsFontSize = settings.lyricsFontSize
        fontWeight = settings.lyricsFontWeight
        usesPseudoTiming = settings.lyricsPseudoWordByWord && !hasSyllableSyncedLyrics
        showsTranslation = settings.lyricsTranslationEnabled
    }
}

struct FloatingLyricsFullScreenSnapshot {
    let fullScreenStyle: FullScreenLyricsStyle
    let document: FoliaLyricDocument
    let upcomingChapter: FoliaUpcomingChapter?
    let songTitle: String
    let artistName: String
    let artworkURL: URL?
    let playbackTime: TimeInterval
    let visualTime: TimeInterval
    let palette: FoliaThemePalette
    let blurredCoverImage: CGImage?
    let crispCoverImage: CGImage?
    let audio: FoliaAudioEnergy
    let foliaSettings: FoliaPiPConfig
    let skylineLines: [LyricLine]
    let skylineActiveIndex: Int?
    let skylineAccentRGB: SIMD3<Double>
    let skylineSettings: SkylinePiPConfig
    let isPlaying: Bool
    let reduceMotion: Bool
    let unavailableMessage: String?

    var renderSignature: String {
        let roundedPlay = Int((playbackTime * 60).rounded())
        let roundedVisual = Int((visualTime * 60).rounded())
        let upcomingID = upcomingChapter?.document.songID ?? -1
        let autoMixBucket = Int(((upcomingChapter?.autoMixProgress ?? -1) * 100).rounded())
        return "\(fullScreenStyle.rawValue)-\(document.songID)-\(document.lines.count)-\(upcomingID)-\(autoMixBucket)-\(foliaSettings.mode.rawValue)-\(foliaSettings.backgroundStyle.rawValue)-\(roundedPlay)-\(roundedVisual)-\(isPlaying ? 1 : 0)-\(crispCoverImage != nil ? 1 : 0)-\(blurredCoverImage != nil ? 1 : 0)"
    }
}

struct FloatingLyricsFullScreenContentView: View {
    let snapshot: FloatingLyricsFullScreenSnapshot

    var body: some View {
        Group {
            switch snapshot.fullScreenStyle {
            case .folia:
                foliaStage
            case .skyline:
                skylineStage
            }
        }
        .clipped()
    }

    private var foliaStage: some View {
        let cfg = snapshot.foliaSettings
        let runtime = FoliaRuntimeState.resolve(document: snapshot.document, at: snapshot.playbackTime)
        let scaledFont = FoliaDeterministicRandom.clamped(cfg.fontScale * 1.06, to: 0.78...1.45)

        let input = FoliaVisualizerInput(
            document: snapshot.document,
            runtime: runtime,
            playbackTime: snapshot.playbackTime,
            visualTime: snapshot.visualTime,
            palette: snapshot.palette,
            audio: snapshot.audio,
            intensity: cfg.intensity,
            fontScale: scaledFont,
            glowIntensity: cfg.glowIntensity,
            prefersSerif: cfg.prefersSerifTypography,
            luminousEnableWordRotation: cfg.luminousEnableWordRotation,
            partitaShowsGuideLines: cfg.partitaShowsGuideLines,
            pendoloShowsClockworkDecor: cfg.pendoloShowsClockworkDecor,
            pendoloShowsCoverInDial: cfg.pendoloShowsCoverInDial,
            claddaghEllipseTiltDegrees: cfg.claddaghEllipseTiltDegrees,
            dioramaShowsWaterReflection: cfg.dioramaShowsWaterReflection,
            dioramaShowsParticleField: cfg.dioramaShowsParticleField,
            artworkURL: snapshot.artworkURL,
            monetMirrorsLayout: cfg.monetMirrorsLayout,
            monetUsesSquarePortrait: cfg.monetUsesSquarePortrait,
            monetUsesLineSpectrum: cfg.monetUsesLineSpectrum,
            cappellaShowsEmoMessages: cfg.cappellaShowsEmoMessages,
            sonnetShowsOuterFrame: cfg.sonnetShowsOuterFrame,
            temperaHighContrastBlocks: cfg.temperaHighContrastBlocks,
            nebbiaScene: cfg.nebbiaScene,
            metaphorInvertColors: cfg.metaphorInvertColors,
            hanabiShowsCollage: cfg.hanabiShowsCollage,
            tuneScene: cfg.tuneScene,
            machiScene: cfg.machiScene,
            coverImage: snapshot.blurredCoverImage,
            isPlaying: snapshot.isPlaying,
            reduceMotion: snapshot.reduceMotion,
            onSeek: { _ in },
            crispCoverImage: snapshot.crispCoverImage,
            upcomingChapter: snapshot.upcomingChapter,
            unavailableMessage: snapshot.unavailableMessage
        )

        let keepsContinuousStageMounted = cfg.mode.supportsContinuousTrackStream
            && (!snapshot.songTitle.isEmpty || snapshot.artworkURL != nil || snapshot.crispCoverImage != nil)
        let showsInterludeHero = (snapshot.unavailableMessage != nil && snapshot.document.isEmpty && !keepsContinuousStageMounted)
            || (snapshot.document.isEmpty && !cfg.mode.rendersWithoutLyrics && !keepsContinuousStageMounted)
            || (!cfg.mode.rendersDuringInterlude && runtime.displayLine == nil)

        return ZStack {
            if cfg.mode.usesSharedBackdrop {
                FoliaBackdropView(
                    style: cfg.backgroundStyle,
                    palette: snapshot.palette,
                    coverImage: snapshot.blurredCoverImage,
                    visualTime: snapshot.visualTime,
                    audio: snapshot.audio,
                    showsGeometricParticles: cfg.showsGeometricParticles,
                    songSeed: snapshot.document.seed,
                    reduceMotion: snapshot.reduceMotion,
                    isReducedQuality: true,
                    monetBackgroundFullOverlay: cfg.monetBackgroundFullOverlay,
                    nomandEffect: cfg.nomandEffect,
                    usesSoftwareRendering: true
                )
            } else {
                Color.black
            }

            if showsInterludeHero {
                FoliaInterludeHeroView(
                    songTitle: snapshot.songTitle,
                    artistName: snapshot.artistName,
                    artworkURL: snapshot.artworkURL,
                    upcomingLineText: runtime.upcomingLines.first?.text,
                    palette: snapshot.palette,
                    visualTime: snapshot.visualTime,
                    progress: snapshot.document.isEmpty ? nil : runtime.interludeProgress,
                    audio: snapshot.audio,
                    prefersSerif: cfg.prefersSerifTypography,
                    reduceMotion: snapshot.reduceMotion
                )
            } else {
                FoliaVisualizerView(mode: cfg.mode, input: input)
            }

            if !snapshot.document.isEmpty && !cfg.mode.rendersOwnSubtitles {
                VStack {
                    Spacer(minLength: 0)
                    FoliaSubtitleOverlayView(
                        runtime: runtime,
                        palette: snapshot.palette,
                        showsTranslation: cfg.showsTranslationSubtitle,
                        showsUpcoming: cfg.showsUpcomingSubtitle,
                        showsGlowBackdrop: cfg.showsSubtitleGlowBackdrop,
                        prefersSerif: cfg.prefersSerifTypography,
                        fontScale: scaledFont * 0.92,
                        reduceMotion: snapshot.reduceMotion
                    )
                    .padding(.bottom, 18)
                }
            }
        }
    }

    private var skylineStage: some View {
        let accent = Color(
            red: snapshot.skylineAccentRGB.x,
            green: snapshot.skylineAccentRGB.y,
            blue: snapshot.skylineAccentRGB.z
        )
        let activeLine: LyricLine? = {
            guard let idx = snapshot.skylineActiveIndex,
                  snapshot.skylineLines.indices.contains(idx) else {
                return nil
            }
            return snapshot.skylineLines[idx]
        }()
        let nextLine: LyricLine? = {
            guard let idx = snapshot.skylineActiveIndex,
                  snapshot.skylineLines.indices.contains(idx + 1) else {
                return nil
            }
            return snapshot.skylineLines[idx + 1]
        }()
        let cfg = snapshot.skylineSettings

        return ZStack {
            Color.black.opacity(0.92)

            RadialGradient(
                colors: [
                    accent.opacity(0.22),
                    accent.opacity(0.06),
                    .clear,
                ],
                center: UnitPoint(x: 0.5, y: 0.42),
                startRadius: 10,
                endRadius: 420
            )

            if let activeLine {
                skylineAmbientCanvas(line: activeLine, accent: accent, cfg: cfg)
            }

            VStack(spacing: 14) {
                if let activeLine {
                    let displaySize = CGFloat(min(max(cfg.currentLyricFontSize * 0.72, 26), 44))
                    let fontScale = displaySize / CGFloat(max(cfg.baseLyricsFontSize, 18))
                    SynchronizedLyricText(
                        line: activeLine,
                        isPlaybackLine: true,
                        isVocalActive: true,
                        isAnimationActive: true,
                        playbackFocusProgress: 1,
                        usesPseudoTiming: cfg.usesPseudoTiming,
                        fontSize: displaySize,
                        fontWeight: cfg.fontWeight,
                        alignment: .center,
                        fontScale: fontScale,
                        primaryColor: .white,
                        showsTranslation: cfg.showsTranslation && activeLine.hasTranslation,
                        showsRomanization: false,
                        includesTranslation: cfg.showsTranslation && activeLine.hasTranslation,
                        includesRomanization: false,
                        layoutWidth: 560,
                        playbackScaleRange: 1...1.06,
                        playbackScaleStartDelay: 0.08
                    )
                    .shadow(color: accent.opacity(0.36), radius: 14)

                    if let nextLine {
                        Text(verbatim: nextLine.text)
                            .font(
                                .system(
                                    size: CGFloat(min(max(cfg.nextLyricFontSize * 0.92, 18), 30)),
                                    weight: .semibold
                                )
                            )
                            .foregroundStyle(.white.opacity(cfg.nextLyricOpacity * 0.9))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .padding(.horizontal, 48)
                    }
                } else if !snapshot.songTitle.isEmpty {
                    FoliaInterludeHeroView(
                        songTitle: snapshot.songTitle,
                        artistName: snapshot.artistName,
                        artworkURL: snapshot.artworkURL,
                        upcomingLineText: nil,
                        palette: snapshot.palette,
                        visualTime: snapshot.visualTime,
                        progress: nil,
                        audio: snapshot.audio,
                        prefersSerif: false,
                        reduceMotion: snapshot.reduceMotion
                    )
                } else {
                    Text(snapshot.unavailableMessage ?? L10n.string("ui.external_display_lyrics.standby"))
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
            .padding(.horizontal, 40)

            LinearGradient(
                colors: [
                    .black.opacity(0.18),
                    .clear,
                    .black.opacity(0.42),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
    }

    private func skylineAmbientCanvas(line: LyricLine, accent: Color, cfg: SkylinePiPConfig) -> some View {
        let groups = line.text.split { $0.isWhitespace || $0.isPunctuation }
        let chunkLen = max(cfg.ambientMaximumCharacters, 1)
        var fragments: [String] = []
        for group in groups {
            let chars = Array(group)
            for start in stride(from: 0, to: chars.count, by: chunkLen) {
                let end = min(start + chunkLen, chars.count)
                fragments.append(String(chars[start..<end]))
            }
        }
        let visibleCount = min(fragments.count, max(cfg.ambientMaximumVisibleTexts, 6), 12)
        let lineSeed = FoliaDeterministicRandom.hash(line.text)
        let t = snapshot.reduceMotion ? 0 : snapshot.visualTime

        return Canvas { context, size in
            for idx in 0..<visibleCount {
                let frag = fragments[idx % max(fragments.count, 1)]
                let s = FoliaDeterministicRandom.combine(lineSeed, UInt64(idx + 1) &* 0x9E3779B97F4A7C15)
                let baseX = 0.12 + FoliaDeterministicRandom.unit(s ^ 0x11) * 0.76
                let baseY = 0.14 + FoliaDeterministicRandom.unit(s ^ 0x22) * 0.72
                let driftX = sin(t * 0.25 + Double(idx) * 1.1) * 14.0
                let driftY = cos(t * 0.22 + Double(idx) * 0.8) * 10.0
                let rotDeg = (FoliaDeterministicRandom.unit(s ^ 0x33) * 2 - 1) * cfg.ambientMaximumTilt
                let scale = 0.82 + FoliaDeterministicRandom.unit(s ^ 0x44) * 0.56
                let alpha = min((0.10 + FoliaDeterministicRandom.unit(s ^ 0x55) * 0.10) * cfg.ambientOpacity, 0.30)
                let fontSize = CGFloat(max(cfg.ambientFontSize * 0.86, 20)) * CGFloat(scale)

                var drawCtx = context
                drawCtx.opacity = alpha
                drawCtx.translateBy(x: size.width * baseX + driftX, y: size.height * baseY + driftY)
                drawCtx.rotate(by: .degrees(rotDeg))
                let resolved = drawCtx.resolve(
                    Text(verbatim: frag)
                        .font(.system(size: fontSize, weight: cfg.fontWeight.swiftUIWeight))
                        .foregroundColor(accent)
                )
                drawCtx.draw(resolved, at: .zero, anchor: .center)
            }
        }
        .blur(radius: CGFloat(max(cfg.ambientBlur * 1.8, 0)))
        .allowsHitTesting(false)
    }
}
