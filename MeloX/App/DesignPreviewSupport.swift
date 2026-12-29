#if DEBUG
import Foundation
import SwiftUI

extension EnvironmentValues {
    @Entry var previewKaraokeControlExpanded: Bool = false
    @Entry var previewFoliaPlayerExpanded: Bool = false
    @Entry var previewFoliaInitialTab: FoliaCardTab = .playback
}

/// Simulator UI checks use a local queue and original placeholder lyrics.
/// Runtime launch flags are disabled on physical devices and Release builds.
enum MeloXDesignPreview {
    static var isEnabled: Bool {
        #if targetEnvironment(simulator)
        ProcessInfo.processInfo.environment["MELOX_UI_PREVIEW"] == "1"
        #else
        false
        #endif
    }

    static var isBatchSnapshotEnabled: Bool {
        #if targetEnvironment(simulator)
        ProcessInfo.processInfo.environment["MELOX_UI_BATCH_SNAPSHOT"] == "1"
        #else
        false
        #endif
    }

    static var batchSnapshotOutputPath: String? {
        #if targetEnvironment(simulator)
        ProcessInfo.processInfo.environment["MELOX_UI_SNAPSHOT_OUT"]
        #else
        nil
        #endif
    }

    static var initialQueueIndex: Int { 2 }

    static var initialPage: NowPlayingPage? {
        guard let pageName = ProcessInfo.processInfo.environment["MELOX_UI_PAGE"] else {
            return nil
        }
        return NowPlayingPage(rawValue: pageName)
    }

    static var initialFullScreenLyrics: Bool {
        ProcessInfo.processInfo.environment["MELOX_UI_FULLSCREEN_LYRICS"] == "1"
    }

    static var usesSimulatedChrome: Bool {
        ProcessInfo.processInfo.environment["MELOX_UI_SIMULATED_CHROME"] == "1"
    }

    static var simulatedWindowSize: CGSize? {
        guard let raw = ProcessInfo.processInfo.environment["MELOX_UI_WINDOW_SIZE"] else {
            return nil
        }
        let parts = raw.lowercased().split(separator: "x")
        guard parts.count == 2,
              let width = Double(parts[0]),
              let height = Double(parts[1]),
              width >= 200,
              height >= 200 else {
            return nil
        }
        return CGSize(width: width, height: height)
    }

    static let covers = [
        "https://p2.music.126.net/HXfXIIBCk5w96MiY1Wdsqw==/109951171836610847.jpg",
        "https://p2.music.126.net/ltPnu_JI1o70hz1INwzFYg==/109951166557803274.jpg",
        "https://p2.music.126.net/e5cvcdgeosDKTDrkTfZXnQ==/109951166155165682.jpg",
    ]

    static var songs: [Song] {
        let names = [
            "此刻的音乐",
            "午后漫游",
            "Song of Wings -As One- (Special Extended Soundtrack)",
            "重新出发",
            "晴空",
            "晚安电台",
        ]
        let artists = [
            "MeloX",
            "MeloX Ensemble",
            "PROJECT ACES / MeloX Preview",
            "MeloX",
            "MeloX",
            "MeloX",
        ]
        return names.enumerated().map { index, name in
            Song(
                id: 900_000 + index,
                name: name,
                artists: [Artist(id: 900_000 + index, name: artists[index])],
                album: Album(id: 900_000 + index, name: "音乐时刻 · Preview Album", picURL: covers[index % covers.count]),
                durationMS: 214_000
            )
        }
    }

    static var lyricLines: [LyricLine] {
        let pairs: [(String, String)] = [
            ("Let the quiet melody carry us through", "让轻柔的旋律陪着我们前行"),
            ("Walking softly into the golden afternoon", "漫步在明亮而温暖的午后"),
            ("Hold this fleeting harmony close tonight", "留住此刻转瞬即逝的和声"),
            ("Between every breath and gentle pause", "在每一次呼吸与轻柔停顿之间"),
            ("You can hear the voice that belongs to you", "听见那属于你自己的声音"),
            ("Let the hurried world slow down a little", "让匆忙的世界慢下来一点"),
        ]
        return pairs.enumerated().map { index, pair in
            LyricLine(
                time: Double(index * 12),
                duration: 12,
                text: pair.0,
                translation: pair.1
            )
        }
    }

    static var toplist: Playlist {
        let tracks = (0..<12).map { index in
            Song(
                id: 901_000 + index,
                name: ["此刻的音乐", "午后漫游", "夜色与旋律", "重新出发", "晴空", "晚安电台"][index % 6],
                artists: [Artist(id: 900_000, name: "MeloX")],
                album: Album(id: 901_000 + index, name: "音乐时刻", picURL: covers[index % covers.count]),
                durationMS: 214_000
            )
        }
        return Playlist(
            id: 3778678,
            name: "热歌榜",
            coverURLString: "https://p1.music.126.net/0SUEG8yDACfx0Bw2MYFv4Q==/109951170048519512.jpg",
            playlistDescription: "云音乐热歌榜，每日更新。",
            trackCount: tracks.count,
            updateFrequency: "每日更新",
            toplistType: "hot",
            tracks: tracks,
            trackIDs: tracks.map { TrackReference(id: $0.id) }
        )
    }

