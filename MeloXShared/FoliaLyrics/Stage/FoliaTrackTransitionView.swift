import SwiftUI

struct FoliaTrackTransitionContext: Equatable, Sendable {
    let incomingSongID: Int
    let incomingTitle: String
    let incomingArtist: String
    let incomingArtworkURL: URL?
    let progress: Double?
    let isAutoMix: Bool
}

struct FoliaTrackTransitionCard: View {
    let context: FoliaTrackTransitionContext
    let palette: FoliaThemePalette
    var upcomingLineText: String? = nil
    var prefersSerif: Bool = false
    var reduceMotion: Bool = false

    private var clampedProgress: Double? {
        guard let progress = context.progress, progress.isFinite else { return nil }
        return FoliaDeterministicRandom.clamped(progress, to: 0...1)
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 6) {
                Image(systemName: context.isAutoMix ? "waveform" : "music.note")
                    .font(.caption.weight(.semibold))
                Text(L10n.string(context.isAutoMix ? "ui.player.mixing" : "ui.player.up_next"))
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(palette.primaryTextColor.opacity(0.92))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background {
                Capsule(style: .continuous)
                    .fill(palette.backgroundColor.opacity(0.55))
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(.white.opacity(0.20), lineWidth: 0.75)
                    }
            }

            FoliaCrispArtworkView(
                artworkURL: context.incomingArtworkURL,
                accentColor: palette.accentColor,
                cornerRadius: 22
            )
            .frame(width: 164, height: 164)
            .shadow(color: palette.glowColor.opacity(0.42), radius: 30, y: 12)
            .shadow(color: .black.opacity(0.52), radius: 22, y: 14)
            .scaleEffect(reduceMotion ? 1.0 : (0.94 + CGFloat(clampedProgress ?? 1.0) * 0.06))

            VStack(spacing: 6) {
                if !context.incomingTitle.isEmpty {
                    Text(verbatim: context.incomingTitle)
                        .font(FoliaTypography.font(size: 26, weight: .bold, serif: prefersSerif))
                        .foregroundStyle(palette.primaryTextColor.opacity(0.96))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .shadow(color: palette.glowColor.opacity(0.32), radius: 14)
                }

                if !context.incomingArtist.isEmpty {
                    Text(verbatim: context.incomingArtist)
                        .font(FoliaTypography.font(size: 15, weight: .medium, serif: prefersSerif))
                        .foregroundStyle(palette.secondaryTextColor.opacity(0.80))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: 340)

            if let progress = clampedProgress {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(.white.opacity(0.18))
                        Capsule(style: .continuous)
                            .fill(palette.accentColor.opacity(0.94))
                            .frame(width: max(6, proxy.size.width * CGFloat(progress)))
                            .shadow(color: palette.glowColor.opacity(0.65), radius: 6)
                    }
                }
                .frame(width: 180, height: 4)
                .padding(.top, 2)
            }

            if let upcomingLineText, !upcomingLineText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(verbatim: upcomingLineText)
                    .font(FoliaTypography.font(size: 14, weight: .regular, serif: prefersSerif))
                    .foregroundStyle(palette.secondaryTextColor.opacity(0.64))
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .padding(.top, 2)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .background {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(
                    RadialGradient(
                        colors: [
                            palette.backgroundColor.opacity(0.56),
                            palette.backgroundColor.opacity(0.28),
                            .clear,
                        ],
                        center: .center,
                        startRadius: 24,
                        endRadius: 260
                    )
                )
        }
        .allowsHitTesting(false)
    }
}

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
