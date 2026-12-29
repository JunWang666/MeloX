import SwiftUI

@MainActor
enum NowPlayingHeartModeActions {
    static func toggle(
        enable: Bool,
        player: PlayerStore,
        library: LibraryStore
    ) {
        guard !player.isListenTogetherSessionActive else { return }
        guard enable else {
            player.disableHeartMode()
            player.presentModeToast(
                systemImage: "heart.slash",
                title: L10n.string("ui.heart_mode.toast_off")
            )
            return
        }

        guard !player.isStartingHeartMode else { return }
        guard library.isLoggedIn else {
            player.presentModeToast(
                systemImage: "exclamationmark.circle.fill",
                title: L10n.string("ui.error.api.login_required"),
                tone: .warning
            )
            return
        }
        guard library.canStartHeartMode,
              let playlistID = library.likedPlaylistID else {
            player.presentModeToast(
                systemImage: "heart.slash",
                title: L10n.string("ui.home.error.liked_songs_required"),
                tone: .warning
            )
            return
        }

        let currentSongIsLiked = player.currentSong.map {
            library.contains(song: $0)
        } ?? false
        let fallbackSeedSongID = library.randomHeartModeSeedSongID()

        Task { @MainActor in
            do {
                try await player.activateHeartModeFromCurrentSong(
                    playlistID: playlistID,
                    currentSongIsLiked: currentSongIsLiked,
                    fallbackSeedSongID: fallbackSeedSongID
                )
                player.presentModeToast(
                    systemImage: "heart.fill",
                    title: L10n.string("ui.heart_mode.toast_on"),
                    tone: .heartMode
                )
            } catch is CancellationError {
                return
            } catch {
                player.presentModeToast(
                    systemImage: "exclamationmark.circle.fill",
                    title: error.localizedDescription,
                    tone: .warning
                )
            }
        }
    }

    static func reroll(
        player: PlayerStore,
        library: LibraryStore
    ) {
        guard !player.isListenTogetherSessionActive else { return }
        if player.isHeartModeActive {
            guard !player.isStartingHeartMode else { return }
            guard library.isLoggedIn else {
                player.presentModeToast(
                    systemImage: "exclamationmark.circle.fill",
                    title: L10n.string("ui.error.api.login_required"),
                    tone: .warning
                )
                return
            }
            guard library.canStartHeartMode,
                  let playlistID = library.likedPlaylistID,
                  let seedSongID = library.randomHeartModeSeedSongID(excluding: player.currentSong?.id) else {
                player.presentModeToast(
                    systemImage: "heart.slash",
                    title: L10n.string("ui.home.error.liked_songs_required"),
                    tone: .warning
                )
                return
            }
            let currentSongIsLiked = player.currentSong.map {
                library.contains(song: $0)
            } ?? false

            Task { @MainActor in
                do {
                    try await player.rerollHeartMode(
                        playlistID: playlistID,
                        seedSongID: seedSongID,
                        currentSongIsLiked: currentSongIsLiked
                    )
                    player.presentModeToast(
                        systemImage: "arrow.clockwise",
                        title: L10n.string("ui.player.toast.rerolled_heart_mode"),
                        tone: .heartMode
                    )
                } catch is CancellationError {
                    return
                } catch {
                    player.presentModeToast(
                        systemImage: "exclamationmark.circle.fill",
                        title: error.localizedDescription,
                        tone: .warning
                    )
                }
            }
        } else if player.isShuffled {
            guard !player.isReshuffling else { return }
            Task { @MainActor in
                if await player.reshuffleUpcomingQueue() {
                    player.presentModeToast(
                        systemImage: "shuffle",
                        title: L10n.string("ui.player.toast.reshuffled")
                    )
                }
            }
        }
    }
}

struct NowPlayingPlaybackModeMenu: View {
    enum Style {
        case iconOnly
        case labeledPill
        case compactCard
    }

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(PlayerStore.self) private var player
    @Environment(LibraryStore.self) private var library

    var style: Style = .iconOnly

    @State private var iconBounceToken = 0

    private let standardModes: [NowPlayingPlaybackMode] = [
        .sequential,
        .repeatAll,
        .repeatOne,
        .shuffle,
    ]

    private var currentMode: NowPlayingPlaybackMode {
        player.activePlaybackMode
    }

    private var iconColor: Color {
        switch currentMode {
        case .heartMode:
            .pink
        case .repeatAll, .repeatOne, .shuffle:
            .red
        case .sequential:
            .white.opacity(style == .iconOnly ? 0.58 : 0.86)
        }
    }

    private var standardModeSelection: Binding<NowPlayingPlaybackMode?> {
        Binding(
            get: {
                player.isHeartModeActive ? nil : player.activePlaybackMode
            },
            set: { newValue in
                guard let mode = newValue else { return }
                player.applyStandardPlaybackMode(mode)
                player.presentModeToast(
                    systemImage: mode.systemImage,
                    title: mode.title
                )
                iconBounceToken += 1
            }
        )
    }

    private var heartModeBinding: Binding<Bool> {
        Binding(
            get: { player.isHeartModeActive },
            set: { enabled in
                NowPlayingHeartModeActions.toggle(
                    enable: enabled,
                    player: player,
                    library: library
                )
            }
        )
    }

