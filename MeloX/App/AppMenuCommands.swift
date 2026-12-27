import SwiftUI
import UIKit

struct AppMenuCommands: Commands {
    let settings: AppSettings
    let api: NeteaseAPI
    let library: LibraryStore
    let player: PlayerStore
    let floatingLyrics: FloatingLyricsController
    let listenTogether: ListenTogetherStore
    let commandRegistry: AppCommandRegistry

    var body: some Commands {
        AppSystemMenuCommands(
            settings: settings,
            library: library,
            player: player,
            commandRegistry: commandRegistry
        )
        AppViewMenuCommands(
            settings: settings,
            player: player,
            floatingLyrics: floatingLyrics,
            commandRegistry: commandRegistry
        )
        AppPlaybackMenuCommands(
            settings: settings,
            api: api,
            library: library,
            player: player,
            commandRegistry: commandRegistry
        )
        AppSongMenuCommands(
            settings: settings,
            library: library,
            player: player,
            listenTogether: listenTogether,
            commandRegistry: commandRegistry
        )
        AppNavigationMenuCommands(
            settings: settings,
            library: library,
            player: player,
            commandRegistry: commandRegistry
        )
    }
}

private struct AppSystemMenuCommands: Commands {
    let settings: AppSettings
    let library: LibraryStore
    let player: PlayerStore
    let commandRegistry: AppCommandRegistry

    @Environment(\.openURL) private var openURL
    @FocusedValue(\.sceneCommandController) private var focusedController

    private var controller: SceneCommandController? {
        focusedController ?? commandRegistry.activeController
    }

    private var isReady: Bool {
        settings.hasCompletedOnboarding && controller != nil
    }

