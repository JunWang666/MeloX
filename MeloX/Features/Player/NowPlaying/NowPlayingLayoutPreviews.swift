#if DEBUG
import SwiftUI

private struct NowPlayingPreviewHost: View {
    let size: CGSize
    let page: NowPlayingPage
    var showsWindowChrome: Bool = true
    var fullScreenLyrics: Bool = false
    var foliaExpanded: Bool = false
    var foliaInitialTab: FoliaCardTab = .playback
    var karaokeEnabled: Bool = false
    var karaokeLevel: Float = 0.35
    var karaokeStatus: KaraokeVocalStatus = .idle
    var karaokeExpanded: Bool = false

    @State private var container: MeloXPreviewContainer

    init(
        size: CGSize,
        page: NowPlayingPage = .artwork,
        showsWindowChrome: Bool = true,
        fullScreenLyrics: Bool = false,
        foliaExpanded: Bool = false,
        foliaInitialTab: FoliaCardTab = .playback,
        karaokeEnabled: Bool = false,
        karaokeLevel: Float = 0.35,
        karaokeStatus: KaraokeVocalStatus = .idle,
        karaokeExpanded: Bool = false
    ) {
        self.size = size
        self.page = page
        self.showsWindowChrome = showsWindowChrome
        self.fullScreenLyrics = fullScreenLyrics
        self.foliaExpanded = foliaExpanded
        self.foliaInitialTab = foliaInitialTab
        self.karaokeEnabled = karaokeEnabled
        self.karaokeLevel = karaokeLevel
        self.karaokeStatus = karaokeStatus
        self.karaokeExpanded = karaokeExpanded
        _container = State(
            initialValue: MeloXPreviewContainer(
                karaokeEnabled: karaokeEnabled,
                karaokeVocalLevel: karaokeLevel,
                karaokeStatus: karaokeStatus
            )
        )
    }

    var body: some View {
        MeloXSimulatedWindowContainer(
            size: size,
            showsWindowChrome: showsWindowChrome
        ) {
            NowPlayingView(
                initialPage: page,
                initialFullScreenLyrics: fullScreenLyrics
            )
        }
        .environment(container.settings)
        .environment(container.api)
        .environment(container.library)
        .environment(container.cloud)
        .environment(container.downloads)
        .environment(container.player)
        .environment(container.listenTogether)
        .environment(container.lyrics)
        .environment(container.floatingLyrics)
        .environment(container.lyricsNotifications)
        .environment(container.screenAwakeCoordinator)
        .environment(\.effectiveLyricsRefreshRate, container.settings.lyricsRefreshRate)
        .environment(\.locale, container.settings.appLanguage.locale)
        .environment(\.previewKaraokeControlExpanded, karaokeExpanded)
        .environment(\.previewFoliaPlayerExpanded, foliaExpanded)
        .environment(\.previewFoliaInitialTab, foliaInitialTab)
        .tint(.red)
        .preferredColorScheme(.dark)
    }
}

#Preview("iPhone 393×852 · 封面") {
    NowPlayingPreviewHost(size: CGSize(width: 393, height: 852), page: .artwork, showsWindowChrome: false)
}

#Preview("iPhone 393×852 · 歌词") {
    NowPlayingPreviewHost(size: CGSize(width: 393, height: 852), page: .lyrics, showsWindowChrome: false)
}

#Preview("iPhone 393×852 · 队列") {
    NowPlayingPreviewHost(size: CGSize(width: 393, height: 852), page: .queue, showsWindowChrome: false)
}

#Preview("iPhone 393×852 · 评论") {
    NowPlayingPreviewHost(size: CGSize(width: 393, height: 852), page: .comments, showsWindowChrome: false)
}

#Preview("iPhone Duo 外屏 466×678 · 封面") {
    NowPlayingPreviewHost(size: CGSize(width: 466, height: 678), page: .artwork, showsWindowChrome: false)
}

#Preview("iPad 极小窗 320×420 · 封面") {
    NowPlayingPreviewHost(size: CGSize(width: 320, height: 420), page: .artwork)
}

#Preview("iPad 极小窗 320×420 · 队列") {
    NowPlayingPreviewHost(size: CGSize(width: 320, height: 420), page: .queue)
}

#Preview("iPad 窄横屏 560×380 · 封面") {
    NowPlayingPreviewHost(size: CGSize(width: 560, height: 380), page: .artwork)
}

#Preview("iPad 最小分栏 720×520 · 歌词") {
    NowPlayingPreviewHost(size: CGSize(width: 720, height: 520), page: .lyrics)
}

#Preview("iPad 全屏 1194×834 · 分栏") {
    NowPlayingPreviewHost(size: CGSize(width: 1194, height: 834), page: .lyrics)
}

#Preview("iPad 全屏 1194×834 · 评论") {
    NowPlayingPreviewHost(size: CGSize(width: 1194, height: 834), page: .comments)
}

#Preview("Folia 全屏歌词 · 展开控制器") {
    NowPlayingPreviewHost(
        size: CGSize(width: 466, height: 678),
        page: .lyrics,
        showsWindowChrome: false,
        fullScreenLyrics: true,
        foliaExpanded: true
    )
}

#Preview("Folia 全屏歌词 · K歌 Tab") {
    NowPlayingPreviewHost(
        size: CGSize(width: 466, height: 678),
        page: .lyrics,
        showsWindowChrome: false,
        fullScreenLyrics: true,
        foliaExpanded: true,
        foliaInitialTab: .karaoke,
        karaokeEnabled: true,
        karaokeLevel: 0.25,
        karaokeStatus: .preparing(progress: 0.42)
    )
}

#Preview("K歌模式 · 球转胶囊 + 顶部进度Toast") {
    NowPlayingPreviewHost(
        size: CGSize(width: 393, height: 852),
        page: .lyrics,
        showsWindowChrome: false,
        karaokeEnabled: true,
        karaokeLevel: 0.35,
        karaokeStatus: .preparing(progress: 0.42),
        karaokeExpanded: true
    )
}

#Preview("全尺寸总览矩阵") {
    ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 18)], spacing: 18) {
            previewTile("iPhone 393×852", size: CGSize(width: 393, height: 852), page: .artwork, chrome: false)
            previewTile("iPhone Duo 466×678", size: CGSize(width: 466, height: 678), page: .artwork, chrome: false)
            previewTile("iPad 320×420", size: CGSize(width: 320, height: 420), page: .queue, chrome: true)
            previewTile("iPad 560×380", size: CGSize(width: 560, height: 380), page: .artwork, chrome: true)
            previewTile("iPad 720×520", size: CGSize(width: 720, height: 520), page: .lyrics, chrome: true)
            previewTile("iPad 1194×834", size: CGSize(width: 1194, height: 834), page: .lyrics, chrome: true)
        }
        .padding(18)
    }
    .background(Color(red: 0.08, green: 0.09, blue: 0.13))
    .preferredColorScheme(.dark)
}

@MainActor
private func previewTile(
    _ title: String,
    size: CGSize,
    page: NowPlayingPage,
    chrome: Bool
) -> some View {
    VStack(spacing: 8) {
        NowPlayingPreviewHost(size: size, page: page, showsWindowChrome: chrome)
            .frame(height: 280)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white.opacity(0.75))
    }
}
#endif
