import CoreGraphics
import SwiftUI

/// Shared breathing instrumental indicator used when a track is instrumental or in an intro/interlude gap.
struct FoliaInterludeHeroView: View {
    let songTitle: String
    let artistName: String
    var artworkURL: URL? = nil
    var upcomingLineText: String? = nil
    let palette: FoliaThemePalette
    let visualTime: TimeInterval
    let progress: Double?
    let audio: FoliaAudioEnergy
    let prefersSerif: Bool
    let reduceMotion: Bool

    var body: some View {
        let breath = reduceMotion ? 0.5 : (sin(visualTime * 1.1) * 0.5 + 0.5)
        VStack(spacing: 16) {
            if artworkURL != nil {
                FoliaCrispArtworkView(
                    artworkURL: artworkURL,
                    accentColor: palette.accentColor,
                    cornerRadius: 20
                )
                .frame(width: 152, height: 152)
                .scaleEffect(1.0 + (reduceMotion ? 0 : breath * 0.025 + audio.beatPulse * 0.015))
                .shadow(color: palette.glowColor.opacity(0.32 + breath * 0.18), radius: 26, y: 12)
                .shadow(color: .black.opacity(0.45), radius: 18, y: 10)
                .padding(.bottom, 4)
            }

            if !songTitle.isEmpty {
                Text(verbatim: songTitle)
                    .font(FoliaTypography.font(size: artworkURL != nil ? 28 : 32, weight: .bold, serif: prefersSerif))
                    .foregroundStyle(palette.primaryTextColor.opacity(0.90))
                    .multilineTextAlignment(.center)
                    .shadow(color: palette.glowColor.opacity(0.35 + breath * 0.22), radius: 18)
                    .lineLimit(2)
            }
            if !artistName.isEmpty {
                Text(verbatim: artistName)
                    .font(FoliaTypography.font(size: 16, weight: .medium, serif: prefersSerif))
                    .foregroundStyle(palette.secondaryTextColor.opacity(0.74))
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
            .padding(.top, 6)

            if let upcomingLineText, !upcomingLineText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(verbatim: upcomingLineText)
                    .font(FoliaTypography.font(size: 15, weight: .regular, serif: prefersSerif))
                    .foregroundStyle(palette.secondaryTextColor.opacity(0.56))
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, 36)
        .scaleEffect(1.0 + (reduceMotion ? 0 : breath * 0.015))
    }
}
