import SwiftUI

/// Apple Music Sing-style morphing vertical vocal control for Desktop Now Playing.
struct DesktopNowPlayingKaraokeControl: View {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isExpanded = false
    @State private var isDragging = false
    @State private var dragLevel: CGFloat?
    @State private var isHovering = false
    @State private var collapseTask: Task<Void, Never>?

    private let buttonSize: CGFloat = 36
    private let expandedHeight: CGFloat = 132
    private let iconSize: CGFloat = 16

    private var currentHeight: CGFloat {
        isExpanded ? expandedHeight : buttonSize
    }

    var body: some View {
        let player = model.player

        Color.clear
            .frame(width: buttonSize, height: buttonSize)
            .overlay(alignment: .bottom) {
                morphingControl(player: player)
            }
            .zIndex(isExpanded ? 20 : 0)
            .onHover { hovering in
                isHovering = hovering
                if hovering {
                    cancelCollapseTimer()
                } else if isExpanded && !isDragging {
                    scheduleAutoCollapse()
                }
            }
            .onChange(of: player.isKaraokeEnabled) { _, enabled in
                if !enabled {
                    cancelCollapseTimer()
                    isDragging = false
                    dragLevel = nil
                    withAnimation(animation) {
                        isExpanded = false
                    }
                }
            }
            .onDisappear {
                cancelCollapseTimer()
            }
    }

    private func morphingControl(player: PlayerStore) -> some View {
        capsuleSurface(player: player)
            .frame(width: buttonSize, height: currentHeight, alignment: .bottom)
            .contentShape(.capsule)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard isExpanded else { return }
                        cancelCollapseTimer()
                        if !isDragging && (abs(value.translation.height) >= 4 || abs(value.translation.width) >= 4) {
                            isDragging = true
                        }
                        guard isDragging else { return }
                        let normalized = 1 - min(max(value.location.y / expandedHeight, 0), 1)
                        dragLevel = normalized
                        player.setKaraokeVocalLevel(Float(normalized))
                    }
                    .onEnded { value in
                        if !isExpanded {
                            handleCollapsedTap(player: player)
                            return
                        }
                        if isDragging {
                            let finalLevel = dragLevel ?? CGFloat(player.karaokeVocalLevel)
                            isDragging = false
                            dragLevel = nil
                            if finalLevel >= 0.99 {
                                exitFromMaxVocal(player: player)
                            } else if !isHovering {
                                scheduleAutoCollapse()
                            }
                        } else {
                            if value.location.y >= expandedHeight - buttonSize {
                                cancelCollapseTimer()
                                withAnimation(animation) {
                                    isExpanded = false
                                }
                                player.setKaraokeEnabled(false)
                            } else {
                                let normalized = 1 - min(max(value.location.y / expandedHeight, 0), 1)
                                if normalized >= 0.99 {
                                    exitFromMaxVocal(player: player)
                                } else {
                                    player.setKaraokeVocalLevel(Float(normalized))
                                    if !isHovering { scheduleAutoCollapse() }
                                }
                            }
                        }
                    }
            )
            .help(L10n.string("ui.karaoke.title"))
            .accessibilityRepresentation {
                if isExpanded {
                    Slider(
                        value: Binding(
                            get: { Double(player.karaokeVocalLevel) },
                            set: { newValue in
                                if newValue >= 0.99 {
                                    exitFromMaxVocal(player: player)
                                } else {
                                    player.setKaraokeVocalLevel(Float(newValue))
                                }
                            }
                        ),
                        in: 0...1
                    )
                    .accessibilityLabel("ui.karaoke.vocal_level")
                    .accessibilityValue(statusLabel(for: player))
                } else {
                    Button {
                        handleCollapsedTap(player: player)
                    } label: {
                        Text("ui.karaoke.title")
                    }
                    .accessibilityLabel("ui.karaoke.title")
                    .accessibilityValue(statusLabel(for: player))
                }
            }
    }

    @ViewBuilder
    private func capsuleSurface(player: PlayerStore) -> some View {
        let activeLevel = dragLevel ?? CGFloat(min(max(player.karaokeVocalLevel, 0), 1))
        let fillHeight = isExpanded
            ? currentHeight * activeLevel
            : (player.isKaraokeEnabled ? buttonSize : 0)

        let layeredContent = ZStack(alignment: .bottom) {
            Color.white.opacity(isExpanded ? 0.10 : 0.0)

            KaraokeSingGlyph(size: iconSize)
                .foregroundStyle(.white.opacity(player.isKaraokeEnabled && player.karaokeStatus.isPreparing ? 0.72 : 0.94))
                .frame(width: buttonSize, height: buttonSize)

            ZStack(alignment: .bottom) {
                Color.white.opacity(0.95)
                KaraokeSingGlyph(size: iconSize)
                    .foregroundStyle(Color.black.opacity(0.68))
                    .frame(width: buttonSize, height: buttonSize)
            }
            .mask(alignment: .bottom) {
                Rectangle()
                    .frame(height: max(0, fillHeight))
            }
            .allowsHitTesting(false)
        }
        .frame(width: buttonSize, height: currentHeight, alignment: .bottom)
        .clipShape(.capsule)
        .overlay {
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.45),
                            .white.opacity(0.14),
                            .white.opacity(0.22),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
                .allowsHitTesting(false)
        }

        if #available(macOS 26.0, *) {
            layeredContent
                .glassEffect(.clear.interactive(), in: .capsule)
        } else {
            layeredContent
                .background(.ultraThinMaterial, in: .capsule)
        }
    }

    private func statusLabel(for player: PlayerStore) -> String {
        guard player.isKaraokeEnabled else {
            return L10n.string("ui.karaoke.title")
        }
        switch player.karaokeStatus {
        case .preparing(let progress):
            if let progress {
                return L10n.percent(progress)
            }
            return L10n.string("ui.karaoke.preparing")
        case .unavailable:
            return L10n.string("ui.karaoke.unavailable")
        case .idle, .active:
            return L10n.percent(Double(player.karaokeVocalLevel))
        }
    }

    private var animation: Animation? {
        reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.82)
    }

    private func handleCollapsedTap(player: PlayerStore) {
        if !player.isKaraokeEnabled {
            player.enableKaraoke()
        }
        withAnimation(animation) {
            isExpanded = true
        }
        if !isHovering { scheduleAutoCollapse() }
    }

    private func exitFromMaxVocal(player: PlayerStore) {
        cancelCollapseTimer()
        withAnimation(animation) {
            isExpanded = false
        }
        player.exitKaraokeFromMaxVocal()
    }

    private func scheduleAutoCollapse() {
        cancelCollapseTimer()
        collapseTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, !isDragging, !isHovering else { return }
            withAnimation(animation) {
                isExpanded = false
            }
        }
    }

    private func cancelCollapseTimer() {
        collapseTask?.cancel()
        collapseTask = nil
    }
}

