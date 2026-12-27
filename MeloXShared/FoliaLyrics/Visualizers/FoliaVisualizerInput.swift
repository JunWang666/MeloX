import CoreGraphics
import SwiftUI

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

/// Shared breathing instrumental indicator used when a track is instrumental or in an intro/interlude gap.
struct FoliaInterludeHeroView: View {
    let songTitle: String
    let artistName: String
    let palette: FoliaThemePalette
    let visualTime: TimeInterval
    let progress: Double?
    let audio: FoliaAudioEnergy
    let prefersSerif: Bool
    let reduceMotion: Bool

    var body: some View {
        let breath = reduceMotion ? 0.5 : (sin(visualTime * 1.1) * 0.5 + 0.5)
        VStack(spacing: 18) {
            if !songTitle.isEmpty {
                Text(verbatim: songTitle)
                    .font(FoliaTypography.font(size: 32, weight: .bold, serif: prefersSerif))
                    .foregroundStyle(palette.primaryTextColor.opacity(0.88))
                    .multilineTextAlignment(.center)
                    .shadow(color: palette.glowColor.opacity(0.35 + breath * 0.22), radius: 18)
                    .lineLimit(2)
            }
            if !artistName.isEmpty {
                Text(verbatim: artistName)
                    .font(FoliaTypography.font(size: 16, weight: .medium, serif: prefersSerif))
                    .foregroundStyle(palette.secondaryTextColor.opacity(0.72))
                    .lineLimit(1)
            }

            HStack(spacing: 12) {
                ForEach(0..<3, id: \.self) { idx in
                    let p = progress ?? 0.5
                    let threshold = Double(idx) / 3.0
                    let active = progress == nil
                        ? (sin(visualTime * 2.2 - Double(idx) * 0.8) * 0.5 + 0.5)
                        : FoliaDeterministicRandom.clamped((p - threshold) * 3.0, to: 0...1)
                    Circle()
                        .fill(palette.accentColor.opacity(0.28 + active * 0.72))
                        .frame(width: 9, height: 9)
                        .scaleEffect(0.8 + active * 0.48 + audio.beatPulse * 0.14)
                        .shadow(color: palette.glowColor.opacity(active * 0.7), radius: 8)
                }
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 36)
        .scaleEffect(1.0 + (reduceMotion ? 0 : breath * 0.015))
    }
}
