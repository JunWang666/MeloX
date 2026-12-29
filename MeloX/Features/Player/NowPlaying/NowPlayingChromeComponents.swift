import SwiftUI
import UIKit

struct NowPlayingCornerAvoidance: Equatable, Sendable {
    let topBarHeight: CGFloat
    let topTrailingPadding: CGFloat
    let bottomTrailingPadding: CGFloat
    let bottomSafePadding: CGFloat

    init(proxy: GeometryProxy) {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let corners = proxy.containerCornerInsets
        let safeTop = proxy.safeAreaInsets.top

        if corners.topLeading.height > 0 {
            topBarHeight = max(38, corners.topLeading.height + 4)
        } else if corners.topLeading.width > 0 || isPad {
            topBarHeight = max(38, 42 - safeTop)
        } else {
            topBarHeight = 30
        }

        topTrailingPadding = max(16, corners.topTrailing.width + 8)
        bottomTrailingPadding = max(16, corners.bottomTrailing.width + 8)
        bottomSafePadding = max(isPad ? 12 : 6, corners.bottomTrailing.height)
    }

    static func topLeadingControlsInset(for proxy: GeometryProxy, base: CGFloat = 12) -> CGFloat {
        let corners = proxy.containerCornerInsets
        if corners.topLeading.height > 0 {
            return max(base, corners.topLeading.height + 8)
        }
        if corners.topLeading.width > 0 {
            return max(base, 48 - proxy.safeAreaInsets.top)
        }
        if UIDevice.current.userInterfaceIdiom == .pad {
            return max(base, 48 - proxy.safeAreaInsets.top)
        }
        return base
    }
}

struct NowPlayingTopChromeBar: View {
    let cornerAvoidance: NowPlayingCornerAvoidance
    let onDismiss: () -> Void

    var body: some View {
        Button(action: onDismiss) {
            Capsule()
                .fill(.white.opacity(0.45))
                .frame(width: 38, height: 5)
                .padding(.vertical, 10)
                .padding(.horizontal, 36)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .frame(height: cornerAvoidance.topBarHeight)
        .accessibilityLabel("ui.player.collapse")
        .accessibilityHint("ui.player.collapse_hint")
        .accessibilityIdentifier("tablet-player-collapse")
    }
}

struct NowPlayingTabBar: View {
    enum Style: Equatable {
        case compact(itemHeight: CGFloat)
        case splitPanel(itemHeight: CGFloat)

        var itemHeight: CGFloat {
            switch self {
            case .compact(let height), .splitPanel(let height):
                height
            }
        }
    }

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    let style: Style
    @Binding var page: NowPlayingPage
    let isPodcastProgram: Bool
    var showsCommentsTab: Bool = true
    var segmentWidthOverride: CGFloat? = nil

    @Namespace private var tabNamespace

    private var tabs: [NowPlayingPage] {
        switch style {
        case .compact:
            if isPodcastProgram {
                return [.artwork, .queue]
            }
            return showsCommentsTab ? [.artwork, .lyrics, .queue, .comments] : [.artwork, .lyrics, .queue]
        case .splitPanel:
            if isPodcastProgram {
                return [.queue]
            }
            return showsCommentsTab ? [.lyrics, .queue, .comments] : [.lyrics, .queue]
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.self) { destination in
                tabButton(for: destination)
            }
        }
        .padding(3)
        .glassEffect(.clear.interactive(), in: .capsule)
    }

