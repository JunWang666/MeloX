import SwiftUI

struct NowPlayingQueuePage: View {
    @Environment(PlayerStore.self) private var player

    let song: Song
    let presentation: NowPlayingLyricsPresentation
    let artworkNamespace: Namespace.ID
    let isActive: Bool
    let usesArtworkTransition: Bool
    let showsSongHeader: Bool
    let isCompactCard: Bool
    let onSongHeaderHiddenChange: (Bool) -> Void
    let onSongHeaderOffsetChange: (CGFloat) -> Void

    @State private var songHeaderHeight = NowPlayingSongHeader.referenceHeight
    @State private var roamingError: String?
    @State private var scrollOffset: CGFloat = 0
    @State private var isSongHeaderHidden = false
    @State private var isSongHeaderAtRest = true

    private let continueHeaderID = "queue-continue-playing-header"

    init(
        song: Song,
        presentation: NowPlayingLyricsPresentation,
        artworkNamespace: Namespace.ID,
        isActive: Bool = true,
        usesArtworkTransition: Bool = true,
        showsSongHeader: Bool = true,
        isCompactCard: Bool = false,
        onSongHeaderHiddenChange:
            @escaping (Bool) -> Void = { _ in },
        onSongHeaderOffsetChange:
            @escaping (CGFloat) -> Void = { _ in }
    ) {
        self.song = song
        self.presentation = presentation
        self.artworkNamespace = artworkNamespace
        self.isActive = isActive
        self.usesArtworkTransition = usesArtworkTransition
        self.showsSongHeader = showsSongHeader
        self.isCompactCard = isCompactCard
        self.onSongHeaderHiddenChange = onSongHeaderHiddenChange
        self.onSongHeaderOffsetChange = onSongHeaderOffsetChange
    }

    var body: some View {
        Group {
            if presentation == .portrait {
                portraitBody
            } else {
                standardBody
            }
        }
        .onAppear {
            if presentation == .portrait {
                scrollOffset = 0
                isSongHeaderHidden = false
                isSongHeaderAtRest = true
                onSongHeaderHiddenChange(false)
                onSongHeaderOffsetChange(0)
            }
        }
    }