    static var explorePlaylists: [Playlist] {
        let names = ["今天从旋律听起", "重温你的收藏", "私人雷达", "轻松一刻", "让今天的旋律慢一点，和你一起走过明亮的午后", "午后漫游", "夜晚的陪伴", "专注与放松", "流行新声", "心动旋律", "晚安电台", "晴空音乐"]
        return names.enumerated().map { index, title in
            Playlist(
                id: 902_000 + index,
                name: title,
                coverURLString: covers[index % covers.count],
                trackCount: 24,
                playCount: 35_000,
                copywriter: "为你推荐"
            )
        }
    }

    static var homeFallbacks: [HomeRecommendationSlot: HomeRecommendationFallback] {
        let names = ["为你精选", "轻松时刻", "流行新声", "夜晚的陪伴", "专注与放松", "心动旋律"]
        let playlists = names.enumerated().map { index, name in
            Playlist(
                id: 900_000 + index,
                name: name,
                coverURLString: covers[index % covers.count],
                trackCount: 24,
                copywriter: "精选音乐 · 随时聆听"
            )
        }
        return [
            .recommendedPlaylists: HomeRecommendationFallback(title: .standard, content: .playlists(playlists)),
            .recentlyTrending: HomeRecommendationFallback(title: .standard, content: .songs(songs)),
        ]
    }

    static func sampleComments(for song: Song) -> (
        hot: [SongComment],
        latest: [SongComment],
        total: Int,
        sampleThread: [Int64: SongCommentFloorThread]
    ) {
        let userA = SongCommentUser(id: 1001, nickname: "林间风声", avatarURLString: covers[0])
        let userB = SongCommentUser(id: 1002, nickname: "Starlight_Ace", avatarURLString: covers[1])
        let userC = SongCommentUser(id: 1003, nickname: "晚风拾光", avatarURLString: covers[2])
        let userD = SongCommentUser(id: 1004, nickname: "EchoRunner", avatarURLString: covers[0])

        let reply1 = SongComment(
            id: 2001,
            user: userC,
            content: "副歌弦乐推上来那一下真的起鸡皮疙瘩，耳机音量直接拉满。",
            timeDescription: "2小时前",
            likedCount: 386,
            isLiked: true,
            replies: [
                SongCommentReply(user: userA, content: "前奏响起来的时候，感觉整个人一下就安静下来了。")
            ],
            ipLocation: SongCommentIPLocation(location: "上海")
        )

        let reply2 = SongComment(
            id: 2002,
            user: userD,
            content: "Same here — headphones on at midnight hits completely differently.",
            timeDescription: "1小时前",
            likedCount: 124,
            ipLocation: SongCommentIPLocation(location: "广东")
        )

        let hot1 = SongComment(
            id: 101,
            user: userA,
            content: "前奏响起来的时候，感觉整个人一下就安静下来了。不管白天多匆忙，戴上耳机这四分钟只属于自己。",
            timeDescription: "2026年12月18日",
            likedCount: 14_280,
            isLiked: true,
            ipLocation: SongCommentIPLocation(location: "浙江"),
            floorSummary: SongCommentFloorSummary(replyCount: 18)
        )

        let hot2 = SongComment(
            id: 102,
            user: userB,
            content: "The harmonies right before the bridge feel like flying through clouds after a long storm. Pure timeless soundtrack energy.",
            timeDescription: "2026年12月20日",
            likedCount: 8_420,
            isLiked: false,
            replies: [
                SongCommentReply(user: userC, content: "特别是 2:14 那个转调，每次听到都会停下来。")
            ],
            ipLocation: SongCommentIPLocation(location: "北京"),
            floorSummary: SongCommentFloorSummary(replyCount: 7)
        )

        let hot3 = SongComment(
            id: 103,
            user: userC,
            content: "在高铁靠窗的位置看着晚霞单曲循环了十遍，希望看到这条评论的你今晚也能睡个好觉。",
            timeDescription: "2026年12月22日",
            likedCount: 3_156,
            ipLocation: SongCommentIPLocation(location: "江苏")
        )

        let latest1 = SongComment(
            id: 301,
            user: userD,
            content: "刚发现配合全屏歌词看真的太绝了，氛围感直接拉满。",
            timeDescription: "5分钟前",
            likedCount: 19,
            ipLocation: SongCommentIPLocation(location: "四川")
        )

        let latest2 = SongComment(
            id: 302,
            user: userA,
            content: "加班回家的地铁上随机到这首，心情一下子轻快不少。",
            timeDescription: "18分钟前",
            likedCount: 42,
            isLiked: true,
            ipLocation: SongCommentIPLocation(location: "上海")
        )

        let thread = SongCommentFloorThread(
            parentCommentID: hot1.id,
            ownerComment: hot1,
            comments: [reply1, reply2],
            hasMore: true,
            totalCount: 18
        )

        return (
            hot: [hot1, hot2, hot3],
            latest: [latest1, latest2, hot3],
            total: 12_846,
            sampleThread: [hot1.id: thread]
        )
    }
}

