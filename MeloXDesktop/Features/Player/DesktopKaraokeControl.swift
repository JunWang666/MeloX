import SwiftUI

/// Floating Apple Music Sing-style vertical vocal control for Desktop Now Playing.
struct DesktopNowPlayingKaraokeControl: View {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isExpanded = false
    @State private var isDragging = false
    @State private var isHovering = false
    @State private var collapseTask: Task<Void, Never>?

    private let buttonSize: CGFloat = 36
    private let expandedHeight: CGFloat = 148
    private let trackHeight: CGFloat = 96

    var body: some View {
        let player = model.player

        Color.clear
            .frame(width: buttonSize, height: buttonSize)
            .overlay(alignment: .bottom) {
                ZStack(alignment: .leading) {
                    if isDragging || (isExpanded && player.isKaraokeEnabled) {
                        Text(statusLabel(for: player))
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.black.opacity(0.55), in: .capsule)
                            .fixedSize()
                            .offset(x: -56, y: -(expandedHeight - buttonSize) * 0.45)
                            .transition(.opacity)
                            .allowsHitTesting(false)
                    }

                    surfacedCapsule(player: player)
                        .frame(
                            width: buttonSize,
                            height: isExpanded ? expandedHeight : buttonSize,
                            alignment: .bottom
                        )
                }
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
                    withAnimation(animation) {
                        isExpanded = false
                    }
                }
            }
            .onDisappear {
                cancelCollapseTimer()
            }
    }

    @ViewBuilder
    private func surfacedCapsule(player: PlayerStore) -> some View {
        let content = VStack(spacing: 0) {
            if isExpanded {
                verticalSlider(player: player)
                    .frame(width: buttonSize, height: expandedHeight - buttonSize)
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .bottom)))
            }
            micButton(player: player)
        }

        if #available(macOS 26.0, *) {
            content
                .glassEffect(.clear.interactive(), in: .capsule)
        } else {
            content
                .background(.ultraThinMaterial, in: .capsule)
                .overlay {
                    Capsule()
                        .stroke(.white.opacity(0.32), lineWidth: 0.75)
                        .allowsHitTesting(false)
                }
        }
    }

    private func verticalSlider(player: PlayerStore) -> some View {
        let level = CGFloat(min(max(player.karaokeVocalLevel, 0), 1))

        return VStack(spacing: 0) {
            Spacer(minLength: 8)
            ZStack(alignment: .bottom) {
                Capsule()
                    .fill(.white.opacity(0.25))
                    .frame(width: 7, height: trackHeight)

                Capsule()
                    .fill(.white)
                    .frame(width: 7, height: max(7, trackHeight * level))
            }
            .frame(width: buttonSize, height: trackHeight)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        cancelCollapseTimer()
                        isDragging = true
                        let normalized = 1 - min(max(value.location.y / trackHeight, 0), 1)
                        player.setKaraokeVocalLevel(Float(normalized))
                    }
                    .onEnded { _ in
                        isDragging = false
                        if !isHovering { scheduleAutoCollapse() }
                    }
            )
            .accessibilityRepresentation {
                Slider(
                    value: Binding(
                        get: { Double(player.karaokeVocalLevel) },
                        set: { player.setKaraokeVocalLevel(Float($0)) }
                    ),
                    in: 0...1
                )
                .accessibilityLabel("ui.karaoke.vocal_level")
            }
            Spacer(minLength: 4)
        }
    }

    private func micButton(player: PlayerStore) -> some View {
        Button {
            handleMicTap(player: player)
        } label: {
            ZStack {
                if player.isKaraokeEnabled && player.karaokeStatus.isPreparing {
                    if let progress = player.karaokeStatus.preparationProgress {
                        Image(systemName: "music.mic")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.black.opacity(0.82))
                        Circle()
                            .stroke(.black.opacity(0.18), lineWidth: 2)
                            .padding(5)
                        Circle()
                            .trim(from: 0, to: CGFloat(min(max(progress, 0.04), 1)))
                            .stroke(.black.opacity(0.82), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .padding(5)
                    } else {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.75)
                    }
                } else {
                    Image(systemName: "music.mic")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(
                            player.isKaraokeEnabled
                                ? .black.opacity(0.82)
                                : .white
                        )
                }
            }
            .frame(width: buttonSize, height: buttonSize)
            .background {
                if player.isKaraokeEnabled {
                    Circle()
                        .fill(.white.opacity(0.9))
                        .padding(3)
                }
            }
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(L10n.string("ui.karaoke.title"))
        .accessibilityLabel("ui.karaoke.title")
        .accessibilityValue(statusLabel(for: player))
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
        reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.84)
    }

    private func handleMicTap(player: PlayerStore) {
        if !player.isKaraokeEnabled {
            if player.karaokeVocalLevel >= 0.99 {
                player.setKaraokeVocalLevel(KaraokeVocalConfiguration.defaultActiveVocalLevel)
            } else {
                player.setKaraokeEnabled(true)
            }
            withAnimation(animation) {
                isExpanded = true
            }
            if !isHovering { scheduleAutoCollapse() }
        } else if isExpanded {
            cancelCollapseTimer()
            withAnimation(animation) {
                isExpanded = false
            }
            player.setKaraokeEnabled(false)
        } else {
            withAnimation(animation) {
                isExpanded = true
            }
            if !isHovering { scheduleAutoCollapse() }
        }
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
            ZStack {
                if player.isKaraokeEnabled, let progress = player.karaokeStatus.preparationProgress {
                    Image(systemName: "music.mic")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.red)
                    Circle()
                        .stroke(Color.red.opacity(0.22), lineWidth: 1.8)
                        .frame(width: 24, height: 24)
                    Circle()
                        .trim(from: 0, to: CGFloat(min(max(progress, 0.04), 1)))
                        .stroke(Color.red, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 24, height: 24)
                } else {
                    Image(systemName: "music.mic")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(player.isKaraokeEnabled ? Color.red : Color.primary)
                }
            }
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
                        set: { player.setKaraokeEnabled($0) }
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
                        in: 0...1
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