    private var standardBody: some View {
        VStack(spacing: 0) {
            NowPlayingQueueModeControls(isCompactCard: isCompactCard)
                .padding(.vertical, isCompactCard ? 6 : 8)
                .frame(height: isCompactCard ? 44 : 60)

            ScrollViewReader { proxy in
                List {
                    historySection
                    continueSection
                }
                .listStyle(.plain)
                .listSectionSpacing(0)
                .scrollContentBackground(.hidden)
                .scrollIndicators(isCompactCard ? .hidden : .visible)
                .contentMargins(.top, 0, for: .scrollContent)
                .environment(\.defaultMinListRowHeight, 1)
                .environment(\.defaultMinListHeaderHeight, 0)
                .environment(\.editMode, .constant(.active))
                .task(id: scrollToContinueID) {
                    guard isActive, !historyEntries.isEmpty else { return }
                    await Task.yield()
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        proxy.scrollTo(continueHeaderID, anchor: .top)
                    }
                }
            }
            .padding(.bottom, bottomContentInset)
        }
    }

    private var portraitBody: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                List {
                    historySection
                    continueSection
                }
                .coordinateSpace(name: "portraitQueueList")
                .listStyle(.plain)
                .listSectionSpacing(0)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.visible)
                .contentMargins(.top, reservedSongHeaderHeight + 60, for: .scrollContent)
                // The mask also clips the system indicator. Start its track at
                // the visible queue edge without changing the content offset.
                .contentMargins(.top, visibleQueueTopInset, for: .scrollIndicators)
                .environment(\.defaultMinListRowHeight, 1)
                .environment(\.defaultMinListHeaderHeight, 0)
                .environment(\.editMode, .constant(.active))
                .mask {
                    Rectangle()
                        .padding(.top, visibleQueueTopInset)
                }
                .overlay(alignment: .top) {
                    NowPlayingQueueModeControls()
                        .padding(.vertical, 8)
                        .frame(height: 60)
                        .offset(y: modeControlsOffset)
                }
                .overlay(alignment: .top) {
                    if showsSongHeader {
                        NowPlayingSongHeader(
                            song: song,
                            artworkNamespace: artworkNamespace,
                            usesReferenceLayout: true,
                            usesArtworkTransition: usesArtworkTransition && isSongHeaderAtRest
                        )
                        .onGeometryChange(for: CGFloat.self) { geometry in
                            geometry.size.height
                        } action: { newHeight in
                            if newHeight > 0 {
                                songHeaderHeight = newHeight
                            }
                        }
                        .offset(y: -scrollOffset)
                        .clipped()
                    }
                }
                .task(id: scrollToContinueID) {
                    guard isActive, !historyEntries.isEmpty else { return }
                    await Task.yield()
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        proxy.scrollTo(continueHeaderID, anchor: .top)
                    }
                }
            }
            .padding(.bottom, bottomContentInset)
        }
    }

    @ViewBuilder
    private var historySection: some View {
        if !historyEntries.isEmpty {
            Section {
                HStack {
                    Text("ui.common.history")
                        .font(isCompactCard ? .subheadline.bold() : .headline.bold())
                        .foregroundStyle(.white.opacity(0.82))
                    Spacer()
                    Button("ui.common.clear") {
                        withAnimation(.smooth(duration: 0.25)) {
                            player.clearPlaybackHistory()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(isCompactCard ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                    .foregroundStyle(.pink)
                    .disabled(player.isListenTogetherSessionActive)
                }
                .padding(.top, isCompactCard ? 6 : 10)
                .padding(.bottom, isCompactCard ? 4 : 6)
                .listRowInsets(.init())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

                ForEach(historyEntries) { entry in
                    NowPlayingQueueRow(entry: entry, isHistory: true, isCompactCard: isCompactCard)
                        .moveDisabled(true)
                        .deleteDisabled(true)
                }
            }
        }
    }

    private var continueSection: some View {
        Section {
            continueHeader
                .id(continueHeaderID)

            if upcomingEntries.isEmpty {
                ContentUnavailableView(
                    "ui.player.no_up_next",
                    systemImage: "list.bullet"
                )
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .listRowInsets(
                    .init(
                        top: 24,
                        leading: 0,
                        bottom: 24,
                        trailing: 0
                    )
                )
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            } else {
                ForEach(upcomingEntries) { entry in
                    NowPlayingQueueRow(entry: entry, isCompactCard: isCompactCard)
                }
                .onMove(perform: moveQueueItems)
            }
            if player.isPrivateRoaming {
                if let roamingError {
                    Button { Task { await loadMoreRadio() } } label: {
                        Label(roamingError, systemImage: "arrow.clockwise")
                    }
                } else {
                    ProgressView().task(id: player.queue.last?.id) { await loadMoreRadio() }
                }
            }
        }
    }

    @ViewBuilder
    private var continueHeader: some View {
        let header = Text("ui.player.continue_playing")
            .font(isCompactCard ? .subheadline.bold() : .title2.bold())
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, isCompactCard ? 8 : 14)
            .padding(.bottom, isCompactCard ? 6 : 10)
            .listRowInsets(.init())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)

        if presentation == .portrait {
            header
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .named("portraitQueueList")).minY
                } action: { minY in
                    let offset = min(
                        max((reservedSongHeaderHeight + 60) - minY, 0),
                        reservedSongHeaderHeight
                    )
                    updateSongHeaderState(for: offset)
                }
        } else {
            header
        }
    }

    private func loadMoreRadio() async {
        do {
            try await player.loadRoamingPage()
            roamingError = nil
        } catch is CancellationError {
        } catch { roamingError = error.localizedDescription }
    }

    private var scrollToContinueID: String {
        "\(presentation)-\(isActive)-\(song.id)-\(player.currentIndex)-\(historyEntries.isEmpty)"
    }

    private var historyEntries: [UpcomingQueueEntry] {
        var occurrences: [Int: Int] = [:]
        return player.playedQueueIndices.compactMap { index in
            guard player.queue.indices.contains(index) else {
                return nil
            }
            let song = player.queue[index]
            let occurrence = occurrences[song.id, default: 0]
            occurrences[song.id] = occurrence + 1
            return UpcomingQueueEntry(
                id: UpcomingQueueEntry.ID(
                    section: .history,
                    songID: song.id,
                    occurrence: occurrence
                ),
                queueIndex: index,
                song: song
            )
        }
    }

    private var upcomingEntries: [UpcomingQueueEntry] {
        var occurrences: [Int: Int] = [:]
        return player.unplayedQueueIndices.compactMap { index in
            guard player.queue.indices.contains(index) else {
                return nil
            }
            let song = player.queue[index]
            let occurrence = occurrences[song.id, default: 0]
            occurrences[song.id] = occurrence + 1
            return UpcomingQueueEntry(
                id: UpcomingQueueEntry.ID(
                    section: .upcoming,
                    songID: song.id,
                    occurrence: occurrence
                ),
                queueIndex: index,
                song: song
            )
        }
    }

    private var bottomContentInset: CGFloat {
        if isCompactCard { return 0 }
        return presentation == .portrait
            ? NowPlayingBottomControls.coreHeight
            : 12
    }

    private var reservedSongHeaderHeight: CGFloat {
        presentation == .portrait ? songHeaderHeight : 0
    }

    private var modeControlsOffset: CGFloat {
        max(reservedSongHeaderHeight - scrollOffset, 0)
    }

    private var visibleQueueTopInset: CGFloat {
        modeControlsOffset + 60
    }

    private func updateSongHeaderState(for offset: CGFloat) {
        guard presentation == .portrait else { return }

        scrollOffset = offset

        onSongHeaderOffsetChange(
            -min(offset, max(songHeaderHeight, 0))
        )

        let isHidden =
            songHeaderHeight > 0
            && offset >= songHeaderHeight
        if isSongHeaderHidden != isHidden {
            isSongHeaderHidden = isHidden
            onSongHeaderHiddenChange(isHidden)
        }

        let isAtRest = offset <= 0.5
        if isSongHeaderAtRest != isAtRest {
            isSongHeaderAtRest = isAtRest
        }
    }

    private func moveQueueItems(
        from source: IndexSet,
        to destination: Int
    ) {
        withAnimation(.smooth(duration: 0.28)) {
            player.moveUpcomingQueueItems(
                fromOffsets: source,
                toOffset: destination
            )
        }
    }
}

