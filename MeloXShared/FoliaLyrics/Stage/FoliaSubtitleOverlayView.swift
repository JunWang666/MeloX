import SwiftUI

/// Bottom subtitle overlay modeled on folia-major's `VisualizerSubtitleOverlay.tsx`:
/// displays active translation (and romanization) or previews upcoming 1–2 lines
/// with subtle blur and a soft dark radial glow halo behind the text.
struct FoliaSubtitleOverlayView: View {
    let runtime: FoliaRuntimeState
    let palette: FoliaThemePalette
    let showsTranslation: Bool
    let showsUpcoming: Bool
    let showsGlowBackdrop: Bool
    let prefersSerif: Bool
    let fontScale: Double
    let reduceMotion: Bool

    var body: some View {
        let primaryLine = runtime.displayLine
        let showsInterludeDots = runtime.isInterlude && primaryLine != nil
        let translation = showsTranslation && !showsInterludeDots ? primaryLine?.translation : nil
        let romanization = showsTranslation && !showsInterludeDots ? primaryLine?.romanization : nil
        let hasSecondary = (translation?.isEmpty == false) || (romanization?.isEmpty == false)
        let upcoming = showsUpcoming && !hasSecondary ? runtime.upcomingLines.prefix(2).map(\.text) : []

        if showsInterludeDots || hasSecondary || !upcoming.isEmpty {
            VStack(spacing: 6) {
                if showsInterludeDots {
                    HStack(spacing: 9) {
                        ForEach(0..<3, id: \.self) { idx in
                            let p = runtime.interludeProgress ?? 0.5
                            let threshold = Double(idx) / 3.0
                            let active = runtime.interludeProgress == nil
                                ? 0.55
                                : FoliaDeterministicRandom.clamped((p - threshold) * 3.0, to: 0...1)
                            Circle()
                                .fill(palette.accentColor.opacity(0.28 + active * 0.68))
                                .frame(width: 7, height: 7)
                                .scaleEffect(0.84 + active * 0.34)
                                .shadow(color: palette.glowColor.opacity(active * 0.55), radius: 6)
                        }
                    }
                    .padding(.bottom, upcoming.isEmpty ? 0 : 2)
                }

                if let romanization, !romanization.isEmpty, romanization != primaryLine?.text {
                    Text(verbatim: romanization)
                        .font(FoliaTypography.font(size: 13 * CGFloat(fontScale), weight: .regular, serif: prefersSerif))
                        .foregroundStyle(palette.secondaryTextColor.opacity(0.66))
                        .lineLimit(1)
                }

                if let translation, !translation.isEmpty, translation != primaryLine?.text {
                    Text(verbatim: translation)
                        .font(FoliaTypography.font(size: 17 * CGFloat(fontScale), weight: .medium, serif: prefersSerif))
                        .foregroundStyle(palette.secondaryTextColor.opacity(0.92))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
                } else if !upcoming.isEmpty {
                    ForEach(Array(upcoming.enumerated()), id: \.offset) { idx, text in
                        Text(verbatim: text)
                            .font(FoliaTypography.font(size: (idx == 0 ? 15 : 13) * CGFloat(fontScale), weight: .regular, serif: prefersSerif))
                            .foregroundStyle(palette.secondaryTextColor.opacity(idx == 0 ? 0.54 : 0.30))
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .background {
                if showsGlowBackdrop {
                    EllipticalGradient(
                        colors: [
                            palette.backgroundColor.opacity(0.72),
                            palette.backgroundColor.opacity(0.38),
                            .clear,
                        ],
                        center: .center,
                        startRadiusFraction: 0.05,
                        endRadiusFraction: 0.95
                    )
                    .padding(.horizontal, -38)
                    .padding(.vertical, -20)
                    .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: 760)
            .padding(.horizontal, 24)
            .id(primaryLine?.id ?? upcoming.first ?? "empty")
            .transition(.opacity.combined(with: .offset(y: 6)))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: primaryLine?.id)
            .allowsHitTesting(false)
        }
    }
}
