import SwiftUI

struct NowPlayingTabletView: View {
    @Binding var page: NowPlayingPage
    let song: Song
    let hasDisplayDivision: Bool
    let lyrics: [LyricLine]
    let lyricError: String?
    let highlightedLyricID: LyricLine.ID?
    let artworkNamespace: Namespace.ID
    let onDismiss: () -> Void
    let onExpandLyrics: () -> Void
    let onLyricsContentPrepared: () -> Void

    private var showsCommentsTab: Bool {
        !song.isPodcastProgram && song.id > 0
    }

    private var effectiveRightPage: NowPlayingPage {
        if song.isPodcastProgram { return .queue }
        switch page {
        case .queue: return .queue
        case .comments: return showsCommentsTab ? .comments : .lyrics
        case .artwork, .lyrics: return .lyrics
        }
    }

    private var splitRightPageBinding: Binding<NowPlayingPage> {
        Binding(
            get: { effectiveRightPage },
            set: { newPage in
                page = newPage
            }
        )
    }

    private var hasTranslations: Bool {
        lyrics.contains(where: \.hasTranslation)
    }

    private var hasRomanizations: Bool {
        lyrics.contains(where: \.hasRomanization)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if #available(iOS 27.1, *), hasDisplayDivision {
                NowPlayingAdaptiveView(
                    page: splitRightPageBinding,
                    song: song,
                    lyrics: lyrics,
                    lyricError: lyricError,
                    highlightedLyricID: highlightedLyricID,
                    artworkNamespace: artworkNamespace,
                    onDismiss: onDismiss,
                    onExpandLyrics: onExpandLyrics,
                    onLyricsContentPrepared: onLyricsContentPrepared
                )
            } else {
                GeometryReader { proxy in
                    let cornerAvoidance = NowPlayingCornerAvoidance(proxy: proxy)
                    let layout = NowPlayingTabletLayout(
                        viewport: proxy.size,
                        topChromeHeight: cornerAvoidance.topBarHeight
                    )

                    splitPlayer(layout: layout, cornerAvoidance: cornerAvoidance)
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                }
                .transition(.opacity)
            }
        }
    }

    private func splitPlayer(
        layout: NowPlayingTabletLayout,
        cornerAvoidance: NowPlayingCornerAvoidance
    ) -> some View {
        VStack(spacing: 0) {
            NowPlayingTopChromeBar(
                cornerAvoidance: cornerAvoidance,
                onDismiss: onDismiss
            )
            .zIndex(10)

            HStack(alignment: .top, spacing: layout.columnSpacing) {
                ScrollView {
                    NowPlayingTabletPlayerColumn(song: song, layout: layout)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                .frame(width: layout.playerWidth)
                .frame(maxHeight: .infinity)

                VStack(spacing: 0) {
                    let buttonDiameter: CGFloat = layout.panelWidth < 360 ? 38 : 42

                    NowPlayingTabletPanels(
                        activePage: effectiveRightPage,
                        song: song,
                        lyrics: lyrics,
                        lyricError: lyricError,
                        highlightedLyricID: highlightedLyricID,
                        artworkNamespace: artworkNamespace,
                        focusAnchorOffset: layout.lyricsFocusAnchorOffset,
                        onLyricsContentPrepared: onLyricsContentPrepared
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    HStack(spacing: buttonDiameter >= 40 ? 12 : 8) {
                        if !song.isPodcastProgram {
                            NowPlayingTabBar(
                                style: .splitPanel(itemHeight: buttonDiameter),
                                page: splitRightPageBinding,
                                isPodcastProgram: song.isPodcastProgram,
                                showsCommentsTab: showsCommentsTab
                            )
                        }

                        Spacer(minLength: 8)

                        NowPlayingUtilityButtons(
                            song: song,
                            showsLyricsSpecificTools: effectiveRightPage == .lyrics,
                            lyricsIsEmpty: lyrics.isEmpty,
                            hasTranslations: hasTranslations,
                            hasRomanizations: hasRomanizations,
                            diameter: buttonDiameter,
                            onExpandLyrics: onExpandLyrics
                        )
                    }
                    .padding(.top, 8)
                    .padding(.bottom, cornerAvoidance.bottomSafePadding)
                    .padding(.trailing, max(0, cornerAvoidance.bottomTrailingPadding - layout.horizontalMargin))
                    .zIndex(30)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: 1_240, maxHeight: .infinity)
            .padding(.horizontal, layout.horizontalMargin)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(.white)
    }
}
