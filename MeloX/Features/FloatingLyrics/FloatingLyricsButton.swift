import SwiftUI

struct FloatingLyricsButton: View {
    @Environment(PlayerStore.self) private var player
    @Environment(AppSettings.self) private var settings
    @Environment(FloatingLyricsController.self) private var floatingLyrics

    var usesGlassSurface = false
    var diameter: CGFloat = 44

    var body: some View {
        @Bindable var preferences = settings.floatingLyrics

        Menu {
            if floatingLyrics.isActive {
                Button(role: .destructive) {
                    floatingLyrics.stop()
                } label: {
                    Label("ui.floating_lyrics.close", systemImage: "pip.exit")
                }

                Divider()

                Picker(
                    "ui.floating_lyrics.style",
                    selection: Binding(
                        get: { preferences.displayStyle },
                        set: { floatingLyrics.start(with: $0) }
                    )
                ) {
                    ForEach(FloatingLyricsDisplayStyle.allCases) { style in
                        Label(style.title, systemImage: style.systemImage)
                            .tag(style)
                    }
                }
            } else {
                Section("ui.floating_lyrics.title") {
                    ForEach(FloatingLyricsDisplayStyle.allCases) { style in
                        Button {
                            floatingLyrics.start(with: style)
                        } label: {
                            Label(style.title, systemImage: style.systemImage)
                        }
                    }
                }
            }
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
        .menuOrder(.fixed)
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