private struct NowPlayingQueueModeControls: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(PlayerStore.self) private var player
    @Environment(LibraryStore.self) private var library

    var isCompactCard: Bool = false

    @State private var tapCounts: [String: Int] = [:]

    private var isInfiniteQueueAvailable: Bool {
        !player.isListenTogetherSessionActive
            && !player.isPrivateRoaming
            && player.repeatMode == .off
    }

    private var isInfiniteQueueEffective: Bool {
        isInfiniteQueueAvailable && player.isAutoplayEnabled
    }

    private var showsRerollButton: Bool {
        (player.isHeartModeActive || player.isShuffled)
            && !player.isListenTogetherSessionActive
    }

    var body: some View {
        if isCompactCard {
            HStack(spacing: 6) {
                NowPlayingPlaybackModeMenu(style: .compactCard)

                if showsRerollButton {
                    compactRerollButton
                        .transition(.scale.combined(with: .opacity))
                }

                Spacer(minLength: 4)

                compactQueueToggleButton(
                    id: "autoplay",
                    systemImage: "infinity",
                    isSelected: isInfiniteQueueEffective,
                    isEnabled: isInfiniteQueueAvailable,
                    accessibilityLabel:
                        player.isAutoplayEnabled
                            ? L10n.string("ui.player.autoplay_off")
                            : L10n.string("ui.player.autoplay_on"),
                    identifier: "queue-mode-autoplay",
                    action: toggleAutoplay
                )

                compactQueueToggleButton(
                    id: "automix",
                    systemImage: "circle.circle.fill",
                    isSelected: player.isAutoMixEnabled,
                    isEnabled: !player.isListenTogetherSessionActive,
                    accessibilityLabel:
                        player.isAutoMixEnabled
                            ? L10n.string("ui.player.automix_off")
                            : L10n.string("ui.player.automix_on"),
                    identifier: "queue-mode-automix",
                    action: toggleAutoMix
                )
            }
            .frame(height: 32)
            .animation(
                accessibilityReduceMotion ? nil : .snappy(duration: 0.25),
                value: showsRerollButton
            )
        } else {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    NowPlayingPlaybackModeMenu(style: .labeledPill)

                    if showsRerollButton {
                        rerollButton
                            .transition(.scale.combined(with: .opacity))
                    }

                    Spacer(minLength: 8)

                    queueToggleButton(
                        id: "autoplay",
                        systemImage: "infinity",
                        isSelected: isInfiniteQueueEffective,
                        isEnabled: isInfiniteQueueAvailable,
                        accessibilityLabel:
                            player.isAutoplayEnabled
                                ? L10n.string("ui.player.autoplay_off")
                                : L10n.string("ui.player.autoplay_on"),
                        identifier: "queue-mode-autoplay",
                        action: toggleAutoplay
                    )

                    queueToggleButton(
                        id: "automix",
                        systemImage: "circle.circle.fill",
                        isSelected: player.isAutoMixEnabled,
                        isEnabled: !player.isListenTogetherSessionActive,
                        accessibilityLabel:
                            player.isAutoMixEnabled
                                ? L10n.string("ui.player.automix_off")
                                : L10n.string("ui.player.automix_on"),
                        identifier: "queue-mode-automix",
                        action: toggleAutoMix
                    )
                }
                .frame(height: 44)
                .animation(
                    accessibilityReduceMotion ? nil : .snappy(duration: 0.25),
                    value: showsRerollButton
                )
            }
        }
    }

    private var compactRerollButton: some View {
        let isBusy = player.isStartingHeartMode || player.isReshuffling

        return Button {
            tapCounts["reroll", default: 0] += 1
            NowPlayingHeartModeActions.reroll(
                player: player,
                library: library
            )
        } label: {
            Group {
                if isBusy {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .symbolEffect(
                            .rotate,
                            value: accessibilityReduceMotion ? 0 : tapCounts["reroll", default: 0]
                        )
                }
            }
            .frame(width: 32, height: 32)
            .background(.white.opacity(0.14), in: Circle())
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .accessibilityLabel("ui.player.reroll_queue")
        .accessibilityIdentifier("queue-mode-reroll")
    }

    private func compactQueueToggleButton(
        id: String,
        systemImage: String,
        isSelected: Bool,
        isEnabled: Bool,
        accessibilityLabel: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            tapCounts[id, default: 0] += 1
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .symbolEffect(
                    .bounce,
                    value: accessibilityReduceMotion ? 0 : tapCounts[id, default: 0]
                )
                .foregroundStyle(
                    isSelected
                        ? .black.opacity(0.84)
                        : .white.opacity(isEnabled ? 0.86 : 0.38)
                )
                .frame(width: 32, height: 32)
                .background(
                    isSelected ? Color.white.opacity(0.92) : Color.white.opacity(0.14),
                    in: Circle()
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier(identifier)
        .accessibilityHint(
            player.isListenTogetherSessionActive
                ? L10n.string("ui.listen_together.playback_mode_managed")
                : ""
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var rerollButton: some View {
        let isBusy = player.isStartingHeartMode || player.isReshuffling

        return Button {
            tapCounts["reroll", default: 0] += 1
            NowPlayingHeartModeActions.reroll(
                player: player,
                library: library
            )
        } label: {
            Group {
                if isBusy {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .symbolEffect(
                            .rotate,
                            value: accessibilityReduceMotion ? 0 : tapCounts["reroll", default: 0]
                        )
                }
            }
            .frame(width: 24, height: 24)
        }
        .buttonStyle(.glass(.clear))
        .buttonBorderShape(.circle)
        .controlSize(.regular)
        .disabled(isBusy)
        .accessibilityLabel("ui.player.reroll_queue")
        .accessibilityIdentifier("queue-mode-reroll")
    }

    @ViewBuilder
    private func queueToggleButton(
        id: String,
        systemImage: String,
        isSelected: Bool,
        isEnabled: Bool,
        accessibilityLabel: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        let button = Button {
            tapCounts[id, default: 0] += 1
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .symbolEffect(
                    .bounce,
                    value: accessibilityReduceMotion ? 0 : tapCounts[id, default: 0]
                )
                .foregroundStyle(
                    isSelected
                        ? .black.opacity(0.78)
                        : .white.opacity(isEnabled ? 0.86 : 0.38)
                )
                .frame(width: 24, height: 24)
        }
        .buttonBorderShape(.circle)
        .controlSize(.regular)
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier(identifier)
        .accessibilityHint(
            player.isListenTogetherSessionActive
                ? L10n.string("ui.listen_together.playback_mode_managed")
                : ""
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])

        if isSelected {
            button
                .buttonStyle(.glassProminent)
                .tint(.white)
        } else {
            button
                .buttonStyle(.glass(.clear))
        }
    }

    private func toggleAutoplay() {
        withAnimation(accessibilityReduceMotion ? nil : .smooth(duration: 0.34)) {
            player.toggleAutoplay()
        }
        player.presentModeToast(
            systemImage: "infinity",
            title: player.isAutoplayEnabled
                ? L10n.string("ui.player.toast.autoplay_on")
                : L10n.string("ui.player.toast.autoplay_off")
        )
    }

    private func toggleAutoMix() {
        withAnimation(accessibilityReduceMotion ? nil : .smooth(duration: 0.34)) {
            player.toggleAutoMix()
        }
        player.presentModeToast(
            systemImage: "circle.circle.fill",
            title: player.isAutoMixEnabled
                ? L10n.string("ui.player.toast.automix_on")
                : L10n.string("ui.player.toast.automix_off")
        )
    }
}

private struct NowPlayingQueueRow: View {
    @Environment(PlayerStore.self) private var player
    @Environment(LibraryStore.self) private var library

    let entry: UpcomingQueueEntry
    var isHistory = false
    var isCompactCard = false

    var body: some View {
        let heartModeOrigin = player.heartModeTrackOrigin(
            for: entry.song,
            isInLikedLibrary: library.contains(song: entry.song)
        )

        return Button(action: play) {
            HStack(spacing: isCompactCard ? 10 : 12) {
                ArtworkImage(
                    url: entry.song.album?.artworkURL,
                    cornerRadius: 6
                )
                .frame(width: isCompactCard ? 40 : 48, height: isCompactCard ? 40 : 48)
                .opacity(isHistory ? 0.82 : 1)

                VStack(alignment: .leading, spacing: 2) {
                    entry.song.markedTitle
                        .font(isCompactCard ? .subheadline : .body)
                        .foregroundStyle(isHistory ? .white.opacity(0.82) : .white)
                        .lineLimit(1)

                    Text(entry.song.artistText)
                        .font(isCompactCard ? .caption : .subheadline)
                        .foregroundStyle(.white.opacity(isHistory ? 0.48 : 0.58))
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if let heartModeOrigin {
                    HeartModeTrackOriginBadge(
                        origin: heartModeOrigin,
                        isOnDarkSurface: true
                    )
                    .padding(.trailing, isHistory ? 4 : (isCompactCard ? 6 : 12))
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowInsets(
            .init(
                top: isCompactCard ? 3 : 4,
                leading: 0,
                bottom: isCompactCard ? 3 : 4,
                trailing: 0
            )
        )
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private func play() {
        Task {
            await player.playFromQueue(at: entry.queueIndex)
        }
    }
}

private enum QueueEntrySection: Hashable {
    case history
    case upcoming
}

private struct UpcomingQueueEntry: Identifiable {
    struct ID: Hashable {
        let section: QueueEntrySection
        let songID: Int
        let occurrence: Int
    }

    let id: ID
    let queueIndex: Int
    let song: Song
}