/// Compact Sing button with a horizontal vocal slider popover for DesktopBottomPlayer.
struct DesktopBottomBarKaraokeButton: View {
    @Environment(DesktopAppModel.self) private var model
    @State private var isPresented = false

    var body: some View {
        let player = model.player

        Button {
            isPresented.toggle()
        } label: {
            KaraokeSingGlyph(size: 16)
                .foregroundStyle(player.isKaraokeEnabled ? Color.red : Color.primary)
                .frame(width: DesktopBottomPlayerMetrics.trailingControlWidth, height: 36)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(!player.isKaraokeAvailableForCurrentSong)
        .help(L10n.string("ui.karaoke.title"))
        .accessibilityLabel("ui.karaoke.title")
        .popover(isPresented: $isPresented, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(
                    "ui.karaoke.title",
                    isOn: Binding(
                        get: { player.isKaraokeEnabled },
                        set: { enabled in
                            if enabled {
                                player.enableKaraoke()
                            } else {
                                player.setKaraokeEnabled(false)
                            }
                        }
                    )
                )
                .toggleStyle(.switch)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("ui.karaoke.vocal_level")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(L10n.percent(Double(player.karaokeVocalLevel)))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Slider(
                        value: Binding(
                            get: { Double(player.karaokeVocalLevel) },
                            set: { player.setKaraokeVocalLevel(Float($0)) }
                        ),
                        in: 0...1,
                        onEditingChanged: { editing in
                            if !editing && player.karaokeVocalLevel >= 0.99 {
                                player.exitKaraokeFromMaxVocal()
                            }
                        }
                    )
                }

                if player.isKaraokeEnabled {
                    switch player.karaokeStatus {
                    case .preparing(let progress):
                        if let progress {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("ui.karaoke.preparing")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(L10n.percent(progress))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                ProgressView(value: min(max(progress, 0), 1))
                                    .progressViewStyle(.linear)
                            }
                        } else {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("ui.karaoke.preparing")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    case .unavailable:
                        Text("ui.karaoke.unavailable")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    case .idle, .active:
                        EmptyView()
                    }
                }
            }
            .padding(14)
            .frame(width: 220)
        }
    }
}
