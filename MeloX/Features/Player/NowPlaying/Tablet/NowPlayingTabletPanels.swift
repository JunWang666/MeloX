import SwiftUI

struct NowPlayingTabletPanels: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(AppSettings.self) private var settings

    let activePage: NowPlayingPage
    let song: Song
    let lyrics: [LyricLine]
    let lyricError: String?
    let highlightedLyricID: LyricLine.ID?
    let artworkNamespace: Namespace.ID
    var focusAnchorOffset: CGFloat? = nil
    let onLyricsContentPrepared: () -> Void

    var body: some View {
        ZStack {
            NowPlayingQueuePage(
                song: song,
                presentation: .tablet,
                artworkNamespace: artworkNamespace,
                isActive: activePage == .queue,
                usesArtworkTransition: false,
                showsSongHeader: false
            )
            .opacity(activePage == .queue ? 1 : 0)
            .allowsHitTesting(activePage == .queue)
            .accessibilityHidden(activePage != .queue)

            if settings.lyricsStyle == .appleMusic {
                lyricsPage
                    .opacity(activePage == .lyrics ? 1 : 0)
                    .allowsHitTesting(activePage == .lyrics)
                    .accessibilityHidden(activePage != .lyrics)
            } else if activePage == .lyrics {
                lyricsPage
                    .transition(.opacity)
            }

            if !song.isPodcastProgram && song.id > 0 {
                NowPlayingCommentsPage(
                    song: song,
                    isActive: activePage == .comments
                )
                .opacity(activePage == .comments ? 1 : 0)
                .allowsHitTesting(activePage == .comments)
                .accessibilityHidden(activePage != .comments)
            }
        }
        .clipped()
        .animation(
            accessibilityReduceMotion ? nil : .easeInOut(duration: 0.22),
            value: activePage
        )
    }

    private var lyricsPage: some View {
        NowPlayingLyricsPage(
            song: song,
            lyrics: lyrics,
            errorMessage: lyricError,
            highlightedLyricID: highlightedLyricID,
            isActive: activePage == .lyrics,
            presentation: .tablet,
            artworkNamespace: artworkNamespace,
            usesArtworkTransition: false,
            showsSongHeader: false,
            focusAnchorOffset: focusAnchorOffset,
            onInitialFocusPrepared: onLyricsContentPrepared
        )
        .id(song.id)
        // Leave room inside the panel clip for word glow and expanding interlude dots.
        .padding(.horizontal, 16)
        .padding(.top, NowPlayingTabletLayout.lyricsTopPadding)
    }
}
