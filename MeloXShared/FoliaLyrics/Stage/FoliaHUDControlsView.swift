import CoreGraphics
import SwiftUI
#if os(iOS)
import AVKit
import MediaPlayer
import UIKit
#elseif os(macOS)
import AVKit
#endif

nonisolated struct FoliaPlaylistOption: Identifiable, Equatable, Sendable {
    let id: Int
    let name: String
    let trackCount: Int
    let artworkURL: URL?
}

enum FoliaCardTab: Hashable {
    case playback
    case queue
    case karaoke
    case effects
    case playlist
}

struct FoliaHUDControlsView<QueueContent: View>: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    let songID: Int
    let songTitle: String
    let artistName: String
    let artworkURL: URL?
    let accentColor: Color
    let isPlaying: Bool
    let isLoading: Bool
    let isControlsVisible: Bool
    let duration: TimeInterval
    @Bindable var preferences: FoliaLyricsPreferences
    @Binding var isScrubbing: Bool
    @Binding var isPlayerExpanded: Bool
    let playbackTimeProvider: (Date) -> TimeInterval
    let onUserActivity: () -> Void
    let onTogglePlayback: () -> Void
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onSeek: (TimeInterval) -> Void
    var isFavorite: Bool = false
    var onToggleFavorite: (() -> Void)? = nil
    var hasQueueTab: Bool = true
    var isLibraryLoggedIn: Bool = false
    var isLoadingPlaylists: Bool = false
    var playlists: [FoliaPlaylistOption] = []
    var onAddToPlaylistID: ((Int) async throws -> Void)? = nil
    var onRefreshPlaylists: (() async -> Void)? = nil
    var volume: Double? = nil
    var onSetVolume: ((Double) -> Void)? = nil
    var usesSystemVolumeSlider: Bool = false
    var onSwitchFullScreenStyle: (() -> Void)? = nil
    var initialActiveTab: FoliaCardTab = .playback
    var isKaraokeSupported: Bool = false
    var isKaraokeEnabled: Bool = false
    var karaokeVocalLevel: Float = KaraokeVocalConfiguration.defaultActiveVocalLevel
    var karaokeStatus: KaraokeVocalStatus = .idle
    var onSetKaraokeEnabled: ((Bool) -> Void)? = nil
    var onSetKaraokeVocalLevel: ((Float) -> Void)? = nil
    var onCancelKaraokePreparation: (() -> Void)? = nil
    var onExitKaraokeFromMaxVocal: (() -> Void)? = nil
    let onExit: () -> Void
    @ViewBuilder let queueContent: () -> QueueContent

    @State private var activeTab: FoliaCardTab = .playback
    @Namespace private var tabHighlightNamespace
    @State private var addingPlaylistID: Int?
    @State private var addedPlaylistIDs: Set<Int> = []
    @State private var playlistErrorMessage: String?
    @State private var karaokeDragLevel: Double?
    @State private var collapsedPillWidth: CGFloat = 176
    @State private var hasMeasuredPillWidth = false

    private var isKaraokeTabAvailable: Bool {
        isKaraokeSupported && onSetKaraokeEnabled != nil
    }

    private var expandedCardPadding: CGFloat { 18 }
    private var expandedCardCornerRadius: CGFloat { 30 }
    private var collapsedPillMaxWidth: CGFloat { 276 }

    private var morphAnimation: Animation? {
        guard !accessibilityReduceMotion else { return nil }
        return isPlayerExpanded
            ? .spring(duration: 0.40, bounce: 0.16)
            : .spring(duration: 0.30, bounce: 0.06)
    }

    var body: some View {
        GeometryReader { proxy in
            let topInset = topControlsInset(for: proxy)
            let trailingInset = trailingControlsInset(for: proxy)
            let availableWidth = max(proxy.size.width - topBarHorizontalPadding - trailingInset, 252)
            let availableHeight = max(proxy.size.height - topInset - 12, 220)
            let cardWidth = min(308, max(252, availableWidth))
            let innerWidth = cardWidth - expandedCardPadding * 2
            let hasVolume = (volume != nil && onSetVolume != nil) || usesSystemVolumeSlider
            let nowPlayingControlsHeight: CGFloat = 14 + 38 + 14 + 42 + 10 + 48 + (hasVolume ? 38 : 0)
            let chromeOverhead: CGFloat = expandedCardPadding * 2 + 10 + 0.5 + 10 + 40
            let maxPanelHeight = max(180, availableHeight - chromeOverhead)
            let artworkSize = min(innerWidth, max(64, maxPanelHeight - nowPlayingControlsHeight))
            let panelHeight = min(maxPanelHeight, artworkSize + nowPlayingControlsHeight)
            let totalExpandedHeight = panelHeight + chromeOverhead

            let shellWidth: CGFloat = isPlayerExpanded ? cardWidth : collapsedPillWidth
            let shellHeight: CGFloat = isPlayerExpanded ? totalExpandedHeight : topBarButtonSize
            let shellCornerRadius: CGFloat = isPlayerExpanded ? expandedCardCornerRadius : topBarButtonSize * 0.5
            let shellShape = RoundedRectangle(cornerRadius: shellCornerRadius, style: .continuous)

            ZStack(alignment: .topTrailing) {
                // Child 1: Collapsed capsule trigger
                collapsedPillButton
                    .frame(width: collapsedPillWidth, height: topBarButtonSize, alignment: .trailing)
                    .scaleEffect(isPlayerExpanded ? 1.04 : 1.0, anchor: .topTrailing)
                    .opacity(isPlayerExpanded ? 0 : 1)
                    .animation(
                        accessibilityReduceMotion
                            ? nil
                            : (isPlayerExpanded
                                ? .easeOut(duration: 0.11)
                                : .easeIn(duration: 0.16).delay(0.08)),
                        value: isPlayerExpanded
                    )
                    .allowsHitTesting(!isPlayerExpanded)
                    .accessibilityHidden(isPlayerExpanded)

                // Child 2: Pre-warmed expanded card content at fixed target dimensions (zero reflow during morph)
                expandedCardContent(
                    artworkSize: artworkSize,
                    panelHeight: panelHeight
                )
                .padding(expandedCardPadding)
                .frame(width: cardWidth, height: totalExpandedHeight, alignment: .topTrailing)
                .scaleEffect(
                    isPlayerExpanded ? 1.0 : (accessibilityReduceMotion ? 1.0 : 0.72),
                    anchor: .topTrailing
                )
                .opacity(isPlayerExpanded ? 1 : 0)
                .animation(
                    accessibilityReduceMotion
                        ? nil
                        : (isPlayerExpanded
                            ? .easeOut(duration: 0.22).delay(0.04)
                            : .easeIn(duration: 0.11)),
                    value: isPlayerExpanded
                )
                .allowsHitTesting(isPlayerExpanded)
                .accessibilityHidden(!isPlayerExpanded)
            }
            .frame(width: shellWidth, height: shellHeight, alignment: .topTrailing)
            .background {
                shellShape.fill(Color.black.opacity(isPlayerExpanded ? 0.56 : 0.0))
            }
            .clipShape(shellShape)
            // Single persistent glass surface avoids Core Animation layer recreation during morph.
            .modifier(FoliaGlassSurface(shape: shellShape, isInteractive: false))
            .shadow(
                color: .black.opacity(isPlayerExpanded ? 0.34 : 0.14),
                radius: isPlayerExpanded ? 24 : 10,
                y: isPlayerExpanded ? 12 : 4
            )
            .animation(morphAnimation, value: isPlayerExpanded)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(.leading, topBarHorizontalPadding)
            .padding(.trailing, trailingInset)
            .padding(.top, topInset)
            .background(alignment: .topTrailing) {
                // Hidden natural-width measurer keeps the collapsed pill tightly sized to text length.
                collapsedPillLabel
                    .fixedSize(horizontal: true, vertical: false)
                    .hidden()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { naturalWidth in
                        let clamped = min(max(naturalWidth, 128), collapsedPillMaxWidth)
                        guard abs(clamped - collapsedPillWidth) > 0.5 || !hasMeasuredPillWidth else { return }
                        if !hasMeasuredPillWidth || accessibilityReduceMotion {
                            collapsedPillWidth = clamped
                            hasMeasuredPillWidth = true
                        } else {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                collapsedPillWidth = clamped
                            }
                        }
                    }
            }
        }
        .foregroundStyle(.white)
        .onAppear {
            if initialActiveTab != .playback {
                if initialActiveTab == .karaoke {
                    if isKaraokeTabAvailable {
                        activeTab = .karaoke
                    }
                } else if initialActiveTab == .playlist {
                    if onAddToPlaylistID != nil {
                        activeTab = .playlist
                    }
                } else if initialActiveTab == .queue {
                    if hasQueueTab {
                        activeTab = .queue
                    }
                } else {
                    activeTab = initialActiveTab
                }
            }
        }
        .onChange(of: songID) {
            addedPlaylistIDs = []
            playlistErrorMessage = nil
        }
        .onChange(of: isKaraokeTabAvailable) { _, available in
            if !available && activeTab == .karaoke {
                activeTab = .playback
            }
        }
        .onChange(of: onAddToPlaylistID == nil) { _, unavailable in
            if unavailable && activeTab == .playlist {
                activeTab = .playback
            }
        }
    }

    private var displayTitle: String {
        songTitle.isEmpty ? L10n.string("ui.folia.title") : songTitle
    }

    private var collapsedPillLabel: some View {
        HStack(spacing: 9) {
            FoliaCrispArtworkView(
                artworkURL: artworkURL,
                accentColor: accentColor,
                cornerRadius: 7
            )
            .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: displayTitle)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if !artistName.isEmpty {
                    Text(verbatim: artistName)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(minWidth: 52, alignment: .leading)

            Image(systemName: "chevron.down")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.74))
        }
        .padding(.leading, 7)
        .padding(.trailing, 13)
        .frame(height: topBarButtonSize)
    }

    private var collapsedPillButton: some View {
        Button {
            onUserActivity()
            if !isPlayerExpanded {
                activeTab = .playback
                playlistErrorMessage = nil
                isPlayerExpanded = true
            }
        } label: {
            HStack(spacing: 9) {
                FoliaCrispArtworkView(
                    artworkURL: artworkURL,
                    accentColor: accentColor,
                    cornerRadius: 7
                )
                .frame(width: 30, height: 30)

                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: displayTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if !artistName.isEmpty {
                        Text(verbatim: artistName)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(minWidth: 52, maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.74))
            }
            .padding(.leading, 7)
            .padding(.trailing, 13)
            .frame(width: collapsedPillWidth, height: topBarButtonSize)
            .contentShape(Capsule())
        }
        .buttonStyle(FoliaPillPressStyle())
        .accessibilityLabel(displayTitle)
        .accessibilityValue(L10n.string("ui.player.show_controls"))
    }

    private func expandedCardContent(
        artworkSize: CGFloat,
        panelHeight: CGFloat
    ) -> some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                // Keep playback tab mounted to pre-warm artwork/volume/AirPlay and eliminate tap hitch.
                playbackTabContent(artworkSize: artworkSize)
                    .opacity(activeTab == .playback ? 1 : 0)
                    .allowsHitTesting(activeTab == .playback)
                    .accessibilityHidden(activeTab != .playback)

                if isPlayerExpanded && activeTab == .queue {
                    queueTabContent
                        .transition(.opacity)
                }

                if isPlayerExpanded && activeTab == .karaoke && isKaraokeTabAvailable {
                    karaokeTabContent
                        .transition(.opacity)
                }

                if isPlayerExpanded && activeTab == .effects {
                    effectsTabContent
                        .transition(.opacity)
                }

                if isPlayerExpanded && activeTab == .playlist {
                    playlistTabContent
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: panelHeight, alignment: .top)
            .clipped()
            .animation(
                accessibilityReduceMotion ? nil : .easeInOut(duration: 0.20),
                value: activeTab
            )

            Rectangle()
                .fill(.white.opacity(0.12))
                .frame(height: 0.5)
                .padding(.top, 10)

            bottomTabAndExitBar
                .padding(.top, 10)
        }
    }

    // MARK: - Tab 1: Playback

    private func playbackTabContent(artworkSize: CGFloat) -> some View {
        VStack(spacing: 0) {
            // 1. Crisp square album artwork (tap to collapse)
            Button {
                collapsePlayer()
            } label: {
                FoliaCrispArtworkView(
                    artworkURL: artworkURL,
                    accentColor: accentColor,
                    cornerRadius: 16
                )
                .frame(width: artworkSize, height: artworkSize)
                .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(displayTitle)
            .accessibilityHint(L10n.string("ui.player.hide_controls"))

            // 2. Metadata + collapse button
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: displayTitle)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if !artistName.isEmpty {
                        Text(verbatim: artistName)
                            .font(.system(size: 14, weight: .regular))
                            .foregroundStyle(.white.opacity(0.64))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }

                Spacer(minLength: 8)

                collapseCircleButton
            }
            .frame(minHeight: 38)
            .padding(.top, 14)

            // 3. Control Center capsule scrub bar
            FoliaScrubBarView(
                duration: duration,
                isVisible: isControlsVisible && isPlayerExpanded && activeTab == .playback,
                isPlaying: isPlaying,
                isScrubbing: $isScrubbing,
                playbackTimeProvider: playbackTimeProvider,
                onUserActivity: onUserActivity,
                onSeek: onSeek
            )
            .padding(.top, 14)

            // 4. Symmetrical transport row (Star · Prev · Play/Pause · Next · AirPlay)
            HStack(spacing: 0) {
                if let onToggleFavorite {
                    Button {
                        onUserActivity()
                        onToggleFavorite()
                    } label: {
                        Image(systemName: isFavorite ? "star.fill" : "star")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(isFavorite ? .white : .white.opacity(0.52))
                            .shadow(color: isFavorite ? .white.opacity(0.32) : .clear, radius: 6)
                            .frame(width: 36, height: 36)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        isFavorite
                            ? L10n.string("ui.common.unfavorite")
                            : L10n.string("ui.common.favorite")
                    )
                } else {
                    Color.clear.frame(width: 36, height: 36)
                }

                Spacer(minLength: 0)

                Button {
                    onUserActivity()
                    onPrevious()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 23, weight: .semibold))
                        .frame(width: 42, height: 42)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("ui.player.previous")

                Spacer(minLength: 0)

                Button {
                    onUserActivity()
                    onTogglePlayback()
                } label: {
                    Group {
                        if isLoading {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        } else {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 32, weight: .semibold))
                                .contentTransition(
                                    accessibilityReduceMotion
                                        ? .identity
                                        : .symbolEffect(.replace)
                                )
                        }
                    }
                    .frame(width: 48, height: 48)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? L10n.string("ui.player.pause") : L10n.string("ui.common.play"))

                Spacer(minLength: 0)

                Button {
                    onUserActivity()
                    onNext()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 23, weight: .semibold))
                        .frame(width: 42, height: 42)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("ui.player.next")

                Spacer(minLength: 0)

                FoliaRoutePickerButton()
                    .frame(width: 36, height: 36)
            }
            .padding(.top, 10)

            // 5. Volume slider row
            if (volume != nil && onSetVolume != nil) || usesSystemVolumeSlider {
                volumeRow
                    .padding(.top, 10)
            }

            Spacer(minLength: 0)
        }
    }

    // MARK: - Tab 2: Inline Queue

    private var queueTabContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                FoliaCrispArtworkView(
                    artworkURL: artworkURL,
                    accentColor: accentColor,
                    cornerRadius: 8
                )
                .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: displayTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if !artistName.isEmpty {
                        Text(verbatim: artistName)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.62))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }

                Spacer(minLength: 8)

                collapseCircleButton
            }
            .frame(height: 36)

            Rectangle()
                .fill(.white.opacity(0.12))
                .frame(height: 0.5)
                .padding(.top, 10)

            queueContent()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Tab 2.5: Karaoke / Sing

    private var karaokeDisplayedLevel: Double {
        karaokeDragLevel ?? Double(min(max(karaokeVocalLevel, 0), 1))
    }

    private var karaokeStatusSubtitle: String {
        guard isKaraokeEnabled else {
            return L10n.string("ui.karaoke.status.off")
        }
        switch karaokeStatus {
        case .preparing(let progress):
            if let progress {
                return "\(L10n.string("ui.karaoke.preparing")) \(L10n.percent(progress))"
            }
            return L10n.string("ui.karaoke.preparing")
        case .unavailable:
            return L10n.string("ui.karaoke.unavailable")
        case .idle, .active:
            return "\(L10n.string("ui.karaoke.status.on")) · \(L10n.percent(karaokeDisplayedLevel))"
        }
    }

    private var karaokeTabContent: some View {
        let presets: [(level: Double, titleKey: LocalizedStringKey)] = [
            (0.0, "ui.karaoke.preset.instrumental"),
            (0.15, "ui.karaoke.preset.soft"),
            (0.35, "ui.karaoke.preset.guide"),
            (0.65, "ui.karaoke.preset.light"),
        ]

        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                KaraokeSingGlyph(size: 15)
                    .foregroundStyle(.white.opacity(0.92))

                Text("ui.karaoke.title")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                if isKaraokeEnabled && !karaokeStatus.isPreparing {
                    Text("ui.karaoke.status.on")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.black.opacity(0.86))
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.90), in: Capsule())
                }

                Spacer(minLength: 6)

                collapseCircleButton
            }
            .frame(height: 36)

            Rectangle()
                .fill(.white.opacity(0.12))
                .frame(height: 0.5)
                .padding(.top, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Primary toggle card
                    Button {
                        onUserActivity()
                        karaokeDragLevel = nil
                        withAnimation(accessibilityReduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.84)) {
                            onSetKaraokeEnabled?(!isKaraokeEnabled)
                        }
                    } label: {
                        HStack(spacing: 10) {
                            KaraokeSingGlyph(size: 18)
                                .foregroundStyle(
                                    isKaraokeEnabled
                                        ? Color.black.opacity(0.84)
                                        : Color.white.opacity(0.90)
                                )
                                .frame(width: 36, height: 36)
                                .background(
                                    isKaraokeEnabled ? Color.white.opacity(0.92) : Color.white.opacity(0.14),
                                    in: Circle()
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text("ui.karaoke.title")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.95))
                                    .lineLimit(1)
                                Text(verbatim: karaokeStatusSubtitle)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.white.opacity(0.62))
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 6)

                            ZStack(alignment: isKaraokeEnabled ? .trailing : .leading) {
                                Capsule()
                                    .fill(isKaraokeEnabled ? Color.white.opacity(0.90) : Color.white.opacity(0.20))
                                    .frame(width: 38, height: 22)

                                Circle()
                                    .fill(isKaraokeEnabled ? Color.black.opacity(0.82) : Color.white.opacity(0.92))
                                    .frame(width: 18, height: 18)
                                    .padding(2)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(.white.opacity(isKaraokeEnabled ? 0.16 : 0.10))
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(.white.opacity(isKaraokeEnabled ? 0.24 : 0.08), lineWidth: 0.6)
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(.isToggle)

                    // Conditional status banner
                    if isKaraokeEnabled {
                        switch karaokeStatus {
                        case .preparing(let progress):
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    Text("ui.karaoke.preparing")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.90))
                                        .lineLimit(1)

                                    Spacer(minLength: 4)

                                    if let progress {
                                        Text(verbatim: L10n.percent(min(max(progress, 0), 1)))
                                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                            .foregroundStyle(.white.opacity(0.76))
                                    } else {
                                        ProgressView()
                                            .controlSize(.mini)
                                            .tint(.white)
                                    }

                                    if let onCancelKaraokePreparation {
                                        Button {
                                            onUserActivity()
                                            onCancelKaraokePreparation()
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(.white.opacity(0.86))
                                                .frame(width: 20, height: 20)
                                                .background(.white.opacity(0.16), in: Circle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(L10n.string("ui.common.cancel"))
                                    }
                                }

                                if let progress {
                                    let clamped = min(max(progress, 0), 1)
                                    GeometryReader { barProxy in
                                        ZStack(alignment: .leading) {
                                            Capsule()
                                                .fill(.white.opacity(0.20))
                                            Capsule()
                                                .fill(.white.opacity(0.92))
                                                .frame(width: max(5, barProxy.size.width * CGFloat(clamped)))
                                                .animation(.easeOut(duration: 0.18), value: clamped)
                                        }
                                    }
                                    .frame(height: 5)
                                }
                            }
                            .padding(10)
                            .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        case .unavailable:
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.orange)
                                Text("ui.karaoke.unavailable")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.92))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(Color.orange.opacity(0.22), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        case .idle, .active:
                            EmptyView()
                        }
                    }

                    // Vocal attenuation slider & presets card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("ui.karaoke.vocal_level")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.86))
                            Spacer(minLength: 6)
                            Text(verbatim: L10n.percent(karaokeDisplayedLevel))
                                .font(.system(size: 12, weight: .bold).monospacedDigit())
                                .foregroundStyle(.white.opacity(isKaraokeEnabled ? 0.94 : 0.56))
                        }

                        HStack(spacing: 8) {
                            Image(systemName: "mic.slash.fill")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.55))

                            FoliaCapsuleSlider(
                                value: karaokeDisplayedLevel,
                                range: 0...1,
                                trackHeight: 7,
                                expandedTrackHeight: 10,
                                onChanged: { newValue in
                                    onUserActivity()
                                    karaokeDragLevel = newValue
                                    onSetKaraokeVocalLevel?(Float(newValue))
                                },
                                onEditingChanged: { editing in
                                    if !editing {
                                        let finalLevel = karaokeDragLevel ?? Double(karaokeVocalLevel)
                                        karaokeDragLevel = nil
                                        if finalLevel >= 0.99 {
                                            onExitKaraokeFromMaxVocal?()
                                        }
                                    }
                                }
                            )
                            .accessibilityLabel("ui.karaoke.vocal_level")

                            Image(systemName: "mic.fill")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.55))
                        }

                        HStack(spacing: 5) {
                            ForEach(Array(presets.enumerated()), id: \.offset) { _, preset in
                                let isSelected = isKaraokeEnabled && abs(Double(karaokeVocalLevel) - preset.level) <= 0.03
                                Button {
                                    onUserActivity()
                                    karaokeDragLevel = nil
                                    onSetKaraokeVocalLevel?(Float(preset.level))
                                } label: {
                                    Text(preset.titleKey)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(isSelected ? Color.black.opacity(0.88) : Color.white.opacity(0.84))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.82)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 28)
                                        .background(
                                            isSelected ? Color.white.opacity(0.92) : Color.white.opacity(0.11),
                                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        )
                                        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(12)
                    .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .opacity(isKaraokeEnabled ? 1.0 : 0.72)

                    Text("ui.karaoke.max_vocal_hint")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.46))
                        .padding(.horizontal, 2)
                }
                .padding(.top, 12)
                .padding(.bottom, 14)
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: .infinity)
            .mask(scrollEdgeFadeMask)
        }
    }

    // MARK: - Tab 3: Merged Style / Background Selection + Effect Controls

    private var effectsTabContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))

                Text("ui.folia.settings.section.stage")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Spacer(minLength: 6)

                Button {
                    onUserActivity()
                    preferences.reset()
                } label: {
                    Text("ui.folia.settings.reset")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.76))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(.white.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)

                collapseCircleButton
            }
            .frame(height: 36)

            Rectangle()
                .fill(.white.opacity(0.12))
                .frame(height: 0.5)
                .padding(.top, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 1. Unified lyric style chips (Skyline + 8 Folia modes)
                    VStack(alignment: .leading, spacing: 7) {
                        effectsSectionLabel("ui.fullscreen_lyrics.switch_theme")

                        LazyVGrid(
                            columns: [
                                GridItem(.flexible(), spacing: 7),
                                GridItem(.flexible(), spacing: 7),
                            ],
                            spacing: 7
                        ) {
                            if let onSwitchFullScreenStyle {
                                effectChip(
                                    title: FullScreenLyricsStyle.skyline.title,
                                    systemImage: FullScreenLyricsStyle.skyline.systemImage,
                                    isSelected: false
                                ) {
                                    onUserActivity()
                                    onSwitchFullScreenStyle()
                                }
                            }

                            ForEach(FoliaMode.allCases) { mode in
                                effectChip(
                                    title: mode.title,
                                    systemImage: mode.systemImage,
                                    isSelected: preferences.mode == mode
                                ) {
                                    onUserActivity()
                                    preferences.mode = mode
                                }
                            }
                        }
                    }
                    .padding(.top, 10)

                    // 2. Backdrop style chips
                    VStack(alignment: .leading, spacing: 7) {
                        effectsSectionLabel("ui.folia.settings.background")

                        LazyVGrid(
                            columns: [
                                GridItem(.flexible(), spacing: 7),
                                GridItem(.flexible(), spacing: 7),
                            ],
                            spacing: 7
                        ) {
                            ForEach(FoliaBackgroundStyle.allCases) { bg in
                                effectChip(
                                    title: bg.title,
                                    systemImage: bg.systemImage,
                                    isSelected: preferences.backgroundStyle == bg
                                ) {
                                    onUserActivity()
                                    preferences.backgroundStyle = bg
                                }
                            }
                        }
                    }

                    // 3. Animation intensity segmented capsule
                    VStack(alignment: .leading, spacing: 7) {
                        effectsSectionLabel("ui.folia.settings.intensity")

                        HStack(spacing: 3) {
                            ForEach(FoliaAnimationIntensity.allCases) { level in
                                let selected = preferences.animationIntensity == level
                                Button {
                                    onUserActivity()
                                    preferences.animationIntensity = level
                                } label: {
                                    Text(level.title)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(selected ? Color.black.opacity(0.88) : Color.white.opacity(0.82))
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 28)
                                        .background(selected ? Color.white.opacity(0.92) : Color.clear, in: Capsule())
                                        .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                        .background(.white.opacity(0.11), in: Capsule())
                    }

                    // 4. Font scale & glow sliders
                    VStack(alignment: .leading, spacing: 10) {
                        effectSliderRow(
                            title: L10n.string("ui.folia.settings.font_scale"),
                            valueText: L10n.percent(preferences.fontScale),
                            value: preferences.fontScale,
                            range: FoliaLyricsPreferences.fontScaleRange
                        ) { newValue in
                            onUserActivity()
                            preferences.fontScale = newValue
                        }

                        effectSliderRow(
                            title: L10n.string("ui.folia.settings.glow_intensity"),
                            valueText: L10n.percent(preferences.glowIntensity),
                            value: preferences.glowIntensity,
                            range: FoliaLyricsPreferences.glowIntensityRange
                        ) { newValue in
                            onUserActivity()
                            preferences.glowIntensity = newValue
                        }
                    }

                    // 5. Mode-specific & background-specific options
                    if hasSpecificEffectControls {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(verbatim: preferences.mode.title)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white.opacity(0.58))
                            modeSpecificControls
                        }
                    }

                    // 6. Typography, subtitles, and screen-awake toggles
                    VStack(alignment: .leading, spacing: 8) {
                        effectsSectionLabel("ui.folia.settings.section.subtitles")

                        FoliaInlineToggleRow(
                            title: "ui.folia.settings.serif_typography",
                            isOn: $preferences.prefersSerifTypography,
                            onChange: onUserActivity
                        )
                        FoliaInlineToggleRow(
                            title: "ui.folia.settings.translation_subtitle",
                            isOn: $preferences.showsTranslationSubtitle,
                            onChange: onUserActivity
                        )
                        FoliaInlineToggleRow(
                            title: "ui.folia.settings.upcoming_subtitle",
                            isOn: $preferences.showsUpcomingSubtitle,
                            onChange: onUserActivity
                        )
                        FoliaInlineToggleRow(
                            title: "ui.folia.settings.subtitle_glow_backdrop",
                            isOn: $preferences.showsSubtitleGlowBackdrop,
                            onChange: onUserActivity
                        )
                        FoliaInlineToggleRow(
                            title: "ui.folia.settings.keep_screen_awake",
                            isOn: $preferences.keepsScreenAwake,
                            onChange: onUserActivity
                        )
                    }
                }
                .padding(.bottom, 14)
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: .infinity)
            .mask(scrollEdgeFadeMask)
        }
    }

    private var hasSpecificEffectControls: Bool {
        if preferences.mode.usesSharedBackdrop {
            switch preferences.backgroundStyle {
            case .fluidGeometric, .monet, .nomand:
                return true
            default:
                break
            }
        }
        switch preferences.mode {
        case .luminous, .partita, .pendolo, .claddagh, .diorama,
             .monet, .cappella, .sonnet, .tempera, .nebbia,
             .metaphor, .hanabi, .tune, .machi:
            return true
        case .fume, .mindscape, .tilt, .still, .miro, .lumiere:
            return false
        }
    }

    @ViewBuilder
    private var modeSpecificControls: some View {
        switch preferences.mode {
        case .luminous:
            FoliaInlineToggleRow(
                title: "ui.folia.settings.luminous_rotation",
                isOn: $preferences.luminousEnableWordRotation,
                onChange: onUserActivity
            )
        case .partita:
            FoliaInlineToggleRow(
                title: "ui.folia.settings.partita_guides",
                isOn: $preferences.partitaShowsGuideLines,
                onChange: onUserActivity
            )
        case .pendolo:
            FoliaInlineToggleRow(
                title: "ui.folia.settings.pendolo_clockwork",
                isOn: $preferences.pendoloShowsClockworkDecor,
                onChange: onUserActivity
            )
            FoliaInlineToggleRow(
                title: "ui.folia.settings.pendolo_cover_dial",
                isOn: $preferences.pendoloShowsCoverInDial,
                onChange: onUserActivity
            )
        case .claddagh:
            effectSliderRow(
                title: L10n.string("ui.folia.settings.claddagh_tilt"),
                valueText: "\(Int(preferences.claddaghEllipseTiltDegrees.rounded()))°",
                value: preferences.claddaghEllipseTiltDegrees,
                range: FoliaLyricsPreferences.claddaghTiltRange
            ) { newValue in
                onUserActivity()
                preferences.claddaghEllipseTiltDegrees = newValue
            }
        case .diorama:
            FoliaInlineToggleRow(
                title: "ui.folia.settings.diorama_reflection",
                isOn: $preferences.dioramaShowsWaterReflection,
                onChange: onUserActivity
            )
            FoliaInlineToggleRow(
                title: "ui.folia.settings.diorama_particles",
                isOn: $preferences.dioramaShowsParticleField,
                onChange: onUserActivity
            )
        case .monet:
            FoliaInlineToggleRow(
                title: "ui.folia.settings.monet_mirror",
                isOn: $preferences.monetMirrorsLayout,
                onChange: onUserActivity
            )
            FoliaInlineToggleRow(
                title: "ui.folia.settings.monet_square_portrait",
                isOn: $preferences.monetUsesSquarePortrait,
                onChange: onUserActivity
            )
            FoliaInlineToggleRow(
                title: "ui.folia.settings.monet_line_spectrum",
                isOn: $preferences.monetUsesLineSpectrum,
                onChange: onUserActivity
            )
        case .cappella:
            FoliaInlineToggleRow(
                title: "ui.folia.settings.cappella_emo",
                isOn: $preferences.cappellaShowsEmoMessages,
                onChange: onUserActivity
            )
        case .sonnet:
            FoliaInlineToggleRow(
                title: "ui.folia.settings.sonnet_frame",
                isOn: $preferences.sonnetShowsOuterFrame,
                onChange: onUserActivity
            )
        case .tempera:
            FoliaInlineToggleRow(
                title: "ui.folia.settings.tempera_high_contrast",
                isOn: $preferences.temperaHighContrastBlocks,
                onChange: onUserActivity
            )
        case .nebbia:
            inlineOptionStrip(
                options: FoliaNebbiaScene.allCases,
                selected: preferences.nebbiaScene,
                title: { $0.title }
            ) { newScene in
                onUserActivity()
                preferences.nebbiaScene = newScene
            }
        case .metaphor:
            FoliaInlineToggleRow(
                title: "ui.folia.settings.metaphor_invert",
                isOn: $preferences.metaphorInvertColors,
                onChange: onUserActivity
            )
        case .hanabi:
            FoliaInlineToggleRow(
                title: "ui.folia.settings.hanabi_collage",
                isOn: $preferences.hanabiShowsCollage,
                onChange: onUserActivity
            )
        case .tune:
            inlineOptionGrid(
                options: FoliaTuneScene.allCases,
                selected: preferences.tuneScene,
                title: { $0.title }
            ) { newScene in
                onUserActivity()
                preferences.tuneScene = newScene
            }
        case .machi:
            inlineOptionGrid(
                options: FoliaMachiScene.allCases,
                selected: preferences.machiScene,
                title: { $0.title }
            ) { newScene in
                onUserActivity()
                preferences.machiScene = newScene
            }
        case .fume, .mindscape, .tilt, .still, .miro, .lumiere:
            EmptyView()
        }

        if preferences.mode.usesSharedBackdrop {
            if preferences.backgroundStyle == .fluidGeometric {
                FoliaInlineToggleRow(
                    title: "ui.folia.settings.geometric_particles",
                    isOn: $preferences.showsGeometricParticles,
                    onChange: onUserActivity
                )
            } else if preferences.backgroundStyle == .monet {
                FoliaInlineToggleRow(
                    title: "ui.folia.settings.monet_bg_full",
                    isOn: $preferences.monetBackgroundFullOverlay,
                    onChange: onUserActivity
                )
            } else if preferences.backgroundStyle == .nomand {
                inlineOptionGrid(
                    options: FoliaNomandEffect.allCases,
                    selected: preferences.nomandEffect,
                    title: { $0.title }
                ) { newEffect in
                    onUserActivity()
                    preferences.nomandEffect = newEffect
                }
            }
        }
    }

    private func inlineOptionStrip<T: Identifiable & Equatable>(
        options: [T],
        selected: T,
        title: @escaping (T) -> String,
        onSelect: @escaping (T) -> Void
    ) -> some View {
        HStack(spacing: 3) {
            ForEach(options) { option in
                let isSelected = option == selected
                Button {
                    onSelect(option)
                } label: {
                    Text(verbatim: title(option))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.black.opacity(0.88) : Color.white.opacity(0.82))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 27)
                        .background(isSelected ? Color.white.opacity(0.92) : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(.white.opacity(0.11), in: Capsule())
    }

    private func inlineOptionGrid<T: Identifiable & Equatable>(
        options: [T],
        selected: T,
        title: @escaping (T) -> String,
        onSelect: @escaping (T) -> Void
    ) -> some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
            spacing: 6
        ) {
            ForEach(options) { option in
                let isSelected = option == selected
                Button {
                    onSelect(option)
                } label: {
                    Text(verbatim: title(option))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.black.opacity(0.88) : Color.white.opacity(0.84))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(isSelected ? Color.white.opacity(0.92) : Color.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func effectsSectionLabel(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white.opacity(0.58))
    }

    private func effectChip(
        title: String,
        systemImage: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                Text(verbatim: title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected ? Color.black.opacity(0.88) : Color.white.opacity(0.88))
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background(
                isSelected ? Color.white.opacity(0.92) : Color.white.opacity(0.11),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func effectSliderRow(
        title: String,
        valueText: String,
        value: Double,
        range: ClosedRange<Double>,
        onChanged: @escaping (Double) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(verbatim: title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.86))
                Spacer()
                Text(verbatim: valueText)
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.62))
            }

            FoliaCapsuleSlider(
                value: value,
                range: range,
                trackHeight: 5,
                expandedTrackHeight: 8,
                onChanged: onChanged
            )
        }
    }

    // MARK: - Tab 4: Inline Add to Playlist

    private var playlistTabContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))

                Text("ui.playlists.add_to")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Spacer(minLength: 6)

                if let onRefreshPlaylists, isLibraryLoggedIn {
                    Button {
                        onUserActivity()
                        Task { await onRefreshPlaylists() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.82))
                            .frame(width: 28, height: 28)
                            .background(.white.opacity(0.12), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isLoadingPlaylists || addingPlaylistID != nil)
                    .accessibilityLabel(L10n.string("ui.common.reload"))
                }

                collapseCircleButton
            }
            .frame(height: 36)

            Rectangle()
                .fill(.white.opacity(0.12))
                .frame(height: 0.5)
                .padding(.top, 10)

            if let playlistErrorMessage {
                Text(verbatim: playlistErrorMessage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.red.opacity(0.32), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(.top, 8)
            }

            ScrollView {
                if !isLibraryLoggedIn {
                    VStack(spacing: 8) {
                        Image(systemName: "person.crop.circle.badge.exclamationmark")
                            .font(.title2)
                            .foregroundStyle(.white.opacity(0.65))
                        Text("ui.account.login_required")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))
                        Text("ui.playlists.login_to_add")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.58))
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 44)
                } else if isLoadingPlaylists && playlists.isEmpty {
                    ProgressView()
                        .tint(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                } else if playlists.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "music.note.list")
                            .font(.title2)
                            .foregroundStyle(.white.opacity(0.62))
                        Text("ui.playlists.none_available")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.76))
                        if let onRefreshPlaylists {
                            Button {
                                onUserActivity()
                                Task { await onRefreshPlaylists() }
                            } label: {
                                Text("ui.common.reload")
                                    .font(.system(size: 12, weight: .semibold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 6)
                                    .background(.white.opacity(0.14), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                } else {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(playlists) { playlist in
                            playlistRow(playlist)
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: .infinity)
            .mask(scrollEdgeFadeMask)
        }
    }

    private func playlistRow(_ playlist: FoliaPlaylistOption) -> some View {
        let isAdding = addingPlaylistID == playlist.id
        let isAdded = addedPlaylistIDs.contains(playlist.id)

        return Button {
            guard let onAddToPlaylistID, addingPlaylistID == nil else { return }
            onUserActivity()
            playlistErrorMessage = nil
            addingPlaylistID = playlist.id
            Task {
                defer { addingPlaylistID = nil }
                do {
                    try await onAddToPlaylistID(playlist.id)
                    addedPlaylistIDs.insert(playlist.id)
                } catch is CancellationError {
                    return
                } catch {
                    playlistErrorMessage = error.localizedDescription
                }
            }
        } label: {
            HStack(spacing: 10) {
                FoliaCrispArtworkView(
                    artworkURL: playlist.artworkURL,
                    accentColor: accentColor,
                    cornerRadius: 7
                )
                .frame(width: 38, height: 38)

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: playlist.name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.94))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(L10n.format("ui.common.song_count", playlist.trackCount))
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.56))
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                if isAdding {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                } else if isAdded {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.94))
                } else {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.60))
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 4)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(addingPlaylistID != nil)
    }

    // MARK: - Bottom Segmented Tab Bar + Standalone Exit Button

    private var bottomTabAndExitBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                tabButton(tab: .playback, systemImage: "play.fill", label: L10n.string("ui.folia.title"))

                if hasQueueTab {
                    tabButton(tab: .queue, systemImage: "list.bullet", label: L10n.string("ui.player.queue"))
                }

                if isKaraokeTabAvailable {
                    tabButton(
                        tab: .karaoke,
                        label: L10n.string("ui.karaoke.title"),
                        showsActiveDot: isKaraokeEnabled && activeTab != .karaoke
                    ) {
                        KaraokeSingGlyph(size: 14)
                    }
                }

                tabButton(tab: .effects, systemImage: "sparkles", label: L10n.string("ui.fullscreen_lyrics.switch_theme"))

                if onAddToPlaylistID != nil {
                    tabButton(tab: .playlist, systemImage: "plus.circle", label: L10n.string("ui.playlists.add_to"))
                }
            }
            .padding(3)
            .background(.white.opacity(0.10), in: Capsule())

            Button {
                onExit()
            } label: {
                Image(systemName: exitSystemImage)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.14), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.string("ui.folia.exit_fullscreen"))
            .help(L10n.string("ui.folia.exit_fullscreen"))
        }
    }

    private func tabButton(
        tab: FoliaCardTab,
        systemImage: String,
        label: String
    ) -> some View {
        tabButton(tab: tab, label: label) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
        }
    }

    private func tabButton<Icon: View>(
        tab: FoliaCardTab,
        label: String,
        showsActiveDot: Bool = false,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        let isSelected = activeTab == tab

        return Button {
            onUserActivity()
            withAnimation(accessibilityReduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.84)) {
                activeTab = tab
            }
        } label: {
            ZStack {
                if isSelected {
                    Capsule()
                        .fill(Color.white.opacity(0.92))
                        .matchedGeometryEffect(id: "foliaActiveTab", in: tabHighlightNamespace)
                }

                icon()
                    .foregroundStyle(isSelected ? Color.black.opacity(0.86) : Color.white.opacity(0.76))
                    .overlay(alignment: .topTrailing) {
                        if showsActiveDot {
                            Circle()
                                .fill(Color.pink.opacity(0.96))
                                .frame(width: 5, height: 5)
                                .offset(x: 5, y: -3)
                        }
                    }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 34)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(label)
    }

    // MARK: - Shared Helpers

    private var scrollEdgeFadeMask: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: 10)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 14)
        }
    }

    private var collapseCircleButton: some View {
        Button {
            collapsePlayer()
        } label: {
            Image(systemName: "chevron.up")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white.opacity(0.86))
                .frame(width: 30, height: 30)
                .background(.white.opacity(0.14), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.string("ui.player.hide_controls"))
    }

    @ViewBuilder
    private var volumeRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.58))

            if let volume, let onSetVolume {
                FoliaCapsuleSlider(
                    value: volume,
                    range: 0...1,
                    trackHeight: 6,
                    expandedTrackHeight: 9,
                    onChanged: { newValue in
                        onUserActivity()
                        onSetVolume(newValue)
                    }
                )
                .accessibilityLabel("ui.player.volume")
            } else if usesSystemVolumeSlider {
                #if os(iOS)
                FoliaSystemVolumeSlider()
                    .frame(height: 28)
                    .accessibilityLabel("ui.player.system_volume")
                #endif
            }

            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.58))
        }
    }

    private func collapsePlayer() {
        onUserActivity()
        isPlayerExpanded = false
    }

    private var topBarHorizontalPadding: CGFloat {
        #if os(iOS)
        12
        #else
        18
        #endif
    }

    private func topControlsInset(for proxy: GeometryProxy) -> CGFloat {
        #if os(iOS)
        return 12
        #else
        return 12
        #endif
    }

    private func trailingControlsInset(for proxy: GeometryProxy) -> CGFloat {
        topBarHorizontalPadding
    }

    private var topBarButtonSize: CGFloat {
        #if os(iOS)
        44
        #else
        40
        #endif
    }

    private var exitSystemImage: String {
        #if os(iOS)
        "arrow.down.right.and.arrow.up.left"
        #else
        "xmark"
        #endif
    }
}

