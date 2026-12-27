import Foundation
import Observation

@MainActor
@Observable
final class FoliaLyricsPreferences {
    static let defaultMode: FoliaMode = .luminous
    static let defaultBackgroundStyle: FoliaBackgroundStyle = .latent
    static let defaultAnimationIntensity: FoliaAnimationIntensity = .normal
    static let defaultFontScale: Double = 1.0
    static let fontScaleRange: ClosedRange<Double> = 0.75...1.45
    static let defaultGlowIntensity: Double = 1.0
    static let glowIntensityRange: ClosedRange<Double> = 0.0...1.8
    static let defaultCladdaghTiltDegrees: Double = 42.0
    static let claddaghTiltRange: ClosedRange<Double> = 20.0...65.0

    private enum Key {
        static let mode = "foliaLyrics.mode"
        static let backgroundStyle = "foliaLyrics.backgroundStyle"
        static let animationIntensity = "foliaLyrics.animationIntensity"
        static let fontScale = "foliaLyrics.fontScale"
        static let glowIntensity = "foliaLyrics.glowIntensity"
        static let showsGeometricParticles = "foliaLyrics.showsGeometricParticles"
        static let showsTranslationSubtitle = "foliaLyrics.showsTranslationSubtitle"
        static let showsUpcomingSubtitle = "foliaLyrics.showsUpcomingSubtitle"
        static let showsSubtitleGlowBackdrop = "foliaLyrics.showsSubtitleGlowBackdrop"
        static let keepsScreenAwake = "foliaLyrics.keepsScreenAwake"
        static let prefersSerifTypography = "foliaLyrics.prefersSerifTypography"
        static let luminousEnableWordRotation = "foliaLyrics.luminousEnableWordRotation"
        static let partitaShowsGuideLines = "foliaLyrics.partitaShowsGuideLines"
        static let pendoloShowsClockworkDecor = "foliaLyrics.pendoloShowsClockworkDecor"
        static let pendoloShowsCoverInDial = "foliaLyrics.pendoloShowsCoverInDial"
        static let claddaghEllipseTiltDegrees = "foliaLyrics.claddaghEllipseTiltDegrees"
        static let dioramaShowsWaterReflection = "foliaLyrics.dioramaShowsWaterReflection"
        static let dioramaShowsParticleField = "foliaLyrics.dioramaShowsParticleField"
        static let monetBackgroundFullOverlay = "foliaLyrics.monetBackgroundFullOverlay"
        static let nomandEffect = "foliaLyrics.nomandEffect"
        static let monetMirrorsLayout = "foliaLyrics.monetMirrorsLayout"
        static let monetUsesSquarePortrait = "foliaLyrics.monetUsesSquarePortrait"
        static let monetUsesLineSpectrum = "foliaLyrics.monetUsesLineSpectrum"
        static let cappellaShowsEmoMessages = "foliaLyrics.cappellaShowsEmoMessages"
        static let sonnetShowsOuterFrame = "foliaLyrics.sonnetShowsOuterFrame"
        static let temperaHighContrastBlocks = "foliaLyrics.temperaHighContrastBlocks"
        static let nebbiaScene = "foliaLyrics.nebbiaScene"
        static let metaphorInvertColors = "foliaLyrics.metaphorInvertColors"
        static let hanabiShowsCollage = "foliaLyrics.hanabiShowsCollage"
        static let tuneScene = "foliaLyrics.tuneScene"
        static let machiScene = "foliaLyrics.machiScene"
    }

    var mode: FoliaMode {
        didSet { defaults.set(mode.rawValue, forKey: Key.mode) }
    }

    var backgroundStyle: FoliaBackgroundStyle {
        didSet { defaults.set(backgroundStyle.rawValue, forKey: Key.backgroundStyle) }
    }

    var animationIntensity: FoliaAnimationIntensity {
        didSet { defaults.set(animationIntensity.rawValue, forKey: Key.animationIntensity) }
    }

    var fontScale: Double {
        didSet { defaults.set(fontScale, forKey: Key.fontScale) }
    }

    var glowIntensity: Double {
        didSet { defaults.set(glowIntensity, forKey: Key.glowIntensity) }
    }

    var showsGeometricParticles: Bool {
        didSet { defaults.set(showsGeometricParticles, forKey: Key.showsGeometricParticles) }
    }

    var showsTranslationSubtitle: Bool {
        didSet { defaults.set(showsTranslationSubtitle, forKey: Key.showsTranslationSubtitle) }
    }

    var showsUpcomingSubtitle: Bool {
        didSet { defaults.set(showsUpcomingSubtitle, forKey: Key.showsUpcomingSubtitle) }
    }

