import AVFoundation
import AVKit
import CoreMedia
import Observation
import UIKit

@MainActor
@Observable
final class FloatingLyricsController: NSObject {
    private(set) var isSupported: Bool
    private(set) var isPossible = false
    private(set) var isActive = false
    private(set) var restorationRequestID = 0
    private(set) var errorMessage: String?

    @ObservationIgnored
    private let player: PlayerStore

    @ObservationIgnored
    private let settings: AppSettings

    @ObservationIgnored
    private let lyricsStore: LyricsStore

    @ObservationIgnored
    private let displayLayer = AVSampleBufferDisplayLayer()

    @ObservationIgnored
    private let frameRenderer: FloatingLyricsFrameRenderer

    @ObservationIgnored
    private let artworkLoader = FloatingLyricsArtworkLoader()

    @ObservationIgnored
    private let upcomingArtworkLoader = FloatingLyricsArtworkLoader()

    @ObservationIgnored
    private var pictureInPictureController: AVPictureInPictureController?

    @ObservationIgnored
    private var playbackTimebase: CMTimebase?

    @ObservationIgnored
    private weak var sourceHostLayer: CALayer?

    @ObservationIgnored
    private var lastPresentation: FloatingLyricsPresentation?

    @ObservationIgnored
    private var lastFullScreenSignature: String?

    @ObservationIgnored
    private var lastPlaybackState: PlaybackState?

    @ObservationIgnored
    private var lastDisplayStyle: FloatingLyricsDisplayStyle?

    @ObservationIgnored
    private var lastArtworkRefreshKey: ArtworkRefreshKey?

    @ObservationIgnored
    private var lastEnqueuedPTS: CMTime = .invalid

    @ObservationIgnored
    private var cachedDocumentKey: CachedDocumentKey?

    @ObservationIgnored
    private var cachedDocument: FoliaLyricDocument = .empty()

    @ObservationIgnored
    private var cachedUpcomingKey: CachedDocumentKey?

    @ObservationIgnored
    private var cachedUpcomingDocument: FoliaLyricDocument?

    @ObservationIgnored
    private var cachedThemeURL: URL?

    @ObservationIgnored
    private var cachedDetailAssets: ArtworkDetailAssets?

    @ObservationIgnored
    private var themeLoadTask: Task<Void, Never>?

    @ObservationIgnored
    private var cachedUpcomingThemeURL: URL?

    @ObservationIgnored
    private var cachedUpcomingDetailAssets: ArtworkDetailAssets?

    @ObservationIgnored
    private var upcomingThemeLoadTask: Task<Void, Never>?

    @ObservationIgnored
    private let visualClockOrigin = Date()

    @ObservationIgnored
    private var restorationCompletion: ((Bool) -> Void)?

    @ObservationIgnored
    private var pictureInPictureStartTask: Task<Void, Never>?

    private struct CachedDocumentKey: Equatable {
        let songID: Int
        let lineCount: Int
        let firstText: String
        let lastText: String
        let durationBucket: Int
    }

    private struct ArtworkRefreshKey: Equatable {
        let songID: Int?
        let artworkURL: URL?
        let upcomingSongID: Int?
        let upcomingArtworkURL: URL?
        let displayStyle: FloatingLyricsDisplayStyle
        let isActive: Bool
    }

    var preferredSourceSize: CGSize {
        switch settings.floatingLyrics.displayStyle {
        case .classic:
            FloatingLyricsPictureInPictureSource.classicSourceSize
        case .fullScreenLyrics:
            FloatingLyricsPictureInPictureSource.fullScreenSourceSize
        }
    }

