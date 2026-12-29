import Foundation
import Observation

@MainActor
@Observable
final class LyricsStore {
    private(set) var songID: Int?
    private(set) var lyrics: [LyricLine] = []
    private(set) var plainText: String?
    private(set) var source: LyricSource?
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var preloadedRevision = 0

    private struct PreloadedLyrics {
        let cacheTag: String
        let resolved: ResolvedLyrics
        let isComplete: Bool
    }

    @ObservationIgnored
    private let service: LyricsService

    @ObservationIgnored
    private var loadGeneration = 0

    @ObservationIgnored
    private var preloaded: [Int: PreloadedLyrics] = [:]

    @ObservationIgnored
    private var preloadOrder: [Int] = []

    @ObservationIgnored
    private var preloadTask: Task<Void, Never>?

    @ObservationIgnored
    private var preloadingKey: String?

    init(service: LyricsService) {
        self.service = service
    }

    func preload(for song: Song?, cacheTag: String = "") {
        guard let song, !song.isPodcastProgram else { return }
        if let existing = preloaded[song.id], existing.cacheTag == cacheTag, existing.isComplete {
            return
        }
        let key = "\(song.id):\(cacheTag)"
        if preloadingKey == key, preloadTask != nil {
            return
        }

        preloadTask?.cancel()
        preloadingKey = key

        #if DEBUG && targetEnvironment(simulator)
        if MeloXDesignPreview.isEnabled {
            preloadingKey = nil
            preloadTask = nil
            return
        }
        #endif

        let artworkURL = song.album?.artworkURL
        preloadTask = Task { @MainActor [weak self, service] in
            async let warmPalette: Void = {
                if let artworkURL {
                    _ = await ArtworkAccentColorProvider.shared.detailAssets(
                        for: artworkURL,
                        fallbackPrefersDarkAppearance: true
                    )
                }
            }()

            do {
                let resolved = try await service.load(
                    for: LyricsSongMetadata(song: song)
                ) { [weak self] update in
                    guard let self, !Task.isCancelled else { return }
                    self.storePreloaded(
                        songID: song.id,
                        cacheTag: cacheTag,
                        resolved: update,
                        isComplete: false
                    )
                }
                await warmPalette
                guard let self, !Task.isCancelled else { return }
                self.storePreloaded(
                    songID: song.id,
                    cacheTag: cacheTag,
                    resolved: resolved,
                    isComplete: true
                )
            } catch {
                await warmPalette
            }

            guard let self, self.preloadingKey == key else { return }
            self.preloadingKey = nil
            self.preloadTask = nil
        }
    }

    func load(for song: Song?, cacheTag: String = "") async {
        loadGeneration += 1
        let generation = loadGeneration

        guard let song else {
            songID = nil
            lyrics = []
            plainText = nil
            source = nil
            errorMessage = nil
            isLoading = false
            return
        }

        #if DEBUG && targetEnvironment(simulator)
        if MeloXDesignPreview.isEnabled {
            songID = song.id
            lyrics = MeloXDesignPreview.lyricLines
            plainText = nil
            source = nil
            errorMessage = nil
            isLoading = false
            return
        }
        #endif

        if let cached = preloaded[song.id], cached.cacheTag == cacheTag {
            songID = song.id
            lyrics = cached.resolved.lines
            plainText = cached.resolved.plainText
            source = cached.resolved.source
            errorMessage = cached.isComplete && cached.resolved.lines.isEmpty && cached.resolved.plainText == nil
                ? L10n.string("ui.error.lyrics.unavailable")
                : nil
            isLoading = !cached.isComplete && cached.resolved.lines.isEmpty && cached.resolved.plainText == nil
            if cached.isComplete {
                return
            }
        } else {
            songID = song.id
            lyrics = []
            plainText = nil
            source = nil
            errorMessage = nil
            isLoading = true
        }

        do {
            let loaded = try await service.load(
                for: LyricsSongMetadata(song: song)
            ) { [weak self] update in
                guard let self, generation == self.loadGeneration else {
                    return
                }
                self.lyrics = update.lines
                self.plainText = update.plainText
                self.source = update.source
                self.errorMessage = nil
                self.isLoading = false
            }
            try Task.checkCancellation()
            guard generation == loadGeneration else { return }

            storePreloaded(songID: song.id, cacheTag: cacheTag, resolved: loaded, isComplete: true)
            lyrics = loaded.lines
            plainText = loaded.plainText
            source = loaded.source
            errorMessage = loaded.lines.isEmpty && loaded.plainText == nil
                ? L10n.string("ui.error.lyrics.unavailable")
                : nil
            isLoading = false
        } catch is CancellationError {
            return
        } catch {
            guard generation == loadGeneration else { return }
            if lyrics.isEmpty && plainText == nil {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }

    private func storePreloaded(
        songID: Int,
        cacheTag: String,
        resolved: ResolvedLyrics,
        isComplete: Bool
    ) {
        preloaded[songID] = PreloadedLyrics(
            cacheTag: cacheTag,
            resolved: resolved,
            isComplete: isComplete
        )
        preloadOrder.removeAll { $0 == songID }
        preloadOrder.append(songID)
        while preloadOrder.count > 4 {
            let evicted = preloadOrder.removeFirst()
            preloaded.removeValue(forKey: evicted)
        }
        preloadedRevision &+= 1
    }

    func preloadedLyrics(for songID: Int) -> [LyricLine]? {
        _ = preloadedRevision
        return preloaded[songID]?.resolved.lines
    }

    #if DEBUG
    func loadDesignPreviewLyrics(for song: Song?) {
        loadGeneration += 1
        songID = song?.id
        lyrics = song == nil ? [] : MeloXDesignPreview.lyricLines
        plainText = nil
        source = nil
        errorMessage = nil
        isLoading = false
    }
    #endif

    func fetch(for song: Song) async throws -> [LyricLine] {
        let resolved = try await service.load(
            for: LyricsSongMetadata(song: song),
            onUpdate: { _ in }
        )
        return resolved.lines
    }
}
