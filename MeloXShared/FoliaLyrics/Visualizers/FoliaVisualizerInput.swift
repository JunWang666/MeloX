import CoreGraphics
import SwiftUI

struct FoliaUpcomingTrack: Equatable, Sendable {
    let songID: Int
    let title: String
    let artist: String
    let artworkURL: URL?
    let duration: TimeInterval
    let lines: [LyricLine]
    let lyricsAdvanceTime: TimeInterval
    let autoMixProgress: Double?
    let autoMixIncomingStartTime: TimeInterval?
    let autoMixDuration: TimeInterval?
}

struct FoliaUpcomingChapter {
    let document: FoliaLyricDocument
    let artworkURL: URL?
    let crispCoverImage: CGImage?
    let palette: FoliaThemePalette?
    let lyricsAdvanceTime: TimeInterval
    let autoMixProgress: Double?
    let autoMixIncomingStartTime: TimeInterval?
    let autoMixDuration: TimeInterval?

    var estimatedIncomingPlaybackTime: TimeInterval? {
        guard let progress = autoMixProgress,
              let duration = autoMixDuration,
              duration > 0 else {
            return nil
        }
        let clamped = FoliaDeterministicRandom.clamped(progress, to: 0...1)
        let start = max(autoMixIncomingStartTime ?? 0, 0)
        return max(0, start + clamped * duration + lyricsAdvanceTime)
    }
}

struct FoliaVisualizerInput {
    let document: FoliaLyricDocument
    let runtime: FoliaRuntimeState
    let playbackTime: TimeInterval
    let visualTime: TimeInterval
    let palette: FoliaThemePalette
    let audio: FoliaAudioEnergy
    let intensity: FoliaAnimationIntensity
    let fontScale: Double
    let glowIntensity: Double
    let prefersSerif: Bool
    let luminousEnableWordRotation: Bool
    let partitaShowsGuideLines: Bool
    let pendoloShowsClockworkDecor: Bool
    let pendoloShowsCoverInDial: Bool
    let claddaghEllipseTiltDegrees: Double
    let dioramaShowsWaterReflection: Bool
    let dioramaShowsParticleField: Bool
    let artworkURL: URL?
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
    let coverImage: CGImage?
    let isPlaying: Bool
    let reduceMotion: Bool
    let onSeek: (TimeInterval) -> Void
    var crispCoverImage: CGImage? = nil
    var upcomingChapter: FoliaUpcomingChapter? = nil
    var unavailableMessage: String? = nil
}

enum FoliaTextMetrics {
    /// Estimates visual text width quickly in pure Swift without platform UIFont/NSFont dependencies.
    static func estimatedWidth(of text: String, fontSize: CGFloat, tracking: CGFloat = 0) -> CGFloat {
        var total: CGFloat = 0
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x4E00...0x9FFF).contains(v)
                || (0x3400...0x4DBF).contains(v)
                || (0x3000...0x30FF).contains(v)
                || (0xAC00...0xD7AF).contains(v)
                || (0xFF00...0xFFEF).contains(v) {
                total += fontSize * 1.02
            } else if v == 32 {
                total += fontSize * 0.30
            } else if v >= 65 && v <= 90 {
                total += fontSize * 0.68
            } else if "il1.,'\"|:;!()[]".unicodeScalars.contains(scalar) {
                total += fontSize * 0.32
            } else if "mwMW@#%".unicodeScalars.contains(scalar) {
                total += fontSize * 0.88
            } else {
                total += fontSize * 0.56
            }
            total += tracking
        }
        return max(total, fontSize * 0.25)
    }

    static func drawGlowText(
        in context: inout GraphicsContext,
        text: String,
        at point: CGPoint,
        font: Font,
        color: Color,
        glowColor: Color,
        glowRadius: CGFloat,
        glowStrength: Double,
        anchor: UnitPoint = .center
    ) {
        let resolved = context.resolve(Text(verbatim: text).font(font).foregroundColor(color))
        if glowStrength > 0.02 && glowRadius > 0.5 {
            context.drawLayer { layer in
                layer.addFilter(.shadow(color: glowColor.opacity(min(0.85 * glowStrength, 0.95)), radius: glowRadius))
                layer.addFilter(.shadow(color: glowColor.opacity(min(0.45 * glowStrength, 0.70)), radius: glowRadius * 2.0))
                layer.draw(resolved, at: point, anchor: anchor)
            }
        }
        context.draw(resolved, at: point, anchor: anchor)
    }
}