    init(
        player: PlayerStore,
        settings: AppSettings,
        lyricsStore: LyricsStore
    ) {
        self.player = player
        self.settings = settings
        self.lyricsStore = lyricsStore
        frameRenderer = FloatingLyricsFrameRenderer(
            player: player,
            settings: settings
        )
        isSupported = AVPictureInPictureController
            .isPictureInPictureSupported()
        super.init()

        displayLayer.videoGravity = .resizeAspect
        displayLayer.isOpaque = false
        displayLayer.backgroundColor = UIColor.clear.cgColor
        configurePlaybackTimebase()

        guard isSupported else { return }

        let contentSource = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: displayLayer,
            playbackDelegate: self
        )
        let controller = AVPictureInPictureController(
            contentSource: contentSource
        )
        controller.delegate = self
        controller.requiresLinearPlayback = false
        pictureInPictureController = controller
    }

    private var targetActiveFPS: Int {
        if ProcessInfo.processInfo.isLowPowerModeEnabled {
            return 30
        }
        let thermalState = ProcessInfo.processInfo.thermalState
        if thermalState == .serious || thermalState == .critical {
            return 30
        }
        return min(max(settings.lyricsRefreshRate.rawValue, 30), 60)
    }

    func monitor() async {
        refreshArtworkIfNeeded(force: true)
        synchronizePlaybackState(force: true)
        refreshFrame(force: true)

        var nextFrameDeadline: ContinuousClock.Instant?

        while !Task.isCancelled {
            let pictureInPicturePossible = pictureInPictureController?
                .isPictureInPicturePossible ?? false
            if isPossible != pictureInPicturePossible {
                isPossible = pictureInPicturePossible
            }
            refreshArtworkIfNeeded()
            synchronizePlaybackState()
            if isActive || !displayLayer.isReadyForDisplay || settings.floatingLyrics.displayStyle != lastDisplayStyle {
                refreshFrame()
            }

            if isActive, player.isPlaying {
                let step: Duration = targetActiveFPS >= 60
                    ? .microseconds(16_667)
                    : .microseconds(33_333)
                let now = ContinuousClock.now
                let deadline: ContinuousClock.Instant
                if let previous = nextFrameDeadline, now <= previous.advanced(by: step * 2) {
                    deadline = previous.advanced(by: step)
                } else {
                    deadline = now.advanced(by: step)
                }
                nextFrameDeadline = deadline

                let remaining = now.duration(to: deadline)
                let sleepDuration = remaining > .milliseconds(2) ? remaining : .milliseconds(2)
                do {
                    try await Task.sleep(for: sleepDuration, tolerance: .milliseconds(1))
                } catch {
                    return
                }
            } else {
                nextFrameDeadline = nil
                let sleepDuration: Duration = isActive ? .milliseconds(250) : .milliseconds(800)
                do {
                    try await Task.sleep(for: sleepDuration)
                } catch {
                    return
                }
            }
        }
    }

    func toggle() {
        if let pictureInPictureController, pictureInPictureController.isPictureInPictureActive {
            stop()
            return
        }
        start(with: settings.floatingLyrics.displayStyle)
    }

    func start(with style: FloatingLyricsDisplayStyle) {
        guard let pictureInPictureController else {
            errorMessage = L10n.string("ui.floating_lyrics.error.unsupported")
            return
        }

        let styleChanged = settings.floatingLyrics.displayStyle != style
        if styleChanged {
            settings.floatingLyrics.displayStyle = style
            resetSampleBufferRenderer()
            lastDisplayStyle = style
        }

        guard player.currentSong != nil else {
            errorMessage = L10n.string("ui.floating_lyrics.error.song_required")
            return
        }

        refreshArtworkIfNeeded(force: styleChanged)
        synchronizePlaybackState(force: styleChanged)
        refreshFrame(force: true)

        if pictureInPictureController.isPictureInPictureActive {
            errorMessage = nil
            return
        }

        isPossible = pictureInPictureController
            .isPictureInPicturePossible

        guard isPossible else {
            errorMessage = L10n.string("ui.floating_lyrics.error.unavailable")
            return
        }

        startPictureInPictureWhenReady(
            using: pictureInPictureController
        )
    }

    func stop() {
        pictureInPictureStartTask?.cancel()
        pictureInPictureStartTask = nil
        pictureInPictureController?.stopPictureInPicture()
    }

    func attachDisplayLayer(to hostLayer: CALayer, bounds: CGRect) {
        if displayLayer.superlayer !== hostLayer {
            displayLayer.removeFromSuperlayer()
            hostLayer.addSublayer(displayLayer)
        }
        sourceHostLayer = hostLayer
        displayLayer.contentsScale = hostLayer.contentsScale
        updateDisplayLayerFrame(bounds)
        refreshArtworkIfNeeded()
        synchronizePlaybackState(force: true)
        refreshFrame(force: true)
    }

    func updateDisplayLayerFrame(_ bounds: CGRect) {
        guard bounds.width > 0, bounds.height > 0 else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        displayLayer.frame = bounds
        CATransaction.commit()
    }

    func detachDisplayLayer(from hostLayer: CALayer) {
        guard sourceHostLayer === hostLayer else { return }
        pictureInPictureStartTask?.cancel()
        pictureInPictureStartTask = nil
        displayLayer.removeFromSuperlayer()
        sourceHostLayer = nil
        isPossible = false
    }

    func completeRestoration(success: Bool) {
        restorationCompletion?(success)
        restorationCompletion = nil
    }

    func dismissError() {
        errorMessage = nil
    }

    private func configurePlaybackTimebase() {
        var timebase: CMTimebase?
        let status = CMTimebaseCreateWithSourceClock(
            allocator: kCFAllocatorDefault,
            sourceClock: CMClockGetHostTimeClock(),
            timebaseOut: &timebase
        )
        guard status == noErr, let timebase else { return }

        playbackTimebase = timebase
        displayLayer.controlTimebase = timebase
        CMTimebaseSetTime(timebase, time: .zero)
        CMTimebaseSetRate(timebase, rate: 0)
    }

    private func synchronizePlaybackState(force: Bool = false) {
        let state = PlaybackState(
            songID: player.currentSong?.id,
            isPlaying: player.isPlaying,
            duration: player.duration,
            seekRevision: player.seekRevision
        )
        let stateChanged = state != lastPlaybackState
        guard force || stateChanged else { return }

        let timelineChanged = lastPlaybackState.map {
            $0.songID != state.songID
                || $0.isPlaying != state.isPlaying
                || $0.seekRevision != state.seekRevision
        } ?? true
        if timelineChanged {
            resetSampleBufferRenderer()
        }

        if let playbackTimebase {
            let currentTime = CMTime(
                seconds: player.estimatedProgress(),
                preferredTimescale: 600
            )
            CMTimebaseSetRate(playbackTimebase, rate: 0)
            CMTimebaseSetTime(playbackTimebase, time: currentTime)
            CMTimebaseSetRate(
                playbackTimebase,
                rate: player.isPlaying ? 1 : 0
            )
        }

        lastPlaybackState = state
        pictureInPictureController?.invalidatePlaybackState()
    }

    private func refreshFrame(force: Bool = false) {
        let style = settings.floatingLyrics.displayStyle
        if lastDisplayStyle != style {
            resetSampleBufferRenderer()
            lastDisplayStyle = style
        }

        let fps = CMTimeScale(targetActiveFPS)
        let frameDuration = CMTime(value: 1, timescale: fps)
        let leadTime = CMTime(value: 1, timescale: fps)

        let currentTime = playbackTimebase.map {
            CMTimebaseGetTime($0)
        } ?? CMClockGetTime(CMClockGetHostTimeClock())
        var presentationTime = player.isPlaying
            ? CMTimeAdd(currentTime, leadTime)
            : currentTime
        if player.isPlaying,
           lastEnqueuedPTS.isValid,
           CMTimeCompare(presentationTime, lastEnqueuedPTS) <= 0 {
            presentationTime = CMTimeAdd(lastEnqueuedPTS, CMTime(value: 1, timescale: 600))
        }

        switch style {
        case .classic:
            let presentation = makePresentation()
            guard force || presentation != lastPresentation else { return }

            let sampleBufferRenderer = prepareSampleBufferRenderer()
            guard sampleBufferRenderer.isReadyForMoreMediaData else { return }
            guard let sampleBuffer = frameRenderer.makeSampleBuffer(
                presentation: presentation,
                artworkImage: artworkLoader.image,
                blurredArtworkImage: artworkLoader.blurredImage,
                presentationTime: presentationTime,
                frameDuration: frameDuration
            ) else {
                return
            }
            sampleBufferRenderer.enqueue(sampleBuffer)
            lastEnqueuedPTS = presentationTime
            lastPresentation = presentation
            lastFullScreenSignature = nil

        case .fullScreenLyrics:
            let snapshot = makeFullScreenSnapshot()
            let signature = snapshot.renderSignature
            guard force || signature != lastFullScreenSignature else { return }

            let sampleBufferRenderer = prepareSampleBufferRenderer()
            guard sampleBufferRenderer.isReadyForMoreMediaData else { return }
            guard let sampleBuffer = frameRenderer.makeFullScreenSampleBuffer(
                snapshot: snapshot,
                presentationTime: presentationTime,
                frameDuration: frameDuration
            ) else {
                return
            }
            sampleBufferRenderer.enqueue(sampleBuffer)
            lastEnqueuedPTS = presentationTime
            lastFullScreenSignature = signature
            lastPresentation = nil
        }
    }

    private func startPictureInPictureWhenReady(
        using controller: AVPictureInPictureController
    ) {
        pictureInPictureStartTask?.cancel()
        pictureInPictureStartTask = Task { @MainActor [weak self] in
            guard let self else { return }

            for _ in 0..<16 {
                guard !Task.isCancelled else { return }

                self.refreshFrame(force: true)
                if self.displayLayer.isReadyForDisplay,
                   controller.isPictureInPicturePossible {
                    self.pictureInPictureStartTask = nil
                    self.errorMessage = nil
                    controller.startPictureInPicture()
                    return
                }

                do {
                    try await Task.sleep(for: .milliseconds(50))
                } catch {
                    return
                }
            }

            self.pictureInPictureStartTask = nil
            self.errorMessage = self.displayLayer
                .sampleBufferRenderer
                .error?
                .localizedDescription
                ?? L10n.string("ui.floating_lyrics.error.not_ready")
        }
    }

    private func prepareSampleBufferRenderer()
        -> AVSampleBufferVideoRenderer {
        let renderer = displayLayer.sampleBufferRenderer
        if renderer.status == .failed
            || renderer.requiresFlushToResumeDecoding {
            renderer.flush()
            lastPresentation = nil
            lastFullScreenSignature = nil
            lastEnqueuedPTS = .invalid
        }
        return renderer
    }

    private func resetSampleBufferRenderer() {
        displayLayer.sampleBufferRenderer.flush()
        lastPresentation = nil
        lastFullScreenSignature = nil
        lastEnqueuedPTS = .invalid
    }

    private func refreshArtworkIfNeeded(force: Bool = false) {
        let song = player.currentSong
        let currentURL = song?.album?.artworkURL
        let upcomingSong = resolveUpcomingSong(currentSong: song)
        let upcomingURL = upcomingSong?.album?.artworkURL
        let key = ArtworkRefreshKey(
            songID: song?.id,
            artworkURL: currentURL,
            upcomingSongID: upcomingSong?.id,
            upcomingArtworkURL: upcomingURL,
            displayStyle: settings.floatingLyrics.displayStyle,
            isActive: isActive
        )
        guard force || key != lastArtworkRefreshKey else {
            return
        }
        lastArtworkRefreshKey = key

        artworkLoader.loadIfNeeded(
            songID: song?.id,
            url: currentURL
        ) { [weak self] in
            self?.refreshFrame(force: true)
        }

        let needsFullScreenAssets = isActive || settings.floatingLyrics.displayStyle == .fullScreenLyrics
        guard needsFullScreenAssets else {
            return
        }

        if cachedThemeURL != currentURL {
            cachedThemeURL = currentURL
            cachedDetailAssets = ArtworkAccentColorProvider.cachedDetailAssets(for: currentURL)
            themeLoadTask?.cancel()
            themeLoadTask = nil
            if currentURL != nil, cachedDetailAssets == nil {
                themeLoadTask = Task { [weak self] in
                    await self?.loadThemeAssets()
                }
            }
        }

        upcomingArtworkLoader.loadIfNeeded(
            songID: upcomingSong?.id,
            url: upcomingURL
        ) { [weak self] in
            guard let self, self.isActive else { return }
            self.refreshFrame(force: true)
        }

        if cachedUpcomingThemeURL != upcomingURL {
            cachedUpcomingThemeURL = upcomingURL
            cachedUpcomingDetailAssets = ArtworkAccentColorProvider.cachedDetailAssets(for: upcomingURL)
            upcomingThemeLoadTask?.cancel()
            upcomingThemeLoadTask = nil
            if upcomingURL != nil, cachedUpcomingDetailAssets == nil {
                upcomingThemeLoadTask = Task { [weak self] in
                    await self?.loadUpcomingThemeAssets()
                }
            }
        }
    }

    private func loadThemeAssets() async {
        guard let url = cachedThemeURL else { return }
        let box = await ArtworkAccentColorProvider.shared.detailAssetsBox(
            for: url,
            fallbackPrefersDarkAppearance: true
        )
        guard !Task.isCancelled, cachedThemeURL == url else { return }
        cachedDetailAssets = box.assets
        if isActive || settings.floatingLyrics.displayStyle == .fullScreenLyrics {
            refreshFrame(force: true)
        }
    }

    private func loadUpcomingThemeAssets() async {
        guard let url = cachedUpcomingThemeURL else { return }
        let box = await ArtworkAccentColorProvider.shared.detailAssetsBox(
            for: url,
            fallbackPrefersDarkAppearance: true
        )
        guard !Task.isCancelled, cachedUpcomingThemeURL == url else { return }
        cachedUpcomingDetailAssets = box.assets
    }

    private func resolveUpcomingSong(currentSong: Song?) -> Song? {
        let candidate: Song? = {
            if let incoming = player.autoMixIncomingSong, incoming.id != currentSong?.id {
                return incoming
            }
            return player.nextUpcomingSong
        }()
        guard let nextSong = candidate,
              !nextSong.isPodcastProgram,
              nextSong.id != currentSong?.id else {
            return nil
        }
        return nextSong
    }

    private func resolvedDocument(for song: Song, lines: [LyricLine], duration: TimeInterval) -> FoliaLyricDocument {
        let key = CachedDocumentKey(
            songID: song.id,
            lineCount: lines.count,
            firstText: lines.first?.text ?? "",
            lastText: lines.last?.text ?? "",
            durationBucket: Int(duration.rounded())
        )
        if cachedDocumentKey == key {
            return cachedDocument
        }
        let doc = FoliaLyricDocument(
            songID: song.id,
            songTitle: song.name,
            artistName: song.artistText,
            lines: lines,
            duration: duration
        )
        cachedDocumentKey = key
        cachedDocument = doc
        return doc
    }

    private func resolvedUpcomingDocument(for song: Song, lines: [LyricLine], duration: TimeInterval) -> FoliaLyricDocument {
        let key = CachedDocumentKey(
            songID: song.id,
            lineCount: lines.count,
            firstText: lines.first?.text ?? "",
            lastText: lines.last?.text ?? "",
            durationBucket: Int(duration.rounded())
        )
        if cachedUpcomingKey == key, let cachedUpcomingDocument {
            return cachedUpcomingDocument
        }
        let doc = FoliaLyricDocument(
            songID: song.id,
            songTitle: song.name,
            artistName: song.artistText,
            lines: lines,
            duration: duration
        )
        cachedUpcomingKey = key
        cachedUpcomingDocument = doc
        return doc
    }

    private func makeFullScreenSnapshot() -> FloatingLyricsFullScreenSnapshot {
        let visualTime = Date().timeIntervalSince(visualClockOrigin)
        let foliaCfg = FoliaPiPConfig(from: settings.foliaLyrics)
        let palette = cachedDetailAssets.map(FoliaThemePalette.extract(from:)) ?? .fallback

        guard let song = player.currentSong else {
            let skylineCfg = SkylinePiPConfig(settings: settings, hasSyllableSyncedLyrics: false)
            return FloatingLyricsFullScreenSnapshot(
                fullScreenStyle: settings.fullScreenLyricsStyle,
                document: .empty(),
                upcomingChapter: nil,
                songTitle: "",
                artistName: "",
                artworkURL: nil,
                playbackTime: 0,
                visualTime: visualTime,
                palette: .fallback,
                blurredCoverImage: nil,
                crispCoverImage: nil,
                audio: .zero,
                foliaSettings: foliaCfg,
                skylineLines: [],
                skylineActiveIndex: nil,
                skylineAccentRGB: ArtworkAccentColorProvider.fallback,
                skylineSettings: skylineCfg,
                isPlaying: false,
                reduceMotion: UIAccessibility.isReduceMotionEnabled,
                unavailableMessage: L10n.string("ui.floating_lyrics.play_to_show")
            )
        }

        let lines = lyricsStore.songID == song.id
            ? lyricsStore.lyrics
            : (lyricsStore.preloadedLyrics(for: song.id) ?? [])
        let advanceTime = settings.effectiveLyricsAdvanceTime(for: lines)
        let rawPlayback = player.estimatedProgress()
        let playbackTime = max(0, rawPlayback + advanceTime)
        let duration = max(player.duration, TimeInterval(song.durationMS) / 1_000, 1)
        let doc = resolvedDocument(for: song, lines: lines, duration: duration)

        var upcomingChapter: FoliaUpcomingChapter?
        if foliaCfg.mode.supportsContinuousTrackStream,
           let nextSong = resolveUpcomingSong(currentSong: song) {
            let nextLines = lyricsStore.preloadedLyrics(for: nextSong.id) ?? []
            let nextDuration = max(TimeInterval(nextSong.durationMS) / 1_000, 1)
            let nextDoc = resolvedUpcomingDocument(for: nextSong, lines: nextLines, duration: nextDuration)
            let isAutoMix = player.autoMixIncomingSong?.id == nextSong.id && player.autoMixTransitionProgress != nil
            let nextPalette = cachedUpcomingDetailAssets.map(FoliaThemePalette.extract(from:))
            upcomingChapter = FoliaUpcomingChapter(
                document: nextDoc,
                artworkURL: nextSong.album?.artworkURL,
                crispCoverImage: upcomingArtworkLoader.image,
                palette: nextPalette,
                lyricsAdvanceTime: settings.effectiveLyricsAdvanceTime(for: nextLines),
                autoMixProgress: isAutoMix ? player.autoMixTransitionProgress : nil,
                autoMixIncomingStartTime: isAutoMix ? player.autoMixIncomingStartTime : nil,
                autoMixDuration: isAutoMix ? player.autoMixTransitionDuration : nil
            )
        }

        let runtime = FoliaRuntimeState.resolve(document: doc, at: playbackTime)
        let spectrum = player.currentAudioSpectrum
        let beat = player.isPlaying ? (player.currentBeatTimeline?.vignettePulse(at: rawPlayback) ?? 0) : 0
        let audio = FoliaAudioEnergy.sample(
            playbackTime: rawPlayback,
            isPlaying: player.isPlaying,
            spectrumLow: player.isPlaying ? spectrum.low : 0,
            spectrumMid: player.isPlaying ? spectrum.mid : 0,
            spectrumHigh: player.isPlaying ? spectrum.high : 0,
            spectrumOverall: player.isPlaying ? spectrum.overall : 0,
            beatPulse: beat,
            activeLine: runtime.activeLine
        )

        let hasSyllable = lines.contains(where: \.isSyllableSynced)
        let position = LyricPlaybackTimeline.position(at: playbackTime, in: lines)
        let activeIdx = position.highlightedLyricID.flatMap { id in
            lines.firstIndex(where: { $0.id == id })
        }
        let skylineCfg = SkylinePiPConfig(settings: settings, hasSyllableSyncedLyrics: hasSyllable)
        let skylineAccent = cachedDetailAssets?.palette.accentRGB ?? ArtworkAccentColorProvider.fallback

        let unavailableMessage: String?
        if lines.isEmpty && lyricsStore.songID == song.id {
            unavailableMessage = lyricsStore.errorMessage
        } else {
            unavailableMessage = nil
        }

        return FloatingLyricsFullScreenSnapshot(
            fullScreenStyle: settings.fullScreenLyricsStyle,
            document: doc,
            upcomingChapter: upcomingChapter,
            songTitle: song.name,
            artistName: song.artistText,
            artworkURL: song.album?.artworkURL,
            playbackTime: playbackTime,
            visualTime: visualTime,
            palette: palette,
            blurredCoverImage: cachedDetailAssets?.blurredBackdropImage,
            crispCoverImage: artworkLoader.image,
            audio: audio,
            foliaSettings: foliaCfg,
            skylineLines: lines,
            skylineActiveIndex: activeIdx,
            skylineAccentRGB: skylineAccent,
            skylineSettings: skylineCfg,
            isPlaying: player.isPlaying,
            reduceMotion: UIAccessibility.isReduceMotionEnabled,
            unavailableMessage: unavailableMessage
        )
    }

    private func makePresentation() -> FloatingLyricsPresentation {
        guard let song = player.currentSong else {
            return FloatingLyricsPresentation(
                songID: nil,
                title: "MeloX",
                artist: L10n.string("ui.floating_lyrics.title"),
                currentLine: nil,
                upcomingLines: [],
                fallbackText: L10n.string("ui.floating_lyrics.play_to_show"),
                playbackTime: 0,
                isPlaying: false,
                usesPseudoTiming: false,
                showsTranslation: false,
                backgroundOpacity: settings.floatingLyrics.backgroundOpacity,
                fontScale: settings.floatingLyrics.fontScale
            )
        }

        let lyrics = lyricsStore.songID == song.id
            ? lyricsStore.lyrics
            : []
        let hasSyllableSyncedLyrics = lyrics.contains(
            where: \.isSyllableSynced
        )
        let playbackTime = player.estimatedProgress()
            + settings.effectiveLyricsAdvanceTime(
                hasSyllableSyncedLyrics:
                    hasSyllableSyncedLyrics
            )
        let position = LyricPlaybackTimeline.position(
            at: playbackTime,
            in: lyrics
        )
        let currentIndex = position.highlightedLyricID.flatMap { lyricID in
            lyrics.firstIndex(where: { $0.id == lyricID })
        }
        let currentLine = currentIndex.map { lyrics[$0] }
        let upcomingLines: [LyricLine]
        if settings.floatingLyrics.showsNextLine {
            let firstUpcomingIndex = currentIndex.map {
                lyrics.index(after: $0)
            } ?? lyrics.startIndex
            upcomingLines = firstUpcomingIndex < lyrics.endIndex
                ? Array(lyrics[firstUpcomingIndex...].prefix(2))
                : []
        } else {
            upcomingLines = []
        }

        let fallbackText: String
        if let currentLine {
            fallbackText = currentLine.text
        } else if lyricsStore.songID != song.id || lyricsStore.isLoading {
            fallbackText = L10n.string("ui.lyrics.loading_ellipsis")
        } else if lyricsStore.errorMessage != nil || lyrics.isEmpty {
            fallbackText = L10n.string("ui.lyrics.no_scrolling_lyrics")
        } else {
            fallbackText = "♪"
        }

        let usesPseudoTiming = settings.lyricsPseudoWordByWord
            && !hasSyllableSyncedLyrics
        return FloatingLyricsPresentation(
            songID: song.id,
            title: song.name,
            artist: song.artistText,
            currentLine: currentLine,
            upcomingLines: upcomingLines,
            fallbackText: fallbackText,
            playbackTime: playbackTime,
            isPlaying: player.isPlaying,
            usesPseudoTiming: usesPseudoTiming,
            showsTranslation: settings.lyricsTranslationEnabled
                && settings.floatingLyrics.showsTranslation,
            backgroundOpacity: settings.floatingLyrics.backgroundOpacity,
            fontScale: settings.floatingLyrics.fontScale
        )
    }
}

