import SwiftUI

struct NowPlayingCompactTabView: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(AppSettings.self) private var settings

    @Binding var page: NowPlayingPage
    let song: Song
    let lyrics: [LyricLine]
    let lyricError: String?
    let highlightedLyricID: LyricLine.ID?
    let artworkNamespace: Namespace.ID
    let onDismiss: () -> Void
    let onExpandLyrics: () -> Void
    let onLyricsContentPrepared: () -> Void

    private var hasTranslations: Bool {
        lyrics.contains(where: \.hasTranslation)
    }

    private var hasRomanizations: Bool {
        lyrics.contains(where: \.hasRomanization)
    }

    private var showsCommentsTab: Bool {
        !song.isPodcastProgram && song.id > 0
    }

    private var showsLanguageButton: Bool {
        page == .lyrics && (hasTranslations || hasRomanizations)
    }

    var body: some View {
        GeometryReader { proxy in
            let cornerAvoidance = NowPlayingCornerAvoidance(proxy: proxy)
            let isNarrow = proxy.size.width < 390
            let horizontalPadding: CGFloat = isNarrow ? 12 : 16
            let buttonDiameter: CGFloat = {
                if proxy.size.width < 360 {
                    return showsLanguageButton ? 34 : 36
                }
                if proxy.size.width < 410 {
                    return showsLanguageButton ? 38 : 40
                }
                return 42
            }()
            let barSpacing: CGFloat = {
                if proxy.size.width < 360 { return 6 }
                if proxy.size.width < 410 { return 8 }
                return 12
            }()

            VStack(spacing: 0) {
                NowPlayingTopChromeBar(
                    cornerAvoidance: cornerAvoidance,
                    onDismiss: onDismiss
                )
                .zIndex(10)

                if page != .artwork {
                    NowPlayingCompactSongHeader(song: song) {
                        withAnimation(
                            accessibilityReduceMotion
                                ? nil
                                : .spring(response: 0.28, dampingFraction: 0.84)
                        ) {
                            page = .artwork
                        }
                    }
                    .frame(width: max(0, proxy.size.width - horizontalPadding * 2))
                    .padding(.horizontal, horizontalPadding)
                    .padding(.bottom, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                GeometryReader { contentProxy in
                    let contentWidth = max(contentProxy.size.width, 1)
                    let contentHeight = max(contentProxy.size.height, 1)
                    let isCompactLandscape =
                        proxy.size.width >= 500
                        && proxy.size.width > proxy.size.height * 1.15
                        && contentHeight < 440

                    let shadowOutset: CGFloat = 64

                    ZStack {
                        playbackTab(
                            in: CGSize(width: contentWidth, height: contentHeight),
                            isCompactLandscape: isCompactLandscape,
                            horizontalPadding: horizontalPadding
                        )
                        .frame(width: contentWidth, height: contentHeight)
                        .padding(.top, shadowOutset)
                        .padding(.horizontal, shadowOutset)
                        .padding(.bottom, isCompactLandscape ? shadowOutset : 0)
                        .clipped()
                        .padding(.top, -shadowOutset)
                        .padding(.horizontal, -shadowOutset)
                        .padding(.bottom, isCompactLandscape ? -shadowOutset : 0)
                        .opacity(page == .artwork ? 1 : 0)
                        .allowsHitTesting(page == .artwork)
                        .accessibilityHidden(page != .artwork)

                        if !song.isPodcastProgram {
                            if settings.lyricsStyle == .appleMusic {
                                lyricsTab(horizontalPadding: horizontalPadding)
                                    .frame(width: contentWidth, height: contentHeight)
                                    .clipped()
                                    .opacity(page == .lyrics ? 1 : 0)
                                    .allowsHitTesting(page == .lyrics)
                                    .accessibilityHidden(page != .lyrics)
                            } else if page == .lyrics {
                                lyricsTab(horizontalPadding: horizontalPadding)
                                    .frame(width: contentWidth, height: contentHeight)
                                    .clipped()
                                    .transition(.opacity)
                            }
                        }

                        queueTab(horizontalPadding: horizontalPadding)
                            .frame(width: contentWidth, height: contentHeight)
                            .clipped()
                            .opacity(page == .queue ? 1 : 0)
                            .allowsHitTesting(page == .queue)
                            .accessibilityHidden(page != .queue)

                        if showsCommentsTab {
                            NowPlayingCommentsPage(
                                song: song,
                                isActive: page == .comments
                            )
                            .padding(.horizontal, horizontalPadding)
                            .frame(width: contentWidth, height: contentHeight)
                            .clipped()
                            .opacity(page == .comments ? 1 : 0)
                            .allowsHitTesting(page == .comments)
                            .accessibilityHidden(page != .comments)
                        }
                    }
                    .frame(width: contentWidth, height: contentHeight)
                    .animation(
                        accessibilityReduceMotion ? nil : .easeInOut(duration: 0.22),
                        value: page
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                HStack(spacing: barSpacing) {
                    NowPlayingTabBar(
                        style: .compact(itemHeight: buttonDiameter),
                        page: $page,
                        isPodcastProgram: song.isPodcastProgram,
                        showsCommentsTab: showsCommentsTab
                    )

                    Spacer(minLength: 4)

                    NowPlayingUtilityButtons(
                        song: song,
                        showsLyricsSpecificTools: page == .lyrics,
                        lyricsIsEmpty: lyrics.isEmpty,
                        hasTranslations: hasTranslations,
                        hasRomanizations: hasRomanizations,
                        diameter: buttonDiameter,
                        onExpandLyrics: onExpandLyrics
                    )
                }
                .padding(.leading, horizontalPadding)
                .padding(.trailing, max(horizontalPadding, cornerAvoidance.bottomTrailingPadding))
                .padding(.top, 8)
                .padding(.bottom, cornerAvoidance.bottomSafePadding)
                .zIndex(30)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .foregroundStyle(.white)
        }
    }

    private func playbackTab(
        in size: CGSize,
        isCompactLandscape: Bool,
        horizontalPadding: CGFloat
    ) -> some View {
        let layout = NowPlayingTabletLayout(viewport: size, fillsRegion: true)
        let landscapeArtworkSide = isCompactLandscape
            ? min(max(size.height - 20, 96), size.width * 0.36)
            : nil

        return ScrollView {
            NowPlayingTabletPlayerColumn(
                song: song,
                layout: layout,
                isCompactLandscape: isCompactLandscape,
                artworkSizeOverride: landscapeArtworkSide
            )
            .frame(maxWidth: isCompactLandscape ? size.width - horizontalPadding * 2 : layout.playerWidth)
            .frame(maxWidth: .infinity, minHeight: size.height, alignment: .center)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .padding(.horizontal, isCompactLandscape ? horizontalPadding : 0)
    }

    private func lyricsTab(horizontalPadding: CGFloat) -> some View {
        NowPlayingLyricsPage(
            song: song,
            lyrics: lyrics,
            errorMessage: lyricError,
            highlightedLyricID: highlightedLyricID,
            isActive: page == .lyrics,
            presentation: .tablet,
            artworkNamespace: artworkNamespace,
            usesArtworkTransition: false,
            showsSongHeader: false,
            focusAnchorOffset: nil,
            onInitialFocusPrepared: onLyricsContentPrepared
        )
        .id(song.id)
        .padding(.horizontal, horizontalPadding)
    }

    private func queueTab(horizontalPadding: CGFloat) -> some View {
        NowPlayingQueuePage(
            song: song,
            presentation: .tablet,
            artworkNamespace: artworkNamespace,
            isActive: page == .queue,
            usesArtworkTransition: false,
            showsSongHeader: false
        )
        .padding(.horizontal, horizontalPadding)
    }
}