    private func tabButton(for destination: NowPlayingPage) -> some View {
        let isSelected = page == destination

        return Button {
            select(destination)
        } label: {
            tabLabel(for: destination, isSelected: isSelected)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(.white.opacity(0.90))
                            .matchedGeometryEffect(
                                id: "now-playing-active-tab",
                                in: tabNamespace
                            )
                    }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityTitle(for: destination))
        .accessibilityIdentifier("tablet-page-\(destination.rawValue)")
        .accessibilityValue(
            isSelected
                ? L10n.string("ui.common.selected")
                : L10n.string("ui.common.not_selected")
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func tabLabel(for destination: NowPlayingPage, isSelected: Bool) -> some View {
        let foreground = isSelected ? Color.black.opacity(0.86) : Color.white.opacity(0.76)
        let itemHeight = style.itemHeight
        let segmentWidth: CGFloat = {
            if let segmentWidthOverride {
                return segmentWidthOverride
            }
            if tabs.count >= 4 {
                if itemHeight >= 40 { return 38 }
                if itemHeight >= 36 { return 32 }
                return 28
            }
            return itemHeight >= 40 ? 42 : 36
        }()
        let segmentHeight = max(28, itemHeight - 6)
        let iconSize: CGFloat = destination == .comments
            ? (itemHeight >= 40 ? 14 : 13)
            : (itemHeight >= 40 ? 15 : 14)

        Image(systemName: symbolName(for: destination, isSelected: isSelected))
            .font(.system(size: iconSize, weight: .semibold))
            .foregroundStyle(foreground)
            .frame(width: segmentWidth, height: segmentHeight)
    }

    private func symbolName(for destination: NowPlayingPage, isSelected: Bool) -> String {
        switch destination {
        case .artwork:
            "play.fill"
        case .lyrics:
            isSelected ? "quote.bubble.fill" : "quote.bubble"
        case .queue:
            "list.bullet"
        case .comments:
            isSelected ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right"
        }
    }

    private func accessibilityTitle(for destination: NowPlayingPage) -> LocalizedStringKey {
        switch destination {
        case .artwork:
            "ui.player.now_playing"
        case .lyrics:
            "ui.settings.lyrics.title"
        case .queue:
            "ui.player.queue"
        case .comments:
            "ui.comments.title"
        }
    }

    private func select(_ destination: NowPlayingPage) {
        guard page != destination else { return }
        withAnimation(
            accessibilityReduceMotion
                ? nil
                : .spring(response: 0.28, dampingFraction: 0.84)
        ) {
            page = destination
        }
    }
}

struct NowPlayingUtilityButtons: View {
    @Environment(AppSettings.self) private var settings

    let song: Song
    let showsLyricsSpecificTools: Bool
    let lyricsIsEmpty: Bool
    let hasTranslations: Bool
    let hasRomanizations: Bool
    var diameter: CGFloat = 42
    let onExpandLyrics: () -> Void

    private var spacing: CGFloat {
        if diameter >= 40 { return 8 }
        if diameter >= 36 { return 6 }
        return 4
    }

    var body: some View {
        GlassEffectContainer(spacing: spacing) {
            HStack(spacing: spacing) {
                if settings.floatingLyrics.showsPlayerButton {
                    FloatingLyricsButton(usesGlassSurface: true, diameter: diameter)
                } else if settings.floatingLyrics.usesAirPlaySlot && !song.isPodcastProgram {
                    AudioRoutePicker()
                        .frame(width: diameter, height: diameter)
                        .glassEffect(.clear.interactive(), in: .circle)
                }

                if showsLyricsSpecificTools && (hasTranslations || hasRomanizations) {
                    NowPlayingLyricsLanguageButton(
                        hasTranslations: hasTranslations,
                        hasRomanizations: hasRomanizations,
                        usesGlassSurface: true,
                        diameter: diameter
                    )
                }

                if !song.isPodcastProgram {
                    NowPlayingKaraokeControl(usesGlassSurface: true, buttonSize: diameter)
                }

                if !song.isPodcastProgram && !lyricsIsEmpty {
                    Button(action: onExpandLyrics) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: diameter >= 40 ? 16 : 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: diameter, height: diameter)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.interactive(), in: .circle)
                    .accessibilityLabel(
                        settings.lyricsStyle == .textPV
                            ? L10n.string("ui.settings.lyrics.style.text_pv")
                            : L10n.string("ui.fullscreen_lyrics.title")
                    )
                }
            }
        }
    }
}

struct NowPlayingCompactSongHeader: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(PlayerStore.self) private var player

    let song: Song
    let onSelectPlayback: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onSelectPlayback) {
                HStack(spacing: 10) {
                    ArtworkImage(url: song.album?.artworkURL, cornerRadius: 8)
                        .frame(width: 40, height: 40)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            song.markedTitle
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .truncationMode(.tail)

                            ListenTogetherNowPlayingBadge()
                        }

                        Text(song.artistText)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.64))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .accessibilityHint(L10n.string("ui.player.now_playing"))

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        player.togglePlayback()
                    } label: {
                        Group {
                            if player.isLoading {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(.white)
                            } else {
                                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .contentTransition(
                                        accessibilityReduceMotion
                                            ? .identity
                                            : .symbolEffect(
                                                .replace.downUp.wholeSymbol,
                                                options: .speed(1.6)
                                            )
                                    )
                                    .animation(
                                        accessibilityReduceMotion
                                            ? nil
                                            : .snappy(duration: 0.2, extraBounce: 0),
                                        value: player.isPlaying
                                    )
                            }
                        }
                        .frame(width: 36, height: 36)
                        .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.interactive(), in: .circle)
                    .accessibilityLabel(
                        player.isPlaying
                            ? L10n.string("ui.player.pause")
                            : L10n.string("ui.common.play")
                    )

                    NowPlayingSongActions(
                        song: song,
                        showsFavoriteButton: true,
                        buttonDiameter: 36,
                        usesGlassSurface: true,
                        wrapsInGlassContainer: false
                    )
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
        }
    }
}