/// Self-contained environment container for Xcode `#Preview` canvases.
@MainActor
final class MeloXPreviewContainer {
    let settings: AppSettings
    let api: NeteaseAPI
    let library: LibraryStore
    let cloud: CloudMusicStore
    let downloads: DownloadStore
    let lyricsNotifications: LyricsNotificationController
    let player: PlayerStore
    let listenTogether: ListenTogetherStore
    let lyrics: LyricsStore
    let floatingLyrics: FloatingLyricsController
    let screenAwakeCoordinator: ScreenAwakeCoordinator

    init(
        karaokeEnabled: Bool = false,
        karaokeVocalLevel: Float = 0.35,
        karaokeStatus: KaraokeVocalStatus = .idle
    ) {
        let defaults = UserDefaults(suiteName: "com.gouzuang.meloX.preview") ?? .standard
        let settings = AppSettings(defaults: defaults)
        settings.hasCompletedOnboarding = true
        settings.setAppLanguage(.simplifiedChinese)
        settings.lyricsTranslationEnabled = true
        settings.playerVolumeControlMode = .independent
        settings.lastSelectedTab = .home

        let api = NeteaseAPI(settings: settings)
        let library = LibraryStore(api: api, settings: settings)
        let cloud = CloudMusicStore(api: api, settings: settings)
        let downloads = DownloadStore(api: api, settings: settings)
        let lyricsNotifications = LyricsNotificationController(
            preferences: settings.lyricsNotifications
        )
        let player = PlayerStore(
            api: api,
            settings: settings,
            library: library,
            downloads: downloads,
            lyricsNotificationController: lyricsNotifications,
            onPlaybackRecorded: { _ in }
        )
        let listenTogether = ListenTogetherStore(api: api, player: player)
        let lyricService = LyricsService(api: api, settings: settings, library: library)
        let lyrics = LyricsStore(service: lyricService)
        let floatingLyrics = FloatingLyricsController(
            player: player,
            settings: settings,
            lyricsStore: lyrics
        )
        let screenAwakeCoordinator = ScreenAwakeCoordinator()

        player.loadDesignPreviewState(
            karaokeEnabled: karaokeEnabled,
            karaokeVocalLevel: karaokeVocalLevel,
            karaokeStatus: karaokeStatus
        )
        lyrics.loadDesignPreviewLyrics(for: player.currentSong)

        self.settings = settings
        self.api = api
        self.library = library
        self.cloud = cloud
        self.downloads = downloads
        self.lyricsNotifications = lyricsNotifications
        self.player = player
        self.listenTogether = listenTogether
        self.lyrics = lyrics
        self.floatingLyrics = floatingLyrics
        self.screenAwakeCoordinator = screenAwakeCoordinator
    }
}

struct MeloXSimulatedWindowContainer<Content: View>: View {
    let size: CGSize
    let showsWindowChrome: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { hostProxy in
            let availWidth = max(hostProxy.size.width - 24, 1)
            let availHeight = max(hostProxy.size.height - 52, 1)
            let scale = min(1, availWidth / size.width, availHeight / size.height)
            let scaledWidth = size.width * scale
            let scaledHeight = size.height * scale

            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.14, green: 0.16, blue: 0.22),
                        Color(red: 0.08, green: 0.09, blue: 0.13),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                VStack(spacing: 12) {
                    content()
                        .frame(width: size.width, height: size.height)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(alignment: .topLeading) {
                            if showsWindowChrome {
                                simulatedTrafficLights
                                    .padding(.leading, 12)
                                    .padding(.top, 12)
                                    .allowsHitTesting(false)
                            }
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .stroke(.white.opacity(0.18), lineWidth: 1)
                                .allowsHitTesting(false)
                        }
                        .scaleEffect(scale)
                        .frame(width: scaledWidth, height: scaledHeight)
                        .shadow(color: .black.opacity(0.45), radius: 24, y: 12)

                    Text(
                        scale < 0.999
                            ? "\(Int(size.width)) × \(Int(size.height)) pt (scaled \(Int((scale * 100).rounded()))%)"
                            : "\(Int(size.width)) × \(Int(size.height)) pt"
                    )
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white.opacity(0.65))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var simulatedTrafficLights: some View {
        HStack(spacing: 6) {
            Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34)).frame(width: 9, height: 9)
            Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18)).frame(width: 9, height: 9)
            Circle().fill(Color(red: 0.15, green: 0.78, blue: 0.33)).frame(width: 9, height: 9)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: .capsule)
        .overlay {
            Capsule().stroke(.white.opacity(0.22), lineWidth: 0.5)
        }
    }
}
#endif