extension FloatingLyricsController: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerWillStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        synchronizePlaybackState(force: true)
        refreshFrame(force: true)
    }

    func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        pictureInPictureStartTask = nil
        isActive = true
        isPossible = true
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: any Error
    ) {
        pictureInPictureStartTask = nil
        isActive = false
        errorMessage = error.localizedDescription
    }

    func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        pictureInPictureStartTask = nil
        isActive = false
        isPossible = pictureInPictureController
            .isPictureInPicturePossible
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler
            completionHandler: @escaping (Bool) -> Void
    ) {
        restorationCompletion?(false)
        restorationCompletion = completionHandler
        restorationRequestID += 1
    }
}

extension FloatingLyricsController:
    AVPictureInPictureSampleBufferPlaybackDelegate {
    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        setPlaying playing: Bool
    ) {
        if player.isPlaying != playing {
            player.togglePlayback()
        }
        synchronizePlaybackState(force: true)
        refreshFrame(force: true)
    }

    func pictureInPictureControllerTimeRangeForPlayback(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> CMTimeRange {
        guard let song = player.currentSong else { return .invalid }

        let songDuration = TimeInterval(song.durationMS) / 1_000
        let duration = max(player.duration, songDuration, 1) + 1
        return CMTimeRange(
            start: .zero,
            duration: CMTime(seconds: duration, preferredTimescale: 600)
        )
    }

    func pictureInPictureControllerIsPlaybackPaused(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> Bool {
        !player.isPlaying
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {
        refreshFrame(force: true)
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping () -> Void
    ) {
        let targetTime = player.estimatedProgress()
            + skipInterval.seconds
        player.seek(to: targetTime)
        synchronizePlaybackState(force: true)
        refreshFrame(force: true)
        completionHandler()
    }

    func pictureInPictureControllerShouldProhibitBackgroundAudioPlayback(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> Bool {
        false
    }
}

private struct PlaybackState: Equatable {
    let songID: Int?
    let isPlaying: Bool
    let duration: TimeInterval
    let seekRevision: Int
}
