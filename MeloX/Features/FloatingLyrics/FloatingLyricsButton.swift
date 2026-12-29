import SwiftUI

struct FloatingLyricsButton: View {
    @Environment(PlayerStore.self) private var player
    @Environment(FloatingLyricsController.self) private var floatingLyrics

    var usesGlassSurface = false
    var diameter: CGFloat = 44

    var body: some View {
        Button {
            floatingLyrics.toggle()
        } label: {
            Image(
                systemName: floatingLyrics.isActive
                    ? "pip.exit"
                    : "pip.enter"
            )
            .font(
                usesGlassSurface
                    ? .system(size: diameter >= 40 ? 17 : 15, weight: .semibold)
                    : .title3
            )
            .foregroundStyle(
                usesGlassSurface
                    ? (floatingLyrics.isActive ? Color.black.opacity(0.82) : Color.white)
                    : Color.white
            )
            .frame(width: diameter, height: diameter)
            .background {
                if usesGlassSurface {
                    if floatingLyrics.isActive {
                        Circle()
                            .fill(.white.opacity(0.9))
                            .padding(3)
                    }
                } else {
                    Circle()
                        .fill(.white.opacity(floatingLyrics.isActive ? 0.2 : 0))
                }
            }
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .modifier(FloatingLyricsGlassModifier(isEnabled: usesGlassSurface, isActive: floatingLyrics.isActive))
        .disabled(
            player.currentSong == nil
                || (!floatingLyrics.isActive && !floatingLyrics.isPossible)
        )
        .accessibilityLabel(
            floatingLyrics.isActive
                ? L10n.string("ui.floating_lyrics.close")
                : L10n.string("ui.floating_lyrics.open")
        )
        .accessibilityHint("ui.floating_lyrics.picture_in_picture_hint")
    }
}

private struct FloatingLyricsGlassModifier: ViewModifier {
    let isEnabled: Bool
    let isActive: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            content.glassEffect(
                isActive ? .regular.interactive() : .clear.interactive(),
                in: .circle
            )
        } else {
            content
        }
    }
}
