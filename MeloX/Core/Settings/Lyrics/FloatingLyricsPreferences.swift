import Foundation
import Observation

enum FloatingLyricsDisplayStyle: String, CaseIterable, Identifiable, Sendable {
    case classic
    case fullScreenLyrics

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classic: L10n.string("ui.floating_lyrics.style.classic")
        case .fullScreenLyrics: L10n.string("ui.floating_lyrics.style.fullscreen")
        }
    }

    var systemImage: String {
        switch self {
        case .classic: "pip"
        case .fullScreenLyrics: "sparkles.rectangle.stack"
        }
    }

    var description: String {
        switch self {
        case .classic: L10n.string("ui.floating_lyrics.style.classic")
        case .fullScreenLyrics: L10n.string("ui.floating_lyrics.style.fullscreen")
        }
    }
}

@MainActor
@Observable
final class FloatingLyricsPreferences {
    static let fontScaleRange = 0.75...1.35
    static let defaultFontScale = 1.0
    static let defaultDisplayStyle: FloatingLyricsDisplayStyle = .classic

    private enum Key {
        static let displayStyle = "floatingLyrics.displayStyle"
        static let showsPlayerButton = "floatingLyrics.showsPlayerButton"
        static let movesAirPlay = "floatingLyrics.movesAirPlay"
        static let showsTranslation = "floatingLyrics.showsTranslation"
        static let showsNextLine = "floatingLyrics.showsNextLine"
        static let backgroundOpacity = "floatingLyrics.backgroundOpacity"
        static let fontScale = "floatingLyrics.fontScale"
    }

    var displayStyle: FloatingLyricsDisplayStyle {
        didSet { defaults.set(displayStyle.rawValue, forKey: Key.displayStyle) }
    }

    var showsPlayerButton: Bool {
        didSet { defaults.set(showsPlayerButton, forKey: Key.showsPlayerButton) }
    }

    var movesAirPlay: Bool {
        didSet { defaults.set(movesAirPlay, forKey: Key.movesAirPlay) }
    }

    var usesAirPlaySlot: Bool { !showsPlayerButton && movesAirPlay }

    var showsTranslation: Bool {
        didSet {
            defaults.set(showsTranslation, forKey: Key.showsTranslation)
        }
    }

    var showsNextLine: Bool {
        didSet {
            defaults.set(showsNextLine, forKey: Key.showsNextLine)
        }
    }

    var backgroundOpacity: Double {
        didSet { defaults.set(backgroundOpacity, forKey: Key.backgroundOpacity) }
    }

    var fontScale: Double {
        didSet {
            defaults.set(fontScale, forKey: Key.fontScale)
        }
    }

    @ObservationIgnored
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        displayStyle = FloatingLyricsDisplayStyle(
            rawValue: defaults.string(forKey: Key.displayStyle) ?? ""
        ) ?? Self.defaultDisplayStyle
        backgroundOpacity = defaults.object(forKey: Key.backgroundOpacity) as? Double ?? 1
        showsPlayerButton = defaults.object(forKey: Key.showsPlayerButton) as? Bool ?? true
        movesAirPlay = defaults.bool(forKey: Key.movesAirPlay)
        showsTranslation = defaults.object(
            forKey: Key.showsTranslation
        ) as? Bool ?? true
        showsNextLine = defaults.object(
            forKey: Key.showsNextLine
        ) as? Bool ?? true

        let storedFontScale = defaults.object(
            forKey: Key.fontScale
        ) as? Double ?? Self.defaultFontScale
        fontScale = min(
            max(storedFontScale, Self.fontScaleRange.lowerBound),
            Self.fontScaleRange.upperBound
        )
    }

    func reset() {
        displayStyle = Self.defaultDisplayStyle
        showsPlayerButton = true
        movesAirPlay = false
        showsTranslation = true
        showsNextLine = true
        backgroundOpacity = 1
        fontScale = Self.defaultFontScale
    }
}
