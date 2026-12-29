import SwiftUI

struct NowPlayingTabletPlayerColumn: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(PlayerStore.self) private var player
    @Environment(AppSettings.self) private var settings

    let song: Song
    let layout: NowPlayingTabletLayout
    var isCompactLandscape = false
    var artworkSizeOverride: CGFloat? = nil

    private var effectiveArtworkSize: CGFloat {
        artworkSizeOverride ?? layout.artworkSize
    }

    private var isArtworkExpanded: Bool {
        player.isPlaying || !settings.shrinksPausedArtwork
    }

    private var showsVolumeControl: Bool {
        NowPlayingVolumeControl.isVisible(for: song, settings: settings)
    }

    var body: some View {
        Group {
            if isCompactLandscape {
                compactLandscapeContent
            } else {
                verticalContent
            }
        }
        .foregroundStyle(.white)
    }

    private var verticalContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            artworkView(size: effectiveArtworkSize)
                .frame(maxWidth: .infinity)
                .padding(.top, layout.artworkTopInset)

            NowPlayingTabletMetadata(song: song)
                .padding(.top, layout.metadataTopInset)

            NowPlayingProgressControl(song: song, showsQualityMenu: false)
                .padding(.top, layout.progressTopInset * layout.elementScale)

            NowPlayingTransportControls(presentation: .tablet)
                .padding(.top, layout.transportTopInset * layout.elementScale)

            if showsVolumeControl {
                NowPlayingVolumeControl()
                    .padding(.top, layout.volumeTopInset)
            }
        }
        .padding(.horizontal, NowPlayingTabletLayout.playerHorizontalPadding)
        .padding(.bottom, layout.columnBottomPadding)
    }

    private var compactLandscapeContent: some View {
        HStack(alignment: .center, spacing: 20) {
            artworkView(size: effectiveArtworkSize)

            VStack(alignment: .leading, spacing: 10) {
                NowPlayingTabletMetadata(song: song)

                NowPlayingProgressControl(song: song, showsQualityMenu: false)

                NowPlayingTransportControls(presentation: .tablet)

                if showsVolumeControl {
                    NowPlayingVolumeControl()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, NowPlayingTabletLayout.playerHorizontalPadding)
        .padding(.vertical, 8)
    }

    private func artworkView(size: CGFloat) -> some View {
        NowPlayingPortraitArtwork(song: song, isArtworkPage: true)
            .frame(width: size, height: size)
            .scaleEffect(isArtworkExpanded ? 1 : NowPlayingPortraitArtwork.pausedArtworkScale)
            .animation(
                accessibilityReduceMotion ? nil : .smooth(duration: 0.48),
                value: isArtworkExpanded
            )
    }
}

private struct NowPlayingTabletMetadata: View {
    @Environment(ListenTogetherStore.self) private var listenTogether

    let song: Song

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                song.markedTitle
                    .font(.title2.weight(.bold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Text(
                    [song.artistText, song.album?.name]
                        .compactMap { $0 }
                        .joined(separator: L10n.string("ui.common.title_detail_separator"))
                )
                .font(.body)
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)

                if listenTogether.room != nil {
                    ListenTogetherNowPlayingBadge()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            NowPlayingSongActions(
                song: song,
                showsFavoriteButton: true,
                buttonDiameter: 38,
                usesGlassSurface: true
            )
        }
    }
}