    var body: some Commands {
        let _ = settings.appLanguage

        CommandGroup(replacing: .appInfo) {
            Button {
                controller?.onPresentSheet?(.about)
            } label: {
                Label(L10n.string("ui.desktop.commands.about_melox"), systemImage: "info.circle")
            }
            .disabled(!isReady)

            Button {
                controller?.onCheckForUpdates?()
            } label: {
                Label(L10n.string("ui.about.check_updates"), systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(!isReady)
        }

        CommandGroup(replacing: .appSettings) {
            Button {
                controller?.onPresentSheet?(.settings())
            } label: {
                Label(L10n.string("ui.menu.settings"), systemImage: "gearshape")
            }
            .keyboardShortcut(",", modifiers: .command)
            .disabled(!isReady)

            Button {
                controller?.onPresentSheet?(
                    library.isLoggedIn ? .settings(initialRoute: .accountHome) : .login
                )
            } label: {
                Label(L10n.string("ui.menu.account"), systemImage: "person.crop.circle")
            }
            .disabled(!isReady)
        }

        CommandGroup(after: .newItem) {
            Button {
                controller?.onPresentSheet?(.newPlaylist)
            } label: {
                Label(L10n.string("ui.playlists.create.title"), systemImage: "text.badge.plus")
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(!isReady || !library.isLoggedIn)

            Button {
                controller?.onOpenClipboardLink?()
            } label: {
                Label(L10n.string("ui.menu.file.open_clipboard_link"), systemImage: "link.badge.plus")
            }
            .keyboardShortcut("o", modifiers: [.command, .shift])
            .disabled(!isReady)

            Divider()

            Button {
                Task { await library.refresh(force: true) }
            } label: {
                Label(L10n.string("ui.menu.file.refresh_library"), systemImage: "arrow.clockwise")
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(!isReady || !library.isLoggedIn || library.phase == .loading)

            Button {
                controller?.onRefreshLyrics?()
            } label: {
                Label(L10n.string("ui.menu.file.refresh_lyrics"), systemImage: "quote.bubble")
            }
            .keyboardShortcut("l", modifiers: [.command, .option])
            .disabled(!isReady || player.currentSong == nil || player.currentSong?.isPodcastProgram == true)
        }

        CommandGroup(replacing: .printItem) {}

        CommandGroup(after: .pasteboard) {
            Button {
                controller?.onOpenSearch?()
            } label: {
                Label(L10n.string("ui.navigation.search"), systemImage: "magnifyingglass")
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(!isReady)

            Divider()

            Button {
                player.clearPlaybackHistory()
            } label: {
                Label(L10n.string("ui.menu.edit.clear_playback_history"), systemImage: "trash")
            }
            .disabled(!isReady || player.playedQueueIndices.isEmpty || player.isListenTogetherSessionActive)
        }

        CommandGroup(replacing: .help) {
            Button {
                controller?.onPresentSheet?(.releaseNotes)
            } label: {
                Label(L10n.string("ui.about.release_notes"), systemImage: "doc.text")
            }
            .disabled(!isReady)

            Button {
                controller?.onCheckForUpdates?()
            } label: {
                Label(L10n.string("ui.about.check_updates"), systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(!isReady)

            Divider()

            Button {
                openURL(URL(string: "https://melox.luoxe.cn/")!)
            } label: {
                Label(L10n.string("ui.about.website"), systemImage: "globe")
            }

            Button {
                openURL(AppUpdateService.repositoryURL)
            } label: {
                Label(L10n.string("ui.about.github"), systemImage: "chevron.left.forwardslash.chevron.right")
            }

            Button {
                openURL(URL(string: "https://t.me/melox_official")!)
            } label: {
                Label(L10n.string("ui.about.telegram"), systemImage: "paperplane")
            }
        }
    }
}

private struct AppViewMenuCommands: Commands {
    let settings: AppSettings
    let player: PlayerStore
    let floatingLyrics: FloatingLyricsController
    let commandRegistry: AppCommandRegistry

    @FocusedValue(\.sceneCommandController) private var focusedController

    private var controller: SceneCommandController? {
        focusedController ?? commandRegistry.activeController
    }

    private var isReady: Bool {
        settings.hasCompletedOnboarding && controller != nil
    }

    private var isPodcast: Bool {
        player.currentSong?.isPodcastProgram == true
    }

    private var isShowingLyricsPage: Bool {
        controller?.isNowPlayingPresented == true
            && controller?.activeNowPlayingPage == .lyrics
            && controller?.isFullScreenLyricsPresented != true
    }

    private var isShowingQueuePage: Bool {
        controller?.isNowPlayingPresented == true
            && controller?.activeNowPlayingPage == .queue
    }

    var body: some Commands {
        let _ = settings.appLanguage

        CommandGroup(after: .sidebar) {
            Button {
                controller?.onToggleNowPlaying?()
            } label: {
                Label(
                    controller?.isNowPlayingPresented == true
                        ? L10n.string("ui.player.collapse")
                        : L10n.string("ui.menu.view.open_now_playing"),
                    systemImage: controller?.isNowPlayingPresented == true
                        ? "chevron.down.circle"
                        : "play.rectangle"
                )
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .disabled(!isReady || (player.currentSong == nil && controller?.isNowPlayingPresented != true))

            Button {
                controller?.onToggleNowPlayingPage?(.lyrics)
            } label: {
                Label(
                    isShowingLyricsPage
                        ? L10n.string("ui.menu.view.hide_lyrics")
                        : L10n.string("ui.desktop.commands.show_lyrics"),
                    systemImage: "quote.bubble"
                )
            }
            .keyboardShortcut("l", modifiers: [.command, .shift])
            .disabled(!isReady || player.currentSong == nil || isPodcast)

            Button {
                controller?.onToggleNowPlayingPage?(.queue)
            } label: {
                Label(
                    isShowingQueuePage
                        ? L10n.string("ui.menu.view.hide_queue")
                        : L10n.string("ui.desktop.commands.show_queue"),
                    systemImage: "list.bullet"
                )
            }
            .keyboardShortcut("q", modifiers: [.command, .shift])
            .disabled(!isReady || player.currentSong == nil)

            Button {
                controller?.onToggleFullScreenLyrics?()
            } label: {
                Label(
                    controller?.isFullScreenLyricsPresented == true
                        ? L10n.string("ui.menu.view.exit_fullscreen_lyrics")
                        : L10n.string("ui.menu.view.open_fullscreen_lyrics"),
                    systemImage: "arrow.up.left.and.arrow.down.right"
                )
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(!isReady || player.currentSong == nil || isPodcast)

            Button {
                floatingLyrics.toggle()
            } label: {
                Label(
                    floatingLyrics.isActive
                        ? L10n.string("ui.floating_lyrics.close")
                        : L10n.string("ui.floating_lyrics.open"),
                    systemImage: "pip"
                )
            }
            .keyboardShortcut("p", modifiers: [.command, .option])
            .disabled(!isReady || !floatingLyrics.isSupported || (player.currentSong == nil && !floatingLyrics.isActive))

            Divider()

            Menu {
                Toggle(
                    L10n.string("ui.lyrics.show_translation"),
                    isOn: Binding(
                        get: { settings.lyricsTranslationEnabled },
                        set: { settings.lyricsTranslationEnabled = $0 }
                    )
                )

                Toggle(
                    L10n.string("ui.settings.lyrics.content.show_romanization"),
                    isOn: Binding(
                        get: { settings.lyricsRomanizationEnabled },
                        set: { settings.lyricsRomanizationEnabled = $0 }
                    )
                )

                Toggle(
                    L10n.string("ui.settings.lyrics.content.official_word_by_word"),
                    isOn: Binding(
                        get: { settings.lyricsWordByWord },
                        set: { settings.lyricsWordByWord = $0 }
                    )
                )

                Divider()

                Picker(
                    L10n.string("ui.settings.lyrics.appearance.style"),
                    selection: Binding(
                        get: { settings.lyricsStyle },
                        set: { settings.lyricsStyle = $0 }
                    )
                ) {
                    ForEach(LyricsStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }

                Picker(
                    L10n.string("ui.settings.lyrics.content.default_source"),
                    selection: Binding(
                        get: { settings.lyricsSourcePreference },
                        set: { settings.lyricsSourcePreference = $0 }
                    )
                ) {
                    ForEach(LyricSourcePreference.allCases) { preference in
                        Text(preference.title).tag(preference)
                    }
                }
            } label: {
                Label(L10n.string("ui.menu.view.lyrics_display"), systemImage: "text.quote")
            }

            Menu {
                Picker(
                    L10n.string("ui.fullscreen_lyrics.style"),
                    selection: Binding(
                        get: { settings.fullScreenLyricsStyle },
                        set: { settings.fullScreenLyricsStyle = $0 }
                    )
                ) {
                    ForEach(FullScreenLyricsStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }

                Divider()

                Picker(
                    L10n.string("ui.folia.settings.mode"),
                    selection: Binding(
                        get: { settings.foliaLyrics.mode },
                        set: { mode in
                            settings.foliaLyrics.mode = mode
                            settings.fullScreenLyricsStyle = .folia
                        }
                    )
                ) {
                    ForEach(FoliaMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                Picker(
                    L10n.string("ui.folia.settings.background"),
                    selection: Binding(
                        get: { settings.foliaLyrics.backgroundStyle },
                        set: { settings.foliaLyrics.backgroundStyle = $0 }
                    )
                ) {
                    ForEach(FoliaBackgroundStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }

                Picker(
                    L10n.string("ui.folia.settings.intensity"),
                    selection: Binding(
                        get: { settings.foliaLyrics.animationIntensity },
                        set: { settings.foliaLyrics.animationIntensity = $0 }
                    )
                ) {
                    ForEach(FoliaAnimationIntensity.allCases) { intensity in
                        Text(intensity.title).tag(intensity)
                    }
                }
            } label: {
                Label(L10n.string("ui.menu.view.fullscreen_and_folia"), systemImage: "sparkles.rectangle.stack")
            }

            Menu {
                Picker(
                    L10n.string("ui.settings.player_appearance.background_style"),
                    selection: Binding(
                        get: { settings.playerBackgroundStyle },
                        set: { settings.playerBackgroundStyle = $0 }
                    )
                ) {
                    ForEach(PlayerBackgroundStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
            } label: {
                Label(L10n.string("ui.settings.player_appearance.background_style"), systemImage: "paintbrush")
            }

            Menu {
                Picker(
                    L10n.string("ui.settings.general.appearance.section"),
                    selection: Binding(
                        get: { settings.appearance },
                        set: { settings.appearance = $0 }
                    )
                ) {
                    ForEach(AppAppearance.allCases) { appearance in
                        Text(appearance.title).tag(appearance)
                    }
                }
            } label: {
                Label(L10n.string("ui.settings.general.appearance.section"), systemImage: "circle.lefthalf.filled")
            }
        }
    }
}

private struct AppPlaybackMenuCommands: Commands {
    let settings: AppSettings
    let api: NeteaseAPI
    let library: LibraryStore
    let player: PlayerStore
    let commandRegistry: AppCommandRegistry

    @FocusedValue(\.sceneCommandController) private var focusedController

    private var controller: SceneCommandController? {
        focusedController ?? commandRegistry.activeController
    }

    private var isReady: Bool {
        settings.hasCompletedOnboarding && controller != nil
    }

    private let standardModes: [NowPlayingPlaybackMode] = [
        .sequential,
        .repeatAll,
        .repeatOne,
        .shuffle,
    ]

    private let sleepTimerMinutes = [15, 30, 45, 60, 90]

    private var standardModeSelection: Binding<NowPlayingPlaybackMode?> {
        Binding(
            get: {
                player.isHeartModeActive ? nil : player.activePlaybackMode
            },
            set: { newValue in
                guard let mode = newValue else { return }
                player.applyStandardPlaybackMode(mode)
                player.presentModeToast(
                    systemImage: mode.systemImage,
                    title: mode.title
                )
            }
        )
    }

    private var heartModeBinding: Binding<Bool> {
        Binding(
            get: { player.isHeartModeActive },
            set: { enabled in
                NowPlayingHeartModeActions.toggle(
                    enable: enabled,
                    player: player,
                    library: library
                )
            }
        )
    }

    var body: some Commands {
        let _ = settings.appLanguage

        CommandMenu(L10n.string("ui.desktop.commands.controls")) {
            Button {
                player.togglePlayback()
            } label: {
                Label(
                    player.isPlaying
                        ? L10n.string("ui.player.pause")
                        : L10n.string("ui.common.play"),
                    systemImage: player.isPlaying ? "pause.fill" : "play.fill"
                )
            }
            .keyboardShortcut(" ", modifiers: [])
            .disabled(player.currentSong == nil)

            Button {
                Task { await player.previous() }
            } label: {
                Label(L10n.string("ui.player.previous"), systemImage: "backward.fill")
            }
            .keyboardShortcut(.leftArrow, modifiers: .command)
            .disabled(player.currentSong == nil)

            Button {
                Task { await player.next() }
            } label: {
                Label(L10n.string("ui.player.next"), systemImage: "forward.fill")
            }
            .keyboardShortcut(.rightArrow, modifiers: .command)
            .disabled(player.currentSong == nil || !player.canPlayNext)

            Button {
                player.seek(to: max(player.estimatedProgress() - 15, 0))
            } label: {
                Label(L10n.string("ui.menu.controls.seek_backward"), systemImage: "gobackward.15")
            }
            .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
            .disabled(player.currentSong == nil)

            Button {
                player.seek(to: min(player.estimatedProgress() + 15, max(player.duration, 0)))
            } label: {
                Label(L10n.string("ui.menu.controls.seek_forward"), systemImage: "goforward.15")
            }
            .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            .disabled(player.currentSong == nil)

            if settings.playerVolumeControlMode == .independent {
                Divider()

                Button {
                    player.setVolume(player.volume + 0.1)
                } label: {
                    Label(L10n.string("ui.menu.controls.volume_up"), systemImage: "speaker.plus")
                }
                .keyboardShortcut(.upArrow, modifiers: .command)

                Button {
                    player.setVolume(player.volume - 0.1)
                } label: {
                    Label(L10n.string("ui.menu.controls.volume_down"), systemImage: "speaker.minus")
                }
                .keyboardShortcut(.downArrow, modifiers: .command)
            }

            Divider()

            Menu {
                Picker(L10n.string("ui.player.playback_mode"), selection: standardModeSelection) {
                    ForEach(standardModes) { mode in
                        Label(mode.title, systemImage: mode.systemImage)
                            .tag(Optional(mode))
                    }
                }

                Divider()

                Toggle(isOn: heartModeBinding) {
                    Label(L10n.string("ui.home.action.heart_mode"), systemImage: "heart.fill")
                }
                .disabled(player.isListenTogetherSessionActive || player.isStartingHeartMode)

                Button {
                    NowPlayingHeartModeActions.reroll(
                        player: player,
                        library: library
                    )
                } label: {
                    Label(L10n.string("ui.player.reroll_queue"), systemImage: "arrow.clockwise")
                }
                .keyboardShortcut("r", modifiers: [.command, .option, .shift])
                .disabled(
                    !(player.isHeartModeActive || player.isShuffled)
                        || player.isListenTogetherSessionActive
                        || player.isStartingHeartMode
                        || player.isReshuffling
                )
            } label: {
                Label(
                    L10n.string("ui.player.playback_mode"),
                    systemImage: player.activePlaybackMode.systemImage
                )
            }

            Button {
                player.toggleShuffle()
            } label: {
                Label(L10n.string("ui.player.shuffle"), systemImage: "shuffle")
            }
            .keyboardShortcut("s", modifiers: [.command, .option])
            .disabled(player.queue.isEmpty)

            Button {
                player.cycleRepeatMode()
            } label: {
                Label(
                    L10n.string("ui.desktop.commands.cycle_repeat"),
                    systemImage: player.repeatMode.systemImage
                )
            }
            .keyboardShortcut("r", modifiers: [.command, .option])
            .disabled(player.currentSong == nil)

            Toggle(
                isOn: Binding(
                    get: { player.isAutoplayEnabled },
                    set: { enabled in
                        if player.isAutoplayEnabled != enabled {
                            player.toggleAutoplay()
                        }
                    }
                )
            ) {
                Label(L10n.string("ui.menu.controls.autoplay"), systemImage: "infinity")
            }
            .disabled(player.isListenTogetherSessionActive)

            Toggle(
                isOn: Binding(
                    get: { player.isAutoMixEnabled },
                    set: { _ in player.toggleAutoMix() }
                )
            ) {
                Label(L10n.string("ui.settings.automix.title"), systemImage: "waveform.path")
            }
            .disabled(player.isListenTogetherSessionActive)

            Divider()

            Menu {
                if player.currentSong != nil, !player.availablePlaybackQualities.isEmpty {
                    Picker(
                        L10n.string("ui.player.quality"),
                        selection: Binding(
                            get: {
                                api.isCellularData ? settings.cellularQuality : settings.quality
                            },
                            set: { quality in
                                player.selectPlaybackQuality(quality)
                            }
                        )
                    ) {
                        ForEach(player.availablePlaybackQualities) { quality in
                            Text(quality.title).tag(quality)
                        }
                    }
                } else {
                    Picker(
                        L10n.string("ui.player.quality"),
                        selection: Binding(
                            get: {
                                api.isCellularData ? settings.cellularQuality : settings.quality
                            },
                            set: { quality in
                                if api.isCellularData {
                                    settings.cellularQuality = quality
                                } else {
                                    settings.quality = quality
                                }
                            }
                        )
                    ) {
                        ForEach(MusicQuality.allCases) { quality in
                            Text(quality.title).tag(quality)
                        }
                    }
                }
            } label: {
                Label(L10n.string("ui.player.playback_quality"), systemImage: "waveform")
            }

            Menu {
                Toggle(
                    L10n.string("ui.karaoke.title"),
                    isOn: Binding(
                        get: { player.isKaraokeEnabled },
                        set: { enabled in
                            if enabled {
                                if !player.isKaraokeEnabled {
                                    player.toggleKaraoke()
                                }
                            } else {
                                player.setKaraokeEnabled(false)
                            }
                        }
                    )
                )
                .keyboardShortcut("k", modifiers: [.command, .shift])
                .disabled(!player.isKaraokeAvailableForCurrentSong)

                Divider()

                Button(L10n.string("ui.menu.controls.karaoke_instrumental")) {
                    player.setKaraokeVocalLevel(0.0)
                }
                .disabled(!player.isKaraokeAvailableForCurrentSong)

                Button("25%") {
                    player.setKaraokeVocalLevel(0.25)
                }
                .disabled(!player.isKaraokeAvailableForCurrentSong)

                Button("50%") {
                    player.setKaraokeVocalLevel(0.5)
                }
                .disabled(!player.isKaraokeAvailableForCurrentSong)

                Button("75%") {
                    player.setKaraokeVocalLevel(0.75)
                }
                .disabled(!player.isKaraokeAvailableForCurrentSong)

                Button(L10n.string("ui.menu.controls.karaoke_original")) {
                    player.setKaraokeVocalLevel(1.0)
                }
                .disabled(!player.isKaraokeAvailableForCurrentSong)
            } label: {
                Label(L10n.string("ui.karaoke.title"), systemImage: "music.mic")
            }

            Menu {
                Toggle(
                    L10n.string("ui.settings.equalizer.enabled"),
                    isOn: Binding(
                        get: { settings.equalizer.isEnabled },
                        set: { enabled in
                            settings.equalizer.isEnabled = enabled
                            player.applyEqualizerSettings()
                        }
                    )
                )

                Divider()

                Picker(
                    L10n.string("ui.settings.equalizer.preset"),
                    selection: Binding(
                        get: { settings.equalizer.selectedPreset },
                        set: { preset in
                            settings.equalizer.apply(preset)
                            player.applyEqualizerSettings()
                        }
                    )
                ) {
                    if settings.equalizer.selectedPreset == .custom {
                        Text(AudioEqualizerPreset.custom.title)
                            .tag(AudioEqualizerPreset.custom)
                    }

                    ForEach(AudioEqualizerPreset.allCases.filter { $0 != .custom }) { preset in
                        Text(preset.title).tag(preset)
                    }
                }

                Divider()

                Button(L10n.string("ui.menu.controls.open_equalizer")) {
                    controller?.onPresentSheet?(.equalizer)
                }
                .disabled(!isReady)
            } label: {
                Label(L10n.string("ui.settings.equalizer.title"), systemImage: "slider.vertical.3")
            }

            Menu {
                ForEach(sleepTimerMinutes, id: \.self) { minutes in
                    Button(L10n.format("ui.sleep_timer.minutes_later", minutes)) {
                        player.sleepTimer.start(duration: TimeInterval(minutes * 60))
                    }
                }

                if player.sleepTimer.isActive {
                    Divider()

                    Button(role: .destructive) {
                        player.sleepTimer.cancel()
                    } label: {
                        Text(L10n.string("ui.sleep_timer.cancel"))
                    }
                }

                Divider()

                Button(L10n.string("ui.menu.controls.sleep_timer_details")) {
                    controller?.onPresentSheet?(.sleepTimer)
                }
                .disabled(!isReady)
            } label: {
                Label(
                    player.sleepTimer.isActive
                        ? L10n.string("ui.sleep_timer.active")
                        : L10n.string("ui.sleep_timer.title"),
                    systemImage: "timer"
                )
            }
        }
    }
}

private struct AppSongMenuCommands: Commands {
    let settings: AppSettings
    let library: LibraryStore
    let player: PlayerStore
    let listenTogether: ListenTogetherStore
    let commandRegistry: AppCommandRegistry

    @FocusedValue(\.sceneCommandController) private var focusedController

    private var controller: SceneCommandController? {
        focusedController ?? commandRegistry.activeController
    }

    private var isReady: Bool {
        settings.hasCompletedOnboarding && controller != nil
    }

    var body: some Commands {
        let _ = settings.appLanguage
        let song = player.currentSong
        let isNormalSong = (song?.id ?? 0) > 0 && song?.isPodcastProgram != true

        CommandMenu(L10n.string("ui.menu.song")) {
            Button {
                guard let song else { return }
                library.toggle(song: song)
            } label: {
                let isLiked = song.map { library.contains(song: $0) } ?? false
                Label(
                    isLiked
                        ? L10n.string("ui.common.unfavorite")
                        : L10n.string("ui.common.favorite"),
                    systemImage: isLiked ? "star.fill" : "star"
                )
            }
            .keyboardShortcut("l", modifiers: .command)
            .disabled(!isNormalSong || !library.isLoggedIn)

            Button {
                guard let song else { return }
                controller?.onPresentSheet?(.addToPlaylist(song))
            } label: {
                Label(L10n.string("ui.playlists.add_to"), systemImage: "plus.circle")
            }
            .keyboardShortcut("a", modifiers: [.command, .shift])
            .disabled(!isReady || !isNormalSong)

            Button {
                guard let song else { return }
                player.addToPlaybackQueue(song)
            } label: {
                Label(L10n.string("ui.player.add_to_queue"), systemImage: "text.badge.plus")
            }
            .disabled(song == nil)

            Menu {
                if let song, isNormalSong {
                    Button {
                        controller?.onPresentNeteaseShare?(
                            NeteaseSharePresentation(resource: .song(song), mode: .privateMessage)
                        )
                    } label: {
                        Label(L10n.string("ui.sharing.netease_private_message"), systemImage: "paperplane")
                    }

                    Button {
                        controller?.onPresentNeteaseShare?(
                            NeteaseSharePresentation(resource: .song(song), mode: .timeline)
                        )
                    } label: {
                        Label(L10n.string("ui.sharing.forward_to_feed"), systemImage: "arrowshape.turn.up.right")
                    }

                    Button {
                        controller?.onPresentSheet?(.systemShare(NeteaseShareResource.song(song).webURL))
                    } label: {
                        Label(L10n.string("ui.sharing.system_share"), systemImage: "square.and.arrow.up")
                    }

                    Divider()

                    Button {
                        UIPasteboard.general.url = NeteaseShareResource.song(song).webURL
                    } label: {
                        Label(L10n.string("ui.menu.song.copy_link"), systemImage: "doc.on.doc")
                    }
                }
            } label: {
                Label(L10n.string("ui.menu.song.share"), systemImage: "square.and.arrow.up")
            }
            .disabled(!isReady || !isNormalSong)

            Divider()

            Button {
                guard let song else { return }
                controller?.onPresentSheet?(.songComments(song))
            } label: {
                Label(L10n.string("ui.comments.view"), systemImage: "bubble.left.and.bubble.right")
            }
            .disabled(!isReady || !isNormalSong)

            Button {
                guard let song else { return }
                controller?.onPresentSheet?(.songWiki(song))
            } label: {
                Label(L10n.string("ui.song.credits.title"), systemImage: "info.circle")
            }
            .disabled(!isReady || !isNormalSong)

            Button {
                controller?.onPresentSheet?(.listenTogether())
            } label: {
                Label(
                    listenTogether.isInRoom
                        ? L10n.string("ui.listen_together.room")
                        : L10n.string("ui.listen_together.start"),
                    systemImage: "person.2.wave.2"
                )
            }
            .disabled(!isReady || (!isNormalSong && !listenTogether.isInRoom))

            Divider()

            Button {
                guard let album = song?.album else { return }
                controller?.onOpenMusicRoute?(.album(album))
            } label: {
                let title = song?.album.map { L10n.format("ui.album.go_to", $0.name) }
                    ?? L10n.string("ui.menu.song.go_to_album")
                Label(title, systemImage: "square.stack")
            }
            .disabled(!isReady || song?.album == nil || !isNormalSong)

            if let artists = song?.artists, artists.count > 1, isNormalSong {
                Menu {
                    ForEach(artists) { artist in
                        Button(artist.name) {
                            controller?.onOpenMusicRoute?(.artist(artist.id))
                        }
                    }
                } label: {
                    Label(L10n.string("ui.artist.go_to_generic"), systemImage: "music.mic")
                }
                .disabled(!isReady)
            } else {
                Button {
                    guard let artist = song?.artists.first else { return }
                    controller?.onOpenMusicRoute?(.artist(artist.id))
                } label: {
                    let title = song?.artists.first.map { L10n.format("ui.artist.go_to", $0.name) }
                        ?? L10n.string("ui.artist.go_to_generic")
                    Label(title, systemImage: "music.mic")
                }
                .disabled(!isReady || song?.artists.first == nil || !isNormalSong)
            }

            if let podcast = song?.podcastMetadata, settings.isContentFeatureEnabled(.podcasts) {
                Button {
                    controller?.onOpenMusicRoute?(.podcast(podcast.podcastSummary))
                } label: {
                    Label(L10n.format("ui.podcasts.go_to", podcast.radioName), systemImage: "mic")
                }
                .disabled(!isReady)
            }

            Button {
                controller?.onStartSimilarSongs?()
            } label: {
                Label(L10n.string("ui.home.action.similar_songs"), systemImage: "sparkles")
            }
            .disabled(!isReady || !isNormalSong)
        }
    }
}

private struct AppNavigationMenuCommands: Commands {
    let settings: AppSettings
    let library: LibraryStore
    let player: PlayerStore
    let commandRegistry: AppCommandRegistry

    @FocusedValue(\.sceneCommandController) private var focusedController

    private var controller: SceneCommandController? {
        focusedController ?? commandRegistry.activeController
    }

    private var isReady: Bool {
        settings.hasCompletedOnboarding && controller != nil
    }

    private var primaryTabs: [AppTab] {
        settings.visibleTabs.filter { $0 != .search }
    }

    private var enabledLibraryPages: [LibraryPage] {
        LibraryPage.availableCases.filter { page in
            page.requiredContentFeature.map(settings.isContentFeatureEnabled) ?? true
        }
    }

    var body: some Commands {
        let _ = settings.appLanguage

        CommandMenu(L10n.string("ui.desktop.commands.navigation")) {
            ForEach(Array(primaryTabs.enumerated()), id: \.element.id) { index, tab in
                if index < 9 {
                    Button {
                        controller?.onSelectTab?(tab)
                    } label: {
                        Label(tab.title, systemImage: tab.systemImage)
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                    .disabled(!isReady)
                } else {
                    Button {
                        controller?.onSelectTab?(tab)
                    } label: {
                        Label(tab.title, systemImage: tab.systemImage)
                    }
                    .disabled(!isReady)
                }
            }

            Menu {
                ForEach(enabledLibraryPages) { page in
                    Button {
                        controller?.onOpenLibraryPage?(page)
                    } label: {
                        Label(page.title, systemImage: page.systemImage)
                    }
                }
            } label: {
                Label(L10n.string("ui.navigation.library"), systemImage: "music.note.list")
            }
            .disabled(!isReady)

            Divider()

            Menu {
                Button {
                    controller?.onOpenMusicRoute?(.dailySongs)
                } label: {
                    Label(L10n.string("ui.home.action.daily_songs"), systemImage: "calendar")
                }

                Button {
                    controller?.onOpenMusicRoute?(.toplists)
                } label: {
                    Label(L10n.string("ui.toplists.title"), systemImage: "flame")
                }

                Button {
                    controller?.onOpenMusicRoute?(.newAlbums)
                } label: {
                    Label(L10n.string("ui.albums.new.title"), systemImage: "opticaldisc")
                }

                Button {
                    controller?.onOpenMusicRoute?(
                        .playlist(
                            Playlist(
                                id: Playlist.privateRadarID,
                                name: L10n.string("ui.home.action.private_radar")
                            )
                        )
                    )
                } label: {
                    Label(L10n.string("ui.home.action.private_radar"), systemImage: "dot.radiowaves.left.and.right")
                }

                Divider()

                Button {
                    controller?.onStartHeartMode?()
                } label: {
                    Label(L10n.string("ui.home.action.heart_mode"), systemImage: "heart.fill")
                }
                .disabled(!library.isLoggedIn || !library.canStartHeartMode || player.isListenTogetherSessionActive)

                Button {
                    controller?.onStartPrivateRoaming?()
                } label: {
                    Label(L10n.string("ui.home.action.private_roaming"), systemImage: "figure.walk.motion")
                }
                .disabled(!library.isLoggedIn || player.isListenTogetherSessionActive)
            } label: {
                Label(L10n.string("ui.menu.navigation.quick_discover"), systemImage: "sparkles")
            }
            .disabled(!isReady)

            Divider()

            Button {
                controller?.onOpenSongRecognition?()
            } label: {
                Label(L10n.string("ui.recognition.title"), systemImage: "waveform")
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(!isReady)

            Button {
                controller?.onOpenPrivateMessages?()
            } label: {
                Label(L10n.string("ui.messages.private.title"), systemImage: "bubble.left.and.bubble.right")
            }
            .keyboardShortcut("m", modifiers: [.command, .shift])
            .disabled(!isReady || !library.isLoggedIn)

            Divider()

            Button {
                controller?.onNavigateBack?()
            } label: {
                Label(L10n.string("ui.menu.navigation.back"), systemImage: "chevron.left")
            }
            .keyboardShortcut("[", modifiers: .command)
            .disabled(!isReady || controller?.isNowPlayingPresented == true || controller?.canNavigateBack != true)

            Button {
                controller?.onPopToRoot?()
            } label: {
                Label(L10n.string("ui.menu.navigation.pop_to_root"), systemImage: "arrow.uturn.left")
            }
            .disabled(!isReady || controller?.isNowPlayingPresented == true || controller?.canNavigateBack != true)
        }
    }
}