    var body: some View {
        let menu = Menu {
            Picker("ui.player.playback_mode", selection: standardModeSelection) {
                ForEach(standardModes) { mode in
                    Label(mode.title, systemImage: mode.systemImage)
                        .tag(Optional(mode))
                }
            }

            Divider()

            Toggle(isOn: heartModeBinding) {
                Label("ui.home.action.heart_mode", systemImage: "heart.fill")
            }
            .disabled(player.isListenTogetherSessionActive || player.isStartingHeartMode)

            if (player.isHeartModeActive || player.isShuffled) && !player.isListenTogetherSessionActive {
                Button {
                    NowPlayingHeartModeActions.reroll(
                        player: player,
                        library: library
                    )
                } label: {
                    Label("ui.player.reroll_queue", systemImage: "arrow.clockwise")
                }
                .disabled(player.isStartingHeartMode || player.isReshuffling)
            }
        } label: {
            menuLabel
        }
        .menuOrder(.fixed)
        .onChange(of: player.activePlaybackMode) {
            iconBounceToken += 1
        }
        .accessibilityLabel("ui.player.playback_mode")
        .accessibilityValue(currentMode.title)
        .accessibilityIdentifier(
            style == .iconOnly
                ? "tablet-player-playback-mode"
                : "queue-mode-menu"
        )

        if style == .compactCard {
            menu
                .tint(.white)
        } else {
            menu
                .buttonStyle(.glass(.clear))
                .buttonBorderShape(style == .iconOnly ? .circle : .capsule)
                .controlSize(.regular)
        }
    }

    @ViewBuilder
    private var menuLabel: some View {
        switch style {
        case .iconOnly:
            modeIcon
                .frame(width: 24, height: 24)
        case .labeledPill:
            HStack(spacing: 6) {
                modeIcon
                Text(currentMode.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.horizontal, 4)
            .frame(minHeight: 24)
        case .compactCard:
            HStack(spacing: 5) {
                modeIcon
                Text(currentMode.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(.white.opacity(0.14), in: Capsule())
            .contentShape(Capsule())
        }
    }

    @ViewBuilder
    private var modeIcon: some View {
        let iconSize: CGFloat = switch style {
        case .iconOnly: 16
        case .labeledPill: 15
        case .compactCard: 13
        }
        if player.isStartingHeartMode {
            Image(systemName: "heart.fill")
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(.pink)
                .symbolEffect(.pulse, isActive: !accessibilityReduceMotion)
        } else {
            Image(systemName: currentMode.systemImage)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(iconColor)
                .contentTransition(
                    accessibilityReduceMotion
                        ? .identity
                        : .symbolEffect(.replace.downUp.wholeSymbol)
                )
                .symbolEffect(
                    .bounce,
                    value: accessibilityReduceMotion ? 0 : iconBounceToken
                )
                .animation(
                    accessibilityReduceMotion ? nil : .snappy(duration: 0.25),
                    value: currentMode
                )
        }
    }
}

struct NowPlayingModeToastView: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    let toast: PlaybackModeToast

    private var iconColor: Color {
        switch toast.tone {
        case .heartMode:
            .pink
        case .warning:
            .orange
        case .standard:
            .white
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: toast.systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(iconColor)
                .symbolEffect(
                    .bounce,
                    value: accessibilityReduceMotion ? nil : toast.id
                )

            Text(toast.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .capsule)
        .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
        .padding(.horizontal, 24)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}

struct HeartModeTrackOriginBadge: View {
    let origin: HeartModeTrackOrigin
    var isOnDarkSurface = true

    private var iconName: String {
        switch origin {
        case .liked: "heart.fill"
        case .recommended: "sparkles"
        }
    }

    private var labelKey: LocalizedStringKey {
        switch origin {
        case .liked: "ui.heart_mode.origin.liked"
        case .recommended: "ui.heart_mode.origin.recommended"
        }
    }

    private var foregroundColor: Color {
        switch (origin, isOnDarkSurface) {
        case (.liked, true):
            Color(red: 1.0, green: 0.45, blue: 0.62)
        case (.liked, false):
            .pink
        case (.recommended, true):
            .white.opacity(0.86)
        case (.recommended, false):
            .secondary
        }
    }

    private var backgroundColor: Color {
        switch (origin, isOnDarkSurface) {
        case (.liked, true):
            .pink.opacity(0.22)
        case (.liked, false):
            .pink.opacity(0.14)
        case (.recommended, true):
            .white.opacity(0.14)
        case (.recommended, false):
            .secondary.opacity(0.14)
        }
    }

    private var strokeColor: Color {
        switch (origin, isOnDarkSurface) {
        case (.liked, true):
            .pink.opacity(0.36)
        case (.recommended, true):
            .white.opacity(0.22)
        case (_, false):
            .clear
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: iconName)
                .font(.system(size: 9, weight: .semibold))
            Text(labelKey)
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(foregroundColor)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(backgroundColor, in: .capsule)
        .overlay {
            if isOnDarkSurface {
                Capsule()
                    .stroke(strokeColor, lineWidth: 0.5)
            }
        }
        .fixedSize()
    }
}
