import SwiftUI

@available(iOS 27.1, *)
struct NowPlayingAdaptiveView: View {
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

    var body: some View {
        NavigationStack {
            ArrangementView {
                playerColumn
                    .splitArrangementLayoutRatio(0.48)
            } secondary: {
                detailPanel
            }
            .arrangementViewStyle(.split)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar, .bottomBar)
            .toolbar {
                playerToolbar
            }
        }
        .tint(.white)
    }

    private var playerColumn: some View {
        GeometryReader { proxy in
            let layout = NowPlayingTabletLayout(viewport: proxy.size, fillsRegion: true)

            ScrollView {
                NowPlayingTabletPlayerColumn(song: song, layout: layout)
                    .frame(width: layout.playerWidth)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    private var detailPanel: some View {
        GeometryReader { proxy in
            let layout = NowPlayingTabletLayout(viewport: proxy.size, fillsRegion: true)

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
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    @ToolbarContentBuilder
    private var playerToolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("ui.player.collapse", systemImage: "chevron.down", action: onDismiss)
        }
        .visibilityPriority(.high)

        if settings.floatingLyrics.showsPlayerButton || (settings.floatingLyrics.usesAirPlaySlot && !song.isPodcastProgram) {
            ToolbarItem(placement: .bottomBar) {
                if settings.floatingLyrics.showsPlayerButton {
                    FloatingLyricsButton(usesGlassSurface: true)
                } else {
                    AudioRoutePicker()
                        .frame(width: 44, height: 44)
                        .glassEffect(.clear.interactive(), in: .circle)
                }
            }
            .axisBehavior(.verticalPreferred)
        }

        if !song.isPodcastProgram {
            ToolbarItem(placement: .bottomBar) {
                NowPlayingKaraokeControl(usesGlassSurface: true)
            }
            .axisBehavior(.verticalPreferred)
        }

        if effectiveRightPage == .lyrics {
            if lyrics.contains(where: { $0.hasTranslation || $0.hasRomanization }) {
                ToolbarItem(placement: .bottomBar) {
                    NowPlayingLyricsLanguageButton(
                        hasTranslations: lyrics.contains(where: \.hasTranslation),
                        hasRomanizations: lyrics.contains(where: \.hasRomanization),
                        usesGlassSurface: true
                    )
                }
                .axisBehavior(.verticalPreferred)
            }

            if !lyrics.isEmpty {
                ToolbarItem(placement: .bottomBar) {
                    Button(action: onExpandLyrics) {
                        Label(
                            settings.lyricsStyle == .textPV
                                ? L10n.string("ui.settings.lyrics.style.text_pv")
                                : L10n.string("ui.fullscreen_lyrics.title"),
                            systemImage: "arrow.up.left.and.arrow.down.right"
                        )
                    }
                }
            }
        }

        if !song.isPodcastProgram {
            ToolbarItem(placement: .bottomBar) {
                pageButton(.lyrics, title: "ui.settings.lyrics.title", systemImage: "quote.bubble")
            }
            .visibilityPriority(.high)
        }

        ToolbarItem(placement: .bottomBar) {
            pageButton(.queue, title: "ui.player.queue", systemImage: "list.bullet")
        }
        .visibilityPriority(.high)

        if showsCommentsTab {
            ToolbarItem(placement: .bottomBar) {
                pageButton(.comments, title: "ui.comments.title", systemImage: "bubble.left.and.bubble.right")
            }
            .visibilityPriority(.high)
        }
    }

    private func pageButton(
        _ destination: NowPlayingPage,
        title: LocalizedStringKey,
        systemImage: String
    ) -> some View {
        Button {
            withAnimation(
                accessibilityReduceMotion
                    ? nil
                    : .spring(response: 0.28, dampingFraction: 0.84)
            ) {
                page = destination
            }
        } label: {
            Label(title, systemImage: systemImage)
                .symbolVariant(effectiveRightPage == destination ? .fill : .none)
        }
        .accessibilityValue(
            effectiveRightPage == destination
                ? L10n.string("ui.common.selected")
                : L10n.string("ui.common.not_selected")
        )
        .accessibilityAddTraits(effectiveRightPage == destination ? .isSelected : [])
    }
}