    var showsSubtitleGlowBackdrop: Bool {
        didSet { defaults.set(showsSubtitleGlowBackdrop, forKey: Key.showsSubtitleGlowBackdrop) }
    }

    var keepsScreenAwake: Bool {
        didSet { defaults.set(keepsScreenAwake, forKey: Key.keepsScreenAwake) }
    }

    var prefersSerifTypography: Bool {
        didSet { defaults.set(prefersSerifTypography, forKey: Key.prefersSerifTypography) }
    }

    var luminousEnableWordRotation: Bool {
        didSet { defaults.set(luminousEnableWordRotation, forKey: Key.luminousEnableWordRotation) }
    }

    var partitaShowsGuideLines: Bool {
        didSet { defaults.set(partitaShowsGuideLines, forKey: Key.partitaShowsGuideLines) }
    }

    var pendoloShowsClockworkDecor: Bool {
        didSet { defaults.set(pendoloShowsClockworkDecor, forKey: Key.pendoloShowsClockworkDecor) }
    }

    var pendoloShowsCoverInDial: Bool {
        didSet { defaults.set(pendoloShowsCoverInDial, forKey: Key.pendoloShowsCoverInDial) }
    }

    var claddaghEllipseTiltDegrees: Double {
        didSet { defaults.set(claddaghEllipseTiltDegrees, forKey: Key.claddaghEllipseTiltDegrees) }
    }

    var dioramaShowsWaterReflection: Bool {
        didSet { defaults.set(dioramaShowsWaterReflection, forKey: Key.dioramaShowsWaterReflection) }
    }

    var dioramaShowsParticleField: Bool {
        didSet { defaults.set(dioramaShowsParticleField, forKey: Key.dioramaShowsParticleField) }
    }

    var monetBackgroundFullOverlay: Bool {
        didSet { defaults.set(monetBackgroundFullOverlay, forKey: Key.monetBackgroundFullOverlay) }
    }

    var nomandEffect: FoliaNomandEffect {
        didSet { defaults.set(nomandEffect.rawValue, forKey: Key.nomandEffect) }
    }

    var monetMirrorsLayout: Bool {
        didSet { defaults.set(monetMirrorsLayout, forKey: Key.monetMirrorsLayout) }
    }

    var monetUsesSquarePortrait: Bool {
        didSet { defaults.set(monetUsesSquarePortrait, forKey: Key.monetUsesSquarePortrait) }
    }

    var monetUsesLineSpectrum: Bool {
        didSet { defaults.set(monetUsesLineSpectrum, forKey: Key.monetUsesLineSpectrum) }
    }

    var cappellaShowsEmoMessages: Bool {
        didSet { defaults.set(cappellaShowsEmoMessages, forKey: Key.cappellaShowsEmoMessages) }
    }

    var sonnetShowsOuterFrame: Bool {
        didSet { defaults.set(sonnetShowsOuterFrame, forKey: Key.sonnetShowsOuterFrame) }
    }

    var temperaHighContrastBlocks: Bool {
        didSet { defaults.set(temperaHighContrastBlocks, forKey: Key.temperaHighContrastBlocks) }
    }

    var nebbiaScene: FoliaNebbiaScene {
        didSet { defaults.set(nebbiaScene.rawValue, forKey: Key.nebbiaScene) }
    }

    var metaphorInvertColors: Bool {
        didSet { defaults.set(metaphorInvertColors, forKey: Key.metaphorInvertColors) }
    }

    var hanabiShowsCollage: Bool {
        didSet { defaults.set(hanabiShowsCollage, forKey: Key.hanabiShowsCollage) }
    }

    var tuneScene: FoliaTuneScene {
        didSet { defaults.set(tuneScene.rawValue, forKey: Key.tuneScene) }
    }

    var machiScene: FoliaMachiScene {
        didSet { defaults.set(machiScene.rawValue, forKey: Key.machiScene) }
    }