private struct FoliaInlineToggleRow: View {
    let title: LocalizedStringKey
    @Binding var isOn: Bool
    let onChange: () -> Void

    var body: some View {
        Button {
            onChange()
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                isOn.toggle()
            }
        } label: {
            HStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(1)

                Spacer(minLength: 8)

                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(isOn ? Color.white.opacity(0.90) : Color.white.opacity(0.20))
                        .frame(width: 36, height: 21)

                    Circle()
                        .fill(isOn ? Color.black.opacity(0.82) : Color.white.opacity(0.92))
                        .frame(width: 17, height: 17)
                        .padding(2)
                }
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
    }
}

struct FoliaCrispArtworkView: View {
    let artworkURL: URL?
    let accentColor: Color
    let cornerRadius: CGFloat

    var body: some View {
        if let artworkURL {
            #if os(iOS)
            ArtworkImage(url: artworkURL, cornerRadius: cornerRadius)
            #else
            DesktopArtworkView(url: artworkURL, cornerRadius: cornerRadius)
            #endif
        } else {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(accentColor.opacity(0.26))
                .overlay {
                    Image(systemName: "music.note")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                }
        }
    }
}

private struct FoliaCapsuleSlider: View {
    let value: Double
    let range: ClosedRange<Double>
    var trackHeight: CGFloat = 6
    var expandedTrackHeight: CGFloat = 9
    let onChanged: (Double) -> Void
    var onEditingChanged: ((Bool) -> Void)? = nil

