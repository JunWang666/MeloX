import SwiftUI
import UIKit

private struct LyricsLoadRequest: Equatable {
    let songID: Int?
    let preference: LyricSourcePreference
    let customSource: CustomLyricsSource?
    let reloadToken: Int
}

private struct MenuCommandAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let releaseURL: URL?
}

private enum ContentRoute: Hashable {
    case privateMessages
    case songRecognition
}

private struct HeartModeLaunchReadiness: Equatable {
    let hasRestoredPlayback: Bool
    let isLoggedIn: Bool
    let canStartHeartMode: Bool
}

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.openURL) private var openURL
    @Environment(NeteaseAPI.self) private var api
    @Environment(PlayerStore.self) private var player
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var library
    @Environment(DownloadStore.self) private var downloads
    @Environment(LyricsStore.self) private var lyrics
    @Environment(FloatingLyricsController.self) private var floatingLyrics
    @Environment(AppReleaseNotesStore.self) private var releaseNotes
    @Environment(AppCommandRegistry.self) private var commandRegistry

    @State private var selectedTab: AppTab
    @State private var search = SearchTabState()
    @State private var navigationPaths = Dictionary(
        uniqueKeysWithValues: AppTab.allCases.map {
            ($0, NavigationPath())
        }
    )
    @State private var commandController = SceneCommandController()
    @State private var pendingDeepLink: MusicDeepLink?
    @State private var presentedSheet: AppMenuSheet?
    @State private var nowPlayingSheet: AppMenuSheet?
    @State private var playerPresentation: PlayerPresentation?
    @State private var neteaseSharePresentation: NeteaseSharePresentation?
    @State private var nowPlayingSharePresentation: NeteaseSharePresentation?
    @State private var pendingMusicRoute: MusicRoute?
    @State private var pendingContentRoute: ContentRoute?
    @State private var lyricsReloadToken = 0
    @State private var menuAlert: MenuCommandAlert?
    @State private var isOpeningClipboardSong = false
    @State private var isTabViewBottomAccessorySuppressed = false
    @State private var hasRestoredPlayback = false
    @State private var hasHandledHeartModeLaunch = false
    @State private var heartModeLaunchErrorMessage: String?
    @Namespace private var playerTransitionNamespace
    @Namespace private var musicNavigationNamespace

    private let playerTransitionID = "now-playing"

    init(initialTab: AppTab = .home) {
        _selectedTab = State(initialValue: initialTab)
        #if DEBUG && targetEnvironment(simulator)
        if MeloXDesignPreview.isEnabled,
           let pageName = ProcessInfo.processInfo.environment["MELOX_UI_PAGE"],
           let page = NowPlayingPage(rawValue: pageName) {
            _playerPresentation = State(initialValue: .nowPlaying(initialPage: page))
        }
        #endif
    }

    var body: some View {
        Group {
            if settings.hasCompletedOnboarding {
                mainExperience
                    .task(id: pendingDeepLink) {
                        guard let link = pendingDeepLink else { return }
                        pendingDeepLink = nil
                        presentedSheet = nil
                        neteaseSharePresentation = nil
                        nowPlayingSharePresentation = nil
                        openMusicRoute(link.route)
                    }
            } else {
                OnboardingView()
            }
        }
        .onOpenURL { url in
            if let link = MusicDeepLink(url) { pendingDeepLink = link }
        }
    }

    private var presentedExperience: some View {
        playerAwareTabView
            .environment(commandController)
            .focusedSceneValue(\.sceneCommandController, commandController)
            .environment(
                \.openMusicRoute,
                OpenMusicRouteAction(action: openMusicRoute)
            )
            .environment(
                \.openNeteaseShare,
                OpenNeteaseShareAction(action: openNeteaseShare)
            )
            .environment(
                \.setTabViewBottomAccessorySuppressed,
                SetTabViewBottomAccessorySuppressedAction {
                    isTabViewBottomAccessorySuppressed = $0
                }
            )
            .fullScreenCover(
                item: $playerPresentation,
                onDismiss: finishPendingNavigation
            ) { destination in
                nowPlayingCoverContent(for: destination)
            }
            .sheet(item: $neteaseSharePresentation) { presentation in
                NeteaseShareSheet(presentation: presentation)
                    .environment(commandController)
                    .focusedSceneValue(\.sceneCommandController, commandController)
            }
            .sheet(item: $presentedSheet) { sheet in
                menuSheetContent(for: sheet)
                    .environment(commandController)
                    .focusedSceneValue(\.sceneCommandController, commandController)
            }
            .alert(
                menuAlert?.title ?? "",
                isPresented: menuAlertBinding(forNowPlaying: false)
            ) {
                menuAlertActions
            } message: {
                Text(menuAlert?.message ?? "")
            }
            .overlay {
                if isOpeningClipboardSong {
                    ProgressView("ui.clipboard.opening_song")
                        .padding()
                        .background(
                            .regularMaterial,
                            in: .rect(cornerRadius: 14)
                        )
                        .accessibilityLabel("ui.clipboard.opening_song_accessibility")
                }
            }
    }

    @ViewBuilder
    private func nowPlayingCoverContent(for destination: PlayerPresentation) -> some View {
        switch destination {
        case .nowPlaying(let initialPage, let initialFullScreenLyrics):
            NowPlayingView(
                initialPage: initialPage,
                initialFullScreenLyrics: initialFullScreenLyrics
            )
            .environment(commandController)
            .focusedSceneValue(\.sceneCommandController, commandController)
            .environment(
                \.openMusicRoute,
                OpenMusicRouteAction(action: openMusicRoute)
            )
            .environment(
                \.openNeteaseShare,
                OpenNeteaseShareAction { presentation in
                    presentNeteaseShare(
                        presentation,
                        fromNowPlaying: true
                    )
                }
            )
            .sheet(item: $nowPlayingSharePresentation) { presentation in
                NeteaseShareSheet(presentation: presentation)
                    .environment(commandController)
                    .focusedSceneValue(\.sceneCommandController, commandController)
            }
            .sheet(item: $nowPlayingSheet) { sheet in
                menuSheetContent(for: sheet)
                    .environment(commandController)
                    .focusedSceneValue(\.sceneCommandController, commandController)
            }
            .alert(
                menuAlert?.title ?? "",
                isPresented: menuAlertBinding(forNowPlaying: true)
            ) {
                menuAlertActions
            } message: {
                Text(menuAlert?.message ?? "")
            }
            .presentationBackground(.clear)
            .presentationContentInteraction(.resizes)
            .navigationTransition(
                .zoom(
                    sourceID: playerTransitionID,
                    in: playerTransitionNamespace
                )
            )
        }
    }

    private var lifecycleExperience: some View {
        presentedExperience
            .task {
                await player.restore()
                guard !Task.isCancelled else { return }
                hasRestoredPlayback = true
            }
            .task(
                id: HeartModeLaunchReadiness(
                    hasRestoredPlayback: hasRestoredPlayback,
                    isLoggedIn: library.isLoggedIn,
                    canStartHeartMode: library.canStartHeartMode
                )
            ) {
                await startHeartModeOnLaunchIfNeeded()
            }
            .task(id: LyricsLoadRequest(
                songID: player.currentSong?.id, preference: settings.lyricsSourcePreference,
                customSource: settings.lyricsSourcePreference == .custom ? settings.customLyrics.selected : nil,
                reloadToken: lyricsReloadToken
            )) { await synchronizeLyrics() }
            .task {
                await floatingLyrics.monitor()
            }
            .task(id: settings.cookie) {
                await library.refresh()
            }
            .background(alignment: .topLeading) {
                FloatingLyricsPictureInPictureSource(
                    controller: floatingLyrics
                )
                .frame(
                    width:
                        FloatingLyricsPictureInPictureSource
                            .sourceSize.width,
                    height:
                        FloatingLyricsPictureInPictureSource
                            .sourceSize.height
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .onAppear {
                configureCommandController()
                commandRegistry.activate(commandController)
                if usesTabletNavigation,
                   settings.restoresLastSelectedTab,
                   navigationTabs.contains(settings.lastSelectedTab) {
                    selectedTab = settings.lastSelectedTab
                }
                syncCommandControllerNavigationState()
            }
            .onDisappear {
                commandRegistry.unregister(commandController)
            }
            .onChange(of: selectedTab) { _, tab in
                settings.lastSelectedTab = tab
                syncCommandControllerNavigationState()
            }
            .onChange(of: navigationPaths[selectedTab]?.count ?? 0) {
                syncCommandControllerNavigationState()
            }
            .onChange(of: navigationTabs) { _, tabs in
                guard !tabs.contains(selectedTab) else { return }
                if settings.homeTabs.contains(selectedTab),
                   tabs.contains(.home) {
                    selectedTab = .home
                } else if let page = selectedTab.libraryPage,
                          settings.embeddedLibraryPages.contains(page), tabs.contains(.library) {
                    settings.lastLibraryPage = page
                    selectedTab = .library
                } else {
                    selectedTab = settings.fallbackNavigationTab
                }
            }
            .onChange(of: scenePhase) { _, phase in
                player.refreshLyricsNotification()
                guard phase == .active else { return }
                commandRegistry.activate(commandController)
                player.refreshLyricsLiveActivity()
            }
            .onChange(of: floatingLyrics.restorationRequestID) {
                guard floatingLyrics.restorationRequestID > 0,
                      player.currentSong != nil else {
                    floatingLyrics.completeRestoration(success: false)
                    return
                }

                presentPlayer(page: .lyrics)
                Task { @MainActor in
                    await Task.yield()
                    floatingLyrics.completeRestoration(success: true)
                }
            }
    }

    private var mainExperience: some View {
        lifecycleExperience
            .alert(
                "ui.error.playback.title",
                isPresented: Binding(
                    get: { player.playbackIssue != nil },
                    set: { isPresented in
                        if !isPresented {
                            player.dismissPlaybackIssue()
                        }
                    }
                )
            ) {
                if player.canPlayNext {
                    Button("ui.player.play_next") {
                        player.dismissPlaybackIssue()
                        Task { await player.next() }
                    }
                }
                Button("ui.common.ok", role: .cancel) {
                    player.dismissPlaybackIssue()
                }
            } message: {
                Text(player.playbackIssue?.message ?? L10n.string("ui.error.playback.current_unavailable"))
            }
            .alert(
                "ui.error.heart_mode_launch.title",
                isPresented: Binding(
                    get: { heartModeLaunchErrorMessage != nil },
                    set: { isPresented in
                        if !isPresented {
                            heartModeLaunchErrorMessage = nil
                        }
                    }
                )
            ) {
                Button("ui.common.ok", role: .cancel) {
                    heartModeLaunchErrorMessage = nil
                }
            } message: {
                Text(heartModeLaunchErrorMessage ?? L10n.string("ui.error.try_again_later"))
            }
            .alert(
                "ui.error.download.title",
                isPresented: Binding(
                    get: {
                        AppFeatureAvailability.downloads
                            && downloads.errorMessage != nil
                    },
                    set: { isPresented in
                        if !isPresented {
                            downloads.clearError()
                        }
                    }
                )
            ) {
                Button("ui.common.ok", role: .cancel) {
                    downloads.clearError()
                }
            } message: {
                Text(downloads.errorMessage ?? L10n.string("ui.error.download.operation_failed"))
            }
            .alert(
                "ui.error.floating_lyrics.title",
                isPresented: Binding(
                    get: { floatingLyrics.errorMessage != nil },
                    set: { isPresented in
                        if !isPresented {
                            floatingLyrics.dismissError()
                        }
                    }
                )
            ) {
                Button("ui.common.ok", role: .cancel) {
                    floatingLyrics.dismissError()
                }
            } message: {
                Text(
                    floatingLyrics.errorMessage
                        ?? L10n.string("ui.error.picture_in_picture.unavailable")
                )
            }
            .coordinateListenTogether()
            .recognizesClipboardLinksOnLaunch { song in
                openMusicRoute(.song(song))
            }
            .appLaunchExperience()
    }

    private func synchronizeLyrics() async {
        let song = player.currentSong
        let lyricSong = song?.isPodcastProgram == true ? nil : song
        await lyrics.load(for: lyricSong)
        guard !Task.isCancelled else { return }
        player.setNowPlayingLyrics(lyrics.lyrics, for: lyricSong?.id)
    }

    private func startHeartModeOnLaunchIfNeeded() async {
        guard !hasHandledHeartModeLaunch,
              hasRestoredPlayback else {
            return
        }
        guard settings.startsHeartModeOnLaunch else {
            hasHandledHeartModeLaunch = true
            return
        }
        guard library.isLoggedIn else {
            hasHandledHeartModeLaunch = true
            return
        }
        if player.isHeartModeActive, !player.queue.isEmpty {
            hasHandledHeartModeLaunch = true
            if !player.isPlaying {
                player.togglePlayback()
            }
            return
        }
        guard library.canStartHeartMode,
              let playlistID = library.likedPlaylistID,
              let seedSongID = library.randomHeartModeSeedSongID() else {
            return
        }

        hasHandledHeartModeLaunch = true
        do {
            try await player.playHeartMode(
                playlistID: playlistID,
                seedSongID: seedSongID
            )
        } catch is CancellationError {
            return
        } catch {
            heartModeLaunchErrorMessage = error.localizedDescription
        }
    }

    @ViewBuilder
    private var playerAwareTabView: some View {
        if player.currentSong != nil {
            if #available(iOS 26.1, *) {
                tabs
                    .tabViewBottomAccessory(
                        isEnabled: !isTabViewBottomAccessorySuppressed
                    ) {
                        miniPlayer
                    }
            } else {
                tabs
                    .tabViewBottomAccessory {
                        if !isTabViewBottomAccessorySuppressed {
                            miniPlayer
                        }
                    }
            }
        } else {
            tabs
        }
    }

    @ViewBuilder
    private var miniPlayer: some View {
        if usesTabletNavigation {
            TabletMiniPlayerView(
                artworkTransitionID: playerTransitionID,
                artworkTransitionNamespace: playerTransitionNamespace,
                onExpand: presentPlayer
            )
        } else {
            MiniPlayerView(
                artworkTransitionID: playerTransitionID,
                artworkTransitionNamespace: playerTransitionNamespace
            ) {
                presentPlayer()
            }
        }
    }

    private var usesTabletNavigation: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
            && horizontalSizeClass == .regular
    }

    private var sidebarHomeTabs: [AppTab] {
        let otherTabs = Set(settings.visibleTabs + sidebarLibraryTabs)
        return settings.homeTabs.filter { $0 != .recommended && !otherTabs.contains($0) }
    }

    private var sidebarLibraryTabs: [AppTab] {
        let primaryTabs = Set(settings.visibleTabs)
        return settings.embeddedLibraryPages.map { AppTab(libraryPage: $0) }.filter { !primaryTabs.contains($0) }
    }

    private var navigationTabs: [AppTab] {
        settings.visibleTabs
            + (usesTabletNavigation ? sidebarHomeTabs + sidebarLibraryTabs : [])
    }

    private var displayedPrimaryTabs: [AppTab] {
        guard usesTabletNavigation, settings.visibleTabs.contains(.search) else { return settings.visibleTabs }
        return [.search] + settings.visibleTabs.filter { $0 != .search }
    }

    private var tabs: some View {
        TabView(selection: Binding(
            get: { selectedTab },
            set: { tab in
                if tab == .search, selectedTab == .search {
                    navigationPaths[.search] = NavigationPath()
                    search.isPresented = true
                }
                selectedTab = tab
            }
        )) {
            ForEach(displayedPrimaryTabs) { tab in
                Tab(
                    tab.title,
                    systemImage: tab.systemImage,
                    value: tab,
                    role: tab == .search && !usesTabletNavigation ? .search : nil
                ) {
                    tabNavigationStack(for: tab)
                }
            }

            if usesTabletNavigation {
                if !sidebarHomeTabs.isEmpty {
                    TabSection("ui.navigation.home") {
                        ForEach(sidebarHomeTabs) { tab in
                            Tab(tab.title, systemImage: tab.systemImage, value: tab) {
                                tabNavigationStack(for: tab)
                            }
                        }
                    }
                    .tabPlacement(.sidebarOnly)
                }

                if !sidebarLibraryTabs.isEmpty {
                    TabSection("ui.navigation.library") {
                        ForEach(sidebarLibraryTabs) { tab in
                            Tab(
                                tab.libraryPage?.title ?? tab.title,
                                systemImage: tab.systemImage,
                                value: tab
                            ) {
                                tabNavigationStack(for: tab)
                            }
                        }
                    }
                    .tabPlacement(.sidebarOnly)
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .defaultAdaptableTabBarPlacement(usesTabletNavigation ? .sidebar : .automatic)
        .tabViewSidebarBottomBar {
            SidebarAccountButton(accessibilityLabel: accountToolbarAccessibilityLabel) {
                presentedSheet = .settings()
            } label: {
                HStack(spacing: 10) {
                    accountToolbarLabel
                        .frame(width: 28, height: 28)
                    Text(library.profile?.nickname ?? L10n.string("ui.account.login_settings"))
                        .font(.subheadline.weight(.medium))
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 16)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .tabBarMinimizeBehavior(usesTabletNavigation ? .never : .onScrollDown)
        .environment(\.musicUsesSidebar, usesTabletNavigation)
        .environment(\.musicNavigationNamespace, musicNavigationNamespace)
    }

    private func tabNavigationStack(for tab: AppTab) -> some View {
        NavigationStack(path: navigationPathBinding(for: tab)) {
            tabRoot(for: tab)
                .toolbar {
                    primaryToolbar(for: tab)
                }
                .navigationDestination(for: ContentRoute.self) { route in
                    contentDestination(for: route)
                }
                .musicDestinations(in: musicNavigationNamespace)
        }
    }

    private func presentPlayer(page: NowPlayingPage? = nil) {
        if let page, settings.rememberNowPlayingPage {
            settings.rememberedNowPlayingPage = page.rawValue
        }
        playerPresentation = .nowPlaying(initialPage: page ?? initialNowPlayingPage)
    }

    @ViewBuilder
    private func tabRoot(for tab: AppTab) -> some View {
        switch tab {
        case .home:
            HomeView()
        case .recommended:
            HomeRecommendedView()
                .navigationTitle("ui.navigation.recommended")
                .navigationBarTitleDisplayMode(.large)
        case .music:
            MusicReleasesView()
                .navigationTitle("ui.navigation.music")
        case .podcasts:
            PodcastHomeView()
        case .explore:
            ExploreView()
        case .library:
            LibraryView()
        case .search:
            SearchView(search: search)
                .modifier(SearchTabConfiguration(search: search))
        case .librarySongs,
             .libraryPlaylists,
             .libraryAlbums,
             .libraryArtists,
             .libraryPodcasts,
             .libraryDownloads,
             .libraryLocalMusic,
             .libraryCloud,
             .libraryHistory:
            if let page = tab.libraryPage {
                LibraryView(fixedPage: page)
            }
        }
    }

    @ToolbarContentBuilder
    private func primaryToolbar(
        for tab: AppTab
    ) -> some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if library.isLoggedIn {
                Button {
                    navigate(to: .privateMessages, in: tab)
                } label: {
                    MusicToolbarSymbol(systemName: "bubble.left.and.bubble.right")
                }
                .accessibilityLabel("ui.messages.private.title")
                .accessibilityHint("ui.messages.private.open_hint")
                .accessibilityIdentifier("navigation-private-messages")
            }

            Button {
                navigate(to: .songRecognition, in: tab)
            } label: {
                MusicToolbarSymbol(systemName: "waveform")
            }
            .accessibilityLabel("ui.recognition.title")
            .accessibilityIdentifier("navigation-recognition")

            if !usesTabletNavigation {
                Button {
                    presentedSheet = .settings()
                } label: {
                    accountToolbarLabel
                }
                .accessibilityLabel(accountToolbarAccessibilityLabel)
            }
        }
    }

    @ViewBuilder
    private func contentDestination(
        for route: ContentRoute
    ) -> some View {
        switch route {
        case .privateMessages:
            NeteasePrivateMessagesView()
        case .songRecognition:
            SongRecognitionView()
        }
    }

    @ViewBuilder
    private var accountToolbarLabel: some View {
        if let profile = library.profile {
            AsyncImage(url: profile.artworkURL) { phase in
                if let image = phase.image {
                    image
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "person.fill")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 28, height: 28)
            .background(.quaternary, in: .circle)
            .clipShape(.circle)
        } else {
            MusicToolbarSymbol(
                systemName: library.isLoggedIn
                    ? "person.crop.circle.fill"
                    : "person.crop.circle"
            )
        }
    }

    private var accountToolbarAccessibilityLabel: String {
        if let profile = library.profile {
            return L10n.format("ui.account.settings_for_user", profile.nickname)
        }
        return library.isLoggedIn
            ? L10n.string("ui.account.settings")
            : L10n.string("ui.account.login_settings")
    }

    private func navigationPathBinding(
        for tab: AppTab
    ) -> Binding<NavigationPath> {
        Binding(
            get: {
                navigationPaths[tab] ?? NavigationPath()
            },
            set: {
                navigationPaths[tab] = $0
            }
        )
    }

    private var initialNowPlayingPage: NowPlayingPage {
        guard settings.rememberNowPlayingPage else { return .artwork }
        return NowPlayingPage(rawValue: settings.rememberedNowPlayingPage) ?? .artwork
    }

    private func openMusicRoute(_ route: MusicRoute) {
        guard playerPresentation == nil else {
            pendingMusicRoute = route
            playerPresentation = nil
            return
        }
        navigate(to: route)
    }

    private func openNeteaseShare(
        _ presentation: NeteaseSharePresentation
    ) {
        presentNeteaseShare(presentation, fromNowPlaying: false)
    }

    private func presentNeteaseShare(
        _ presentation: NeteaseSharePresentation,
        fromNowPlaying: Bool
    ) {
        Task { @MainActor in
            // Menu actions can fire before the system has completed
            // dismissing the menu. Present on the next settled UI turn.
            try? await Task.sleep(for: .milliseconds(140))
            if fromNowPlaying {
                nowPlayingSharePresentation = presentation
            } else {
                neteaseSharePresentation = presentation
            }
        }
    }

    private func finishPendingNavigation() {
        if let route = pendingMusicRoute {
            pendingMusicRoute = nil
            navigate(to: route)
        }
        if let contentRoute = pendingContentRoute {
            pendingContentRoute = nil
            navigate(to: contentRoute, in: selectedTab)
        }
    }

    private func navigate(
        to route: ContentRoute,
        in tab: AppTab
    ) {
        var path = navigationPaths[tab] ?? NavigationPath()
        path.append(route)
        navigationPaths[tab] = path
    }

    private func navigate(to route: MusicRoute) {
        var path = navigationPaths[selectedTab] ?? NavigationPath()
        path.append(route)
        navigationPaths[selectedTab] = path
    }

    // MARK: - Menu Bar Commands

    private func configureCommandController() {
        commandController.onSelectTab = { [self] tab in
            selectTab(tab)
        }
        commandController.onOpenSearch = { [self] in
            openSearchFromMenu()
        }
        commandController.onOpenLibraryPage = { [self] page in
            openLibraryPage(page)
        }
        commandController.onOpenMusicRoute = { [self] route in
            openMusicRoute(route)
        }
        commandController.onOpenPrivateMessages = { [self] in
            openContentRoute(.privateMessages)
        }
        commandController.onOpenSongRecognition = { [self] in
            openContentRoute(.songRecognition)
        }
        commandController.onNavigateBack = { [self] in
            navigateBack()
        }
        commandController.onPopToRoot = { [self] in
            popToRoot()
        }
        commandController.onPresentSheet = { [self] sheet in
            presentMenuSheet(sheet)
        }
        commandController.onPresentNeteaseShare = { [self] presentation in
            presentNeteaseShare(
                presentation,
                fromNowPlaying: playerPresentation != nil
            )
        }
        commandController.onToggleNowPlaying = { [self] in
            toggleNowPlaying()
        }
        commandController.onToggleNowPlayingPage = { [self] page in
            toggleNowPlayingPage(page)
        }
        commandController.onToggleFullScreenLyrics = { [self] in
            toggleFullScreenLyrics()
        }
        commandController.onOpenClipboardLink = { [self] in
            openClipboardLink()
        }
        commandController.onCheckForUpdates = { [self] in
            checkForUpdatesFromMenu()
        }
        commandController.onStartHeartMode = { [self] in
            startHeartModeFromMenu()
        }
        commandController.onStartPrivateRoaming = { [self] in
            startPrivateRoamingFromMenu()
        }
        commandController.onStartSimilarSongs = { [self] in
            startSimilarSongsFromMenu()
        }
        commandController.onRefreshLyrics = { [self] in
            lyricsReloadToken &+= 1
        }
    }

    private func syncCommandControllerNavigationState() {
        commandController.selectedTab = selectedTab
        commandController.canNavigateBack = !(navigationPaths[selectedTab]?.isEmpty ?? true)
    }

    private func selectTab(_ tab: AppTab) {
        playerPresentation = nil
        guard navigationTabs.contains(tab) else { return }
        if tab == .search {
            navigationPaths[.search] = NavigationPath()
            search.isPresented = true
        }
        selectedTab = tab
    }

    private func openSearchFromMenu() {
        playerPresentation = nil
        selectedTab = .search
        navigationPaths[.search] = NavigationPath()
        search.isPresented = true
    }

    private func openLibraryPage(_ page: LibraryPage) {
        playerPresentation = nil
        let tab = AppTab(libraryPage: page)
        if navigationTabs.contains(tab) {
            selectedTab = tab
        } else if navigationTabs.contains(.library) {
            selectedTab = .library
            settings.lastLibraryPage = page
            commandController.requestLibraryPage(page)
        } else if navigationTabs.contains(.home) {
            selectedTab = .home
            settings.lastLibraryPage = page
            commandController.requestLibraryPage(page)
        }
    }

    private func openContentRoute(_ route: ContentRoute) {
        guard playerPresentation == nil else {
            pendingContentRoute = route
            playerPresentation = nil
            return
        }
        navigate(to: route, in: selectedTab)
    }

    private func navigateBack() {
        guard playerPresentation == nil else { return }
        var path = navigationPaths[selectedTab] ?? NavigationPath()
        guard !path.isEmpty else { return }
        path.removeLast()
        navigationPaths[selectedTab] = path
    }

    private func popToRoot() {
        guard playerPresentation == nil else { return }
        navigationPaths[selectedTab] = NavigationPath()
    }

    private func toggleNowPlaying() {
        if playerPresentation != nil {
            playerPresentation = nil
        } else if player.currentSong != nil {
            presentPlayer()
        }
    }

    private func toggleNowPlayingPage(_ page: NowPlayingPage) {
        guard player.currentSong != nil else { return }
        guard page != .lyrics || player.currentSong?.isPodcastProgram != true else { return }
        if playerPresentation != nil {
            commandController.sendNowPlayingCommand(.togglePage(page))
        } else {
            presentPlayer(page: page)
        }
    }

    private func toggleFullScreenLyrics() {
        guard let song = player.currentSong, !song.isPodcastProgram else { return }
        if playerPresentation != nil {
            commandController.sendNowPlayingCommand(.toggleFullScreenLyrics)
        } else {
            playerPresentation = .nowPlaying(initialPage: .lyrics, initialFullScreenLyrics: true)
        }
    }

    private func presentMenuSheet(_ sheet: AppMenuSheet) {
        if playerPresentation != nil {
            if nowPlayingSheet != nil, nowPlayingSheet?.id != sheet.id {
                nowPlayingSheet = nil
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(140))
                    nowPlayingSheet = sheet
                }
            } else {
                nowPlayingSheet = sheet
            }
        } else {
            if presentedSheet != nil, presentedSheet?.id != sheet.id {
                presentedSheet = nil
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(140))
                    presentedSheet = sheet
                }
            } else {
                presentedSheet = sheet
            }
        }
    }

    private func openClipboardLink() {
        guard let text = UIPasteboard.general.string,
              let link = NeteaseMusicLinkParser.parse(text) else {
            menuAlert = MenuCommandAlert(
                title: L10n.string("ui.clipboard.title"),
                message: L10n.string("ui.menu.clipboard.no_link"),
                releaseURL: nil
            )
            return
        }

        switch link {
        case .listenTogether(let invitation):
            presentMenuSheet(.listenTogether(invitationText: invitation.invitationText))
        case .song(let id):
            guard !isOpeningClipboardSong else { return }
            isOpeningClipboardSong = true
            Task { @MainActor in
                defer { isOpeningClipboardSong = false }
                do {
                    let songs = try await api.songDetails(ids: [id])
                    try Task.checkCancellation()
                    guard let song = songs.first else {
                        menuAlert = MenuCommandAlert(
                            title: L10n.string("ui.clipboard.error.title"),
                            message: L10n.string("ui.clipboard.error.song_not_found"),
                            releaseURL: nil
                        )
                        return
                    }
                    openMusicRoute(.song(song))
                } catch is CancellationError {
                    return
                } catch {
                    menuAlert = MenuCommandAlert(
                        title: L10n.string("ui.clipboard.error.title"),
                        message: error.localizedDescription,
                        releaseURL: nil
                    )
                }
            }
        }
    }

    private func checkForUpdatesFromMenu() {
        Task { @MainActor in
            do {
                let result = try await AppUpdateService.checkLatestRelease(
                    currentVersion: Bundle.main.appReleaseVersion
                )
                if result.hasUpdate {
                    menuAlert = MenuCommandAlert(
                        title: L10n.string("ui.about.update_available.title"),
                        message: L10n.format(
                            "ui.about.update_available.message",
                            result.currentVersion,
                            result.latestVersion
                        ),
                        releaseURL: result.releaseURL
                    )
                } else {
                    menuAlert = MenuCommandAlert(
                        title: L10n.string("ui.about.up_to_date.title"),
                        message: L10n.format(
                            "ui.about.up_to_date.message",
                            result.currentVersion
                        ),
                        releaseURL: nil
                    )
                }
            } catch {
                menuAlert = MenuCommandAlert(
                    title: L10n.string("ui.about.update_check_failed.title"),
                    message: error.localizedDescription,
                    releaseURL: nil
                )
            }
        }
    }

    private func startHeartModeFromMenu() {
        guard !player.isListenTogetherSessionActive else { return }
        guard library.isLoggedIn else {
            menuAlert = MenuCommandAlert(
                title: L10n.string("ui.error.operation_failed.title"),
                message: L10n.string("ui.home.error.login_required"),
                releaseURL: nil
            )
            return
        }
        guard let playlistID = library.likedPlaylistID,
              let seedSongID = library.randomHeartModeSeedSongID() else {
            menuAlert = MenuCommandAlert(
                title: L10n.string("ui.error.operation_failed.title"),
                message: L10n.string("ui.home.error.liked_songs_required"),
                releaseURL: nil
            )
            return
        }

        Task { @MainActor in
            do {
                try await player.playHeartMode(
                    playlistID: playlistID,
                    seedSongID: seedSongID
                )
            } catch is CancellationError {
                return
            } catch {
                menuAlert = MenuCommandAlert(
                    title: L10n.string("ui.error.operation_failed.title"),
                    message: error.localizedDescription,
                    releaseURL: nil
                )
            }
        }
    }

    private func startPrivateRoamingFromMenu() {
        guard !player.isListenTogetherSessionActive else { return }
        guard library.isLoggedIn else {
            menuAlert = MenuCommandAlert(
                title: L10n.string("ui.error.operation_failed.title"),
                message: L10n.string("ui.home.error.login_required"),
                releaseURL: nil
            )
            return
        }

        Task { @MainActor in
            do {
                let songs = try await api.personalFM(
                    mode: .explore,
                    limit: 30
                )
                guard !songs.isEmpty else {
                    menuAlert = MenuCommandAlert(
                        title: L10n.string("ui.error.operation_failed.title"),
                        message: L10n.string("ui.home.error.no_playable_recommendations"),
                        releaseURL: nil
                    )
                    return
                }
                await player.startPrivateRoaming(with: songs)
            } catch is CancellationError {
                return
            } catch {
                menuAlert = MenuCommandAlert(
                    title: L10n.string("ui.error.operation_failed.title"),
                    message: error.localizedDescription,
                    releaseURL: nil
                )
            }
        }
    }

    private func startSimilarSongsFromMenu() {
        guard let currentSong = player.currentSong,
              !currentSong.isPodcastProgram else {
            menuAlert = MenuCommandAlert(
                title: L10n.string("ui.error.operation_failed.title"),
                message: L10n.string("ui.home.error.current_song_required"),
                releaseURL: nil
            )
            return
        }

        Task { @MainActor in
            do {
                let songs = try await api.similarSongs(
                    id: currentSong.id,
                    limit: 50
                )
                guard !songs.isEmpty else {
                    menuAlert = MenuCommandAlert(
                        title: L10n.string("ui.error.operation_failed.title"),
                        message: L10n.string("ui.home.error.no_playable_recommendations"),
                        releaseURL: nil
                    )
                    return
                }
                await player.playAll(songs)
            } catch is CancellationError {
                return
            } catch {
                menuAlert = MenuCommandAlert(
                    title: L10n.string("ui.error.operation_failed.title"),
                    message: error.localizedDescription,
                    releaseURL: nil
                )
            }
        }
    }

    private func menuAlertBinding(forNowPlaying: Bool) -> Binding<Bool> {
        Binding(
            get: {
                menuAlert != nil && (playerPresentation != nil) == forNowPlaying
            },
            set: { isPresented in
                if !isPresented {
                    menuAlert = nil
                }
            }
        )
    }

    @ViewBuilder
    private var menuAlertActions: some View {
        if let releaseURL = menuAlert?.releaseURL {
            Button("ui.about.open_release_page") {
                openURL(releaseURL)
                menuAlert = nil
            }
            Button("ui.common.ok", role: .cancel) {
                menuAlert = nil
            }
        } else {
            Button("ui.common.ok", role: .cancel) {
                menuAlert = nil
            }
        }
    }

    @ViewBuilder
    private func menuSheetContent(for sheet: AppMenuSheet) -> some View {
        switch sheet {
        case .settings(let initialRoute):
            SettingsSheetContainer(
                initialRoute: initialRoute,
                musicNavigationNamespace: musicNavigationNamespace
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.hidden)
            .presentationCornerRadius(32)
        case .login:
            DismissibleSheetStack {
                NeteaseLoginView()
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        case .about:
            DismissibleSheetStack {
                AboutView()
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        case .releaseNotes:
            DismissibleSheetStack {
                ReleaseNotesView(
                    releaseNotes: releaseNotes.currentReleaseNotes,
                    currentVersion: releaseNotes.currentVersion
                )
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        case .newPlaylist:
            PlaylistCreationSheet { name, isPrivate in
                try await library.createPlaylist(name: name, isPrivate: isPrivate)
            }
            .presentationDetents([.medium])
        case .sleepTimer:
            PlaybackSleepTimerSheet()
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        case .listenTogether(let invitationText):
            ListenTogetherView(invitationText: invitationText)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        case .equalizer:
            DismissibleSheetStack(closePlacement: .cancellationAction) {
                EqualizerSettingsView()
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        case .addToPlaylist(let song):
            AddToPlaylistSheet(song: song)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        case .songComments(let song):
            SongCommentsSheet(song: song)
        case .songWiki(let song):
            SongWikiSheet(song: song)
        case .systemShare(let url):
            SystemShareSheet(activityItems: [url])
        }
    }
}

private struct SettingsSheetContainer: View {
    let musicNavigationNamespace: Namespace.ID
    @State private var path: NavigationPath

    init(
        initialRoute: SettingsRoute?,
        musicNavigationNamespace: Namespace.ID
    ) {
        self.musicNavigationNamespace = musicNavigationNamespace
        var initialPath = NavigationPath()
        if let initialRoute {
            initialPath.append(initialRoute)
        }
        _path = State(initialValue: initialPath)
    }

    var body: some View {
        NavigationStack(path: $path) {
            SettingsView()
                .musicDestinations(in: musicNavigationNamespace)
        }
    }
}

private struct DismissibleSheetStack<Content: View>: View {
    @Environment(\.dismiss) private var dismiss

    var closePlacement: ToolbarItemPlacement = .topBarTrailing
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationStack {
            content()
                .toolbar {
                    ToolbarItem(placement: closePlacement) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel("ui.common.close")
                    }
                }
        }
    }
}
