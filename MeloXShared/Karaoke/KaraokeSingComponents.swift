import SwiftUI

/// Apple Music Sing-style diagonal microphone flanked by three four-point sparkles.
struct KaraokeSingGlyph: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Image(systemName: "mic.fill")
                .font(.system(size: size * 0.72, weight: .semibold))
                .rotationEffect(.degrees(40))

            Image(systemName: "sparkle")
                .font(.system(size: size * 0.34, weight: .semibold))
                .offset(x: -size * 0.36, y: -size * 0.24)

            Image(systemName: "sparkle")
                .font(.system(size: size * 0.38, weight: .semibold))
                .offset(x: size * 0.32, y: size * 0.16)

            Image(systemName: "sparkle")
                .font(.system(size: size * 0.24, weight: .semibold))
                .opacity(0.72)
                .offset(x: -size * 0.04, y: size * 0.38)
        }
        .frame(width: size, height: size)
    }
}

/// Compact top capsule toast showing karaoke vocal separation progress with optional cancel button.
struct KaraokePreparationToastView: View {
    let status: KaraokeVocalStatus
    var onCancel: (() -> Void)? = nil

    var body: some View {
        content
            .padding(.leading, 14)
            .padding(.trailing, onCancel != nil ? 8 : 14)
            .padding(.vertical, 7)
            .modifier(KaraokeToastSurface(isInteractive: onCancel != nil))
            .allowsHitTesting(onCancel != nil)
    }

    private var content: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                KaraokeSingGlyph(size: 15)
                    .foregroundStyle(.white)

                Text("ui.karaoke.preparing")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(1)

                if let rawProgress = status.preparationProgress {
                    let clamped = min(max(rawProgress, 0), 1)
                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(.white.opacity(0.24))
                        Capsule(style: .continuous)
                            .fill(.white.opacity(0.96))
                            .frame(width: max(4, 64 * CGFloat(clamped)))
                            .animation(.easeOut(duration: 0.18), value: clamped)
                    }
                    .frame(width: 64, height: 4)

                    Text(L10n.percent(clamped))
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.white.opacity(0.90))
                        .frame(minWidth: 30, alignment: .trailing)
                } else {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(.white)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isStaticText)

            if let onCancel {
                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.90))
                        .frame(width: 22, height: 22)
                        .background(.white.opacity(0.18), in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.string("ui.common.cancel"))
            }
        }
    }
}

private struct KaraokeToastSurface: ViewModifier {
    let isInteractive: Bool

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .background(.black.opacity(0.32), in: .capsule)
            .glassEffect(isInteractive ? .regular.interactive() : .regular, in: .capsule)
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.6)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
        #else
        if #available(macOS 26.0, *) {
            content
                .background(.black.opacity(0.32), in: .capsule)
                .glassEffect(isInteractive ? .regular.interactive() : .regular, in: .capsule)
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(.white.opacity(0.18), lineWidth: 0.6)
                        .allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
        } else {
            content
                .background(.ultraThinMaterial, in: .capsule)
                .background(.black.opacity(0.36), in: .capsule)
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(.white.opacity(0.22), lineWidth: 0.75)
                        .allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
        }
        #endif
    }
}
