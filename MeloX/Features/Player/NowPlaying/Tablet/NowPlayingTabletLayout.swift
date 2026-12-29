import CoreGraphics

/// Sizes follow this window, including Split View and Stage Manager.
/// Text and touch targets do not grow with the physical screen's dimensions.
struct NowPlayingTabletLayout {
    let viewport: CGSize
    var fillsRegion = false
    var topChromeHeight: CGFloat = NowPlayingTabletLayout.chromeHeight

    static let chromeHeight: CGFloat = 44
    static let lyricsTopPadding: CGFloat = 8
    static let bottomBarHeight: CGFloat = 58
    static let playerHorizontalPadding: CGFloat = 16

    var elementScale: CGFloat { 1 }

    var contentHeight: CGFloat {
        max(viewport.height - (fillsRegion ? 0 : topChromeHeight), 0)
    }

    var isShortViewport: Bool {
        contentHeight < 480
    }

    private var isMediumViewport: Bool {
        !isShortViewport && contentHeight < 600
    }

    var horizontalMargin: CGFloat {
        min(max(viewport.width * 0.04, 24), 56)
    }

    var contentWidth: CGFloat {
        max(min(viewport.width - horizontalMargin * 2, 1_240), 1)
    }

    var columnSpacing: CGFloat {
        min(max(viewport.width * 0.045, 28), 64)
    }

    var playerWidth: CGFloat {
        if fillsRegion {
            return max(min(viewport.width - 16, 452), 1)
        }
        return max(min((contentWidth - columnSpacing) * 0.44, 452), 280)
    }

    var innerPlayerWidth: CGFloat {
        max(playerWidth - Self.playerHorizontalPadding * 2, 1)
    }

    var panelWidth: CGFloat {
        max(contentWidth - playerWidth - columnSpacing, 1)
    }

    var metadataTopInset: CGFloat {
        if isShortViewport { return 10 }
        return isMediumViewport ? 18 : 26
    }

    var progressTopInset: CGFloat {
        if isShortViewport { return 10 }
        return isMediumViewport ? 16 : 20
    }

    var transportTopInset: CGFloat {
        if isShortViewport { return 8 }
        return isMediumViewport ? 14 : 18
    }

    var volumeTopInset: CGFloat {
        if isShortViewport { return 2 }
        return isMediumViewport ? 8 : 10
    }

    var columnBottomPadding: CGFloat {
        if isShortViewport { return 6 }
        return isMediumViewport ? 12 : 16
    }

    /// Reserved height for metadata (worst-case 2-line title), progress, transport, volume, and spacings.
    var nonArtworkHeight: CGFloat {
        metadataTopInset
            + 86
            + progressTopInset
            + 52
            + transportTopInset
            + 52
            + volumeTopInset
            + 44
            + columnBottomPadding
    }

    var artworkSize: CGFloat {
        // Reduce the cover before compressing native controls. Short windows
        // and larger accessibility text can scroll the entire player column.
        let breathingRoom: CGFloat = isShortViewport ? 8 : 16
        return min(innerPlayerWidth, max(contentHeight - nonArtworkHeight - breathingRoom, 96))
    }

    var artworkTopInset: CGFloat {
        let remaining = contentHeight - artworkSize - nonArtworkHeight
        return min(max(remaining * 0.45, isShortViewport ? 4 : 8), 52)
    }

    var lyricsFocusAnchorOffset: CGFloat {
        max(0, artworkTopInset + artworkSize * 0.5 - Self.lyricsTopPadding)
    }
}