    @ObservationIgnored
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mode = FoliaMode(rawValue: defaults.string(forKey: Key.mode) ?? "") ?? Self.defaultMode
        backgroundStyle = FoliaBackgroundStyle(rawValue: defaults.string(forKey: Key.backgroundStyle) ?? "") ?? Self.defaultBackgroundStyle
        animationIntensity = FoliaAnimationIntensity(rawValue: defaults.string(forKey: Key.animationIntensity) ?? "") ?? Self.defaultAnimationIntensity
        fontScale = FoliaDeterministicRandom.clamped(
            defaults.object(forKey: Key.fontScale) as? Double ?? Self.defaultFontScale,
            to: Self.fontScaleRange
        )
        glowIntensity = FoliaDeterministicRandom.clamped(
            defaults.object(forKey: Key.glowIntensity) as? Double ?? Self.defaultGlowIntensity,
            to: Self.glowIntensityRange
        )
        showsGeometricParticles = defaults.object(forKey: Key.showsGeometricParticles) as? Bool ?? true
        showsTranslationSubtitle = defaults.object(forKey: Key.showsTranslationSubtitle) as? Bool ?? true
        showsUpcomingSubtitle = defaults.object(forKey: Key.showsUpcomingSubtitle) as? Bool ?? true
        showsSubtitleGlowBackdrop = defaults.object(forKey: Key.showsSubtitleGlowBackdrop) as? Bool ?? true
        keepsScreenAwake = defaults.object(forKey: Key.keepsScreenAwake) as? Bool ?? true
        prefersSerifTypography = defaults.object(forKey: Key.prefersSerifTypography) as? Bool ?? false
        luminousEnableWordRotation = defaults.object(forKey: Key.luminousEnableWordRotation) as? Bool ?? true
        partitaShowsGuideLines = defaults.object(forKey: Key.partitaShowsGuideLines) as? Bool ?? true
        pendoloShowsClockworkDecor = defaults.object(forKey: Key.pendoloShowsClockworkDecor) as? Bool ?? true
        pendoloShowsCoverInDial = defaults.object(forKey: Key.pendoloShowsCoverInDial) as? Bool ?? true
        claddaghEllipseTiltDegrees = FoliaDeterministicRandom.clamped(
            defaults.object(forKey: Key.claddaghEllipseTiltDegrees) as? Double ?? Self.defaultCladdaghTiltDegrees,
            to: Self.claddaghTiltRange
        )
        dioramaShowsWaterReflection = defaults.object(forKey: Key.dioramaShowsWaterReflection) as? Bool ?? true
        dioramaShowsParticleField = defaults.object(forKey: Key.dioramaShowsParticleField) as? Bool ?? true
        monetBackgroundFullOverlay = defaults.object(forKey: Key.monetBackgroundFullOverlay) as? Bool ?? false
        nomandEffect = FoliaNomandEffect(rawValue: defaults.string(forKey: Key.nomandEffect) ?? "") ?? .flutedGlass
        monetMirrorsLayout = defaults.object(forKey: Key.monetMirrorsLayout) as? Bool ?? false
        monetUsesSquarePortrait = defaults.object(forKey: Key.monetUsesSquarePortrait) as? Bool ?? false
        monetUsesLineSpectrum = defaults.object(forKey: Key.monetUsesLineSpectrum) as? Bool ?? false
        cappellaShowsEmoMessages = defaults.object(forKey: Key.cappellaShowsEmoMessages) as? Bool ?? true
        sonnetShowsOuterFrame = defaults.object(forKey: Key.sonnetShowsOuterFrame) as? Bool ?? true
        temperaHighContrastBlocks = defaults.object(forKey: Key.temperaHighContrastBlocks) as? Bool ?? true
        nebbiaScene = FoliaNebbiaScene(rawValue: defaults.string(forKey: Key.nebbiaScene) ?? "") ?? .rainyCity
        metaphorInvertColors = defaults.object(forKey: Key.metaphorInvertColors) as? Bool ?? false
        hanabiShowsCollage = defaults.object(forKey: Key.hanabiShowsCollage) as? Bool ?? true
        tuneScene = FoliaTuneScene(rawValue: defaults.string(forKey: Key.tuneScene) ?? "") ?? .auto
        machiScene = FoliaMachiScene(rawValue: defaults.string(forKey: Key.machiScene) ?? "") ?? .auto
    }

    func reset() {
        mode = Self.defaultMode
        backgroundStyle = Self.defaultBackgroundStyle
        animationIntensity = Self.defaultAnimationIntensity
        fontScale = Self.defaultFontScale
        glowIntensity = Self.defaultGlowIntensity
        showsGeometricParticles = true
        showsTranslationSubtitle = true
        showsUpcomingSubtitle = true
        showsSubtitleGlowBackdrop = true
        keepsScreenAwake = true
        prefersSerifTypography = false
        luminousEnableWordRotation = true
        partitaShowsGuideLines = true
        pendoloShowsClockworkDecor = true
        pendoloShowsCoverInDial = true
        claddaghEllipseTiltDegrees = Self.defaultCladdaghTiltDegrees
        dioramaShowsWaterReflection = true
        dioramaShowsParticleField = true
        monetBackgroundFullOverlay = false
        nomandEffect = .flutedGlass
        monetMirrorsLayout = false
        monetUsesSquarePortrait = false
        monetUsesLineSpectrum = false
        cappellaShowsEmoMessages = true
        sonnetShowsOuterFrame = true
        temperaHighContrastBlocks = true
        nebbiaScene = .rainyCity
        metaphorInvertColors = false
        hanabiShowsCollage = true
        tuneScene = .auto
        machiScene = .auto
    }
}
