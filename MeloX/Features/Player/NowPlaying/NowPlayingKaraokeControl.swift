import SwiftUI
import UIKit

/// Apple Music Sing-style vocal level control for iOS and iPadOS Now Playing.
/// Reserves a compact 44×44 layout slot and expands a floating vertical vocal
/// slider upward when active so surrounding controls never shift.
struct NowPlayingKaraokeControl: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PlayerStore.self) private var player

    var usesGlassSurface = false

    @State private var isExpanded = false
    @State private var isDragging = false
    @State private var lastBoundaryHit: Int?
    @State private var collapseTask: Task<Void, Never>?

    private let buttonSize: CGFloat = 44
    private let expandedHeight: CGFloat = 160
    private let trackHeight: CGFloat = 104

    var body: some View {
        Color.clear
            .frame(width: buttonSize, height: buttonSize)
            .overlay(alignment: .bottom) {
                controlBody
            }
            .zIndex(isExpanded ? 20 : 0)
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

    private var controlBody: some View {
        ZStack(alignment: .leading) {
            if isDragging || (isExpanded && player.isKaraokeEnabled && player.karaokeStatus.isPreparing) {
                Text(floatingStatusLabel)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.52), in: .capsule)
                    .fixedSize()
                    .offset(x: -54, y: -(expandedHeight - buttonSize) * 0.45)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }

            capsuleContainer
                .frame(
                    width: buttonSize,
                    height: isExpanded ? expandedHeight : buttonSize,
                    alignment: .bottom
                )
        }
    }

    @ViewBuilder
    private var capsuleContainer: some View {
        let content = VStack(spacing: 0) {
            if isExpanded {
                verticalSlider
                    .frame(width: buttonSize, height: expandedHeight - buttonSize)
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .bottom)))
            }

            micButton
        }

        if usesGlassSurface {
            content
                .glassEffect(
                    player.isKaraokeEnabled
                        ? .regular.interactive()
                        : .clear.interactive(),
                    in: .capsule
                )
        } else {
            content
                .background(
                    (player.isKaraokeEnabled && !isExpanded)
                        ? AnyShapeStyle(.white.opacity(0.9))
                        : AnyShapeStyle(.ultraThinMaterial),
                    in: .capsule
                )
                .overlay {
                    Capsule()
                        .stroke(.white.opacity(player.isKaraokeEnabled ? 0.34 : 0.16), lineWidth: 0.65)
                        .allowsHitTesting(false)
                }
        }
    }

    private var verticalSlider: some View {
        let level = CGFloat(min(max(player.karaokeVocalLevel, 0), 1))

        return VStack(spacing: 0) {
            Spacer(minLength: 10)
            ZStack(alignment: .bottom) {
                Capsule()
                    .fill(.white.opacity(0.24))
                    .frame(width: 8, height: trackHeight)

                Capsule()
                    .fill(.white)
                    .frame(width: 8, height: max(8, trackHeight * level))
            }
            .frame(width: buttonSize, height: trackHeight)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        cancelCollapseTimer()
                        isDragging = true
                        let normalized = 1 - min(max(value.location.y / trackHeight, 0), 1)
                        triggerBoundaryHaptic(for: normalized)
                        player.setKaraokeVocalLevel(Float(normalized))
                    }
                    .onEnded { _ in
                        isDragging = false
                        lastBoundaryHit = nil
                        scheduleAutoCollapse()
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

    private var micButton: some View {
        Button {
            handleMicTap()
        } label: {
            ZStack {
                if player.isKaraokeEnabled && player.karaokeStatus.isPreparing {
                    if let progress = player.karaokeStatus.preparationProgress {
                        Image(systemName: "music.mic")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(micForeground)
                        Circle()
                            .stroke(micForeground.opacity(0.2), lineWidth: 2.2)
                            .padding(5)
                        Circle()
                            .trim(from: 0, to: CGFloat(min(max(progress, 0.04), 1)))
                            .stroke(micForeground, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .padding(5)
                    } else {
                        ProgressView()
                            .tint(micForeground)
                            .scaleEffect(0.75)
                    }
                } else {
                    Image(systemName: "music.mic")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(micForeground)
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
        .accessibilityLabel("ui.karaoke.title")
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(
            player.isKaraokeEnabled
                ? L10n.string("ui.karaoke.disable")
                : L10n.string("ui.karaoke.enable")
        )
    }

    private var floatingStatusLabel: String {
        if !isDragging, case .preparing(let progress) = player.karaokeStatus {
            if let progress {
                return L10n.percent(progress)
            }
            return L10n.string("ui.karaoke.preparing")
        }
        return L10n.percent(Double(player.karaokeVocalLevel))
    }

    private var micForeground: Color {
        player.isKaraokeEnabled ? .black.opacity(0.82) : .white
    }

    private var accessibilityValue: String {
        guard player.isKaraokeEnabled else {
            return L10n.string("ui.karaoke.disable")
        }
        switch player.karaokeStatus {
        case .preparing(let progress):
            if let progress {
                return "\(L10n.string("ui.karaoke.preparing")) \(L10n.percent(progress))"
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

    private func handleMicTap() {
        if !player.isKaraokeEnabled {
            if player.karaokeVocalLevel >= 0.99 {
                player.setKaraokeVocalLevel(KaraokeVocalConfiguration.defaultActiveVocalLevel)
            } else {
                player.setKaraokeEnabled(true)
            }
            withAnimation(animation) {
                isExpanded = true
            }
            scheduleAutoCollapse()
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
            scheduleAutoCollapse()
        }
    }

    private func scheduleAutoCollapse() {
        cancelCollapseTimer()
        collapseTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, !isDragging else { return }
            withAnimation(animation) {
                isExpanded = false
            }
        }
    }

    private func cancelCollapseTimer() {
        collapseTask?.cancel()
        collapseTask = nil
    }

    private func triggerBoundaryHaptic(for value: CGFloat) {
        let boundary: Int?
        if value <= 0.005 { boundary = 0 }
        else if value >= 0.995 { boundary = 100 }
        else { boundary = nil }

        guard let boundary, lastBoundaryHit != boundary else {
            if boundary == nil { lastBoundaryHit = nil }
            return
        }
        lastBoundaryHit = boundary
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
