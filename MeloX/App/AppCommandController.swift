import Foundation
import Observation
import SwiftUI

enum AppMenuSheet: Identifiable, Hashable {
    case settings(initialRoute: SettingsRoute? = nil)
    case login
    case about
    case releaseNotes
    case newPlaylist
    case sleepTimer
    case listenTogether(invitationText: String = "")
    case equalizer
    case addToPlaylist(Song)
    case songComments(Song)
    case songWiki(Song)
    case systemShare(URL)

    var id: String {
        switch self {
        case .settings(let route):
            "settings-\(String(describing: route))"
        case .login:
            "login"
        case .about:
            "about"
        case .releaseNotes:
            "release-notes"
        case .newPlaylist:
            "new-playlist"
        case .sleepTimer:
            "sleep-timer"
        case .listenTogether(let invitationText):
            "listen-together-\(invitationText.hashValue)"
        case .equalizer:
            "equalizer"
        case .addToPlaylist(let song):
            "add-to-playlist-\(song.id)"
        case .songComments(let song):
            "song-comments-\(song.id)"
        case .songWiki(let song):
            "song-wiki-\(song.id)"
        case .systemShare(let url):
            "system-share-\(url.absoluteString)"
        }
    }
}

enum NowPlayingMenuCommand: Equatable {
    case showPage(NowPlayingPage)
    case togglePage(NowPlayingPage)
    case setFullScreenLyrics(Bool)
    case toggleFullScreenLyrics
    case dismiss
}

@MainActor
@Observable
final class SceneCommandController {
    var isNowPlayingPresented = false
    var activeNowPlayingPage: NowPlayingPage = .artwork
    var isFullScreenLyricsPresented = false
    var canNavigateBack = false
    var selectedTab: AppTab = .home

    private(set) var requestedLibraryPage: LibraryPage?
    private(set) var libraryPageRequestToken = 0

    private(set) var pendingNowPlayingCommand: NowPlayingMenuCommand?
    private(set) var nowPlayingCommandToken = 0

    @ObservationIgnored var onSelectTab: ((AppTab) -> Void)?
    @ObservationIgnored var onOpenSearch: (() -> Void)?
    @ObservationIgnored var onOpenLibraryPage: ((LibraryPage) -> Void)?
    @ObservationIgnored var onOpenMusicRoute: ((MusicRoute) -> Void)?
    @ObservationIgnored var onOpenPrivateMessages: (() -> Void)?
    @ObservationIgnored var onOpenSongRecognition: (() -> Void)?
    @ObservationIgnored var onNavigateBack: (() -> Void)?
    @ObservationIgnored var onPopToRoot: (() -> Void)?
    @ObservationIgnored var onPresentSheet: ((AppMenuSheet) -> Void)?
    @ObservationIgnored var onPresentNeteaseShare: ((NeteaseSharePresentation) -> Void)?
    @ObservationIgnored var onToggleNowPlaying: (() -> Void)?
    @ObservationIgnored var onToggleNowPlayingPage: ((NowPlayingPage) -> Void)?
    @ObservationIgnored var onToggleFullScreenLyrics: (() -> Void)?
    @ObservationIgnored var onOpenClipboardLink: (() -> Void)?
    @ObservationIgnored var onCheckForUpdates: (() -> Void)?
    @ObservationIgnored var onStartHeartMode: (() -> Void)?
    @ObservationIgnored var onStartPrivateRoaming: (() -> Void)?
    @ObservationIgnored var onStartSimilarSongs: (() -> Void)?
    @ObservationIgnored var onRefreshLyrics: (() -> Void)?

    func requestLibraryPage(_ page: LibraryPage) {
        requestedLibraryPage = page
        libraryPageRequestToken &+= 1
    }

    func sendNowPlayingCommand(_ command: NowPlayingMenuCommand) {
        pendingNowPlayingCommand = command
        nowPlayingCommandToken &+= 1
    }
}

@MainActor
@Observable
final class AppCommandRegistry {
    private(set) var activeRevision = 0

    @ObservationIgnored
    private weak var _activeController: SceneCommandController?

    var activeController: SceneCommandController? {
        _ = activeRevision
        return _activeController
    }

    func activate(_ controller: SceneCommandController) {
        _activeController = controller
        activeRevision &+= 1
    }

    func unregister(_ controller: SceneCommandController) {
        guard _activeController === controller else { return }
        _activeController = nil
        activeRevision &+= 1
    }
}

private struct SceneCommandControllerFocusedKey: FocusedValueKey {
    typealias Value = SceneCommandController
}

extension FocusedValues {
    var sceneCommandController: SceneCommandController? {
        get { self[SceneCommandControllerFocusedKey.self] }
        set { self[SceneCommandControllerFocusedKey.self] = newValue }
    }
}