    @State private var isDragging = false

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let span = max(range.upperBound - range.lowerBound, 0.0001)
            let fraction = min(max((value - range.lowerBound) / span, 0), 1)
            let currentHeight = isDragging ? expandedTrackHeight : trackHeight

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.22))
                    .frame(height: currentHeight)

                Capsule()
                    .fill(.white.opacity(0.92))
                    .frame(width: max(currentHeight, width * fraction), height: currentHeight)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if !isDragging {
                            withAnimation(.easeOut(duration: 0.14)) {
                                isDragging = true
                            }
                            onEditingChanged?(true)
                        }
                        let progress = min(max(gesture.location.x / width, 0), 1)
                        onChanged(range.lowerBound + progress * span)
                    }
                    .onEnded { gesture in
                        let progress = min(max(gesture.location.x / width, 0), 1)
                        onChanged(range.lowerBound + progress * span)
                        withAnimation(.easeOut(duration: 0.18)) {
                            isDragging = false
                        }
                        onEditingChanged?(false)
                    }
            )
        }
        .frame(height: 24)
    }
}

private struct FoliaScrubBarView: View {
    let duration: TimeInterval
    let isVisible: Bool
    let isPlaying: Bool
    @Binding var isScrubbing: Bool
    let playbackTimeProvider: (Date) -> TimeInterval
    let onUserActivity: () -> Void
    let onSeek: (TimeInterval) -> Void

    @State private var scrubTime: TimeInterval = 0

    var body: some View {
        TimelineView(
            .animation(
                minimumInterval: 0.25,
                paused: !isVisible || !isPlaying || isScrubbing
            )
        ) { timeline in
            let effectiveMax = max(duration, 1)
            let liveTime = playbackTimeProvider(isPlaying ? timeline.date : Date())
            let displayedTime = isScrubbing ? scrubTime : min(max(liveTime, 0), effectiveMax)

            VStack(spacing: 4) {
                FoliaCapsuleSlider(
                    value: displayedTime,
                    range: 0...effectiveMax,
                    trackHeight: 6,
                    expandedTrackHeight: 9,
                    onChanged: { newValue in
                        scrubTime = newValue
                        onUserActivity()
                    },
                    onEditingChanged: { editing in
                        onUserActivity()
                        if editing {
                            scrubTime = min(max(playbackTimeProvider(Date()), 0), effectiveMax)
                            isScrubbing = true
                        } else {
                            isScrubbing = false
                            onSeek(scrubTime)
                        }
                    }
                )

                HStack {
                    Text(formatTime(displayedTime))
                    Spacer(minLength: 8)
                    Text("−\(formatTime(max(effectiveMax - displayedTime, 0)))")
                }
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.58))
            }
        }
    }

    private func formatTime(_ value: TimeInterval) -> String {
        guard value.isFinite, value >= 0 else { return "0:00" }
        let total = Int(value)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

#if os(iOS)
private struct FoliaRoutePickerButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = UIColor.white.withAlphaComponent(0.84)
        picker.activeTintColor = .systemPink
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = UIColor.white.withAlphaComponent(0.84)
    }
}

private final class FoliaAlignedSystemVolumeView: MPVolumeView {
    override func volumeSliderRect(forBounds bounds: CGRect) -> CGRect {
        bounds
    }
}

private struct FoliaSystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> FoliaAlignedSystemVolumeView {
        let volumeView = FoliaAlignedSystemVolumeView(
            frame: CGRect(x: 0, y: 0, width: 180, height: 28)
        )
        volumeView.backgroundColor = .clear
        volumeView.showsVolumeSlider = true
        volumeView.showsRouteButton = false
        volumeView.tintColor = .white
        return volumeView
    }

    func updateUIView(_ volumeView: FoliaAlignedSystemVolumeView, context: Context) {
        volumeView.showsVolumeSlider = true
        volumeView.showsRouteButton = false
        volumeView.tintColor = .white
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: FoliaAlignedSystemVolumeView,
        context: Context
    ) -> CGSize? {
        CGSize(width: proposal.width ?? 180, height: proposal.height ?? 28)
    }
}
#elseif os(macOS)
private struct FoliaRoutePickerButton: NSViewRepresentable {
    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.isRoutePickerButtonBordered = false
        picker.setRoutePickerButtonColor(NSColor.white.withAlphaComponent(0.84), for: .normal)
        picker.setRoutePickerButtonColor(.systemPink, for: .active)
        return picker
    }

    func updateNSView(_ picker: AVRoutePickerView, context: Context) {}
}
#endif

private struct FoliaPillPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct FoliaGlassSurface<S: Shape>: ViewModifier {
    let shape: S
    var isInteractive: Bool = true

    func body(content: Content) -> some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            content
                .glassEffect(isInteractive ? .clear.interactive() : .clear, in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay {
                    shape
                        .stroke(.white.opacity(0.22), lineWidth: 0.75)
                        .allowsHitTesting(false)
                }
        }
    }
}
