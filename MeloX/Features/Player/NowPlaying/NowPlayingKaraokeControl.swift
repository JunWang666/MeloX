import SwiftUI
import UIKit

/// Apple Music Sing-style morphing vocal level control for iOS and iPadOS Now Playing.
/// Reserves a compact `buttonSize × buttonSize` slot and expands upward from a circular
/// button into a full-bleed vertical glass capsule slider when active.
struct NowPlayingKaraokeControl: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PlayerStore.self) private var player
    #if DEBUG
    @Environment(\.previewKaraokeControlExpanded) private var previewKaraokeControlExpanded
    #endif

    var usesGlassSurface = false
    var buttonSize: CGFloat = 44

    @State private var isExpanded = false
    @State private var isDragging = false
    @State private var dragLevel: CGFloat?
    @State private var lastBoundaryHit: Int?
    @State private var collapseTask: Task<Void, Never>?

    private let expandedHeight: CGFloat = 148

    private var iconSize: CGFloat {
        buttonSize >= 40 ? 19 : 17
    }

    private var currentHeight: CGFloat {
        isExpanded ? expandedHeight : buttonSize
    }

    private var activeLevel: CGFloat {
        dragLevel ?? CGFloat(min(max(player.karaokeVocalLevel, 0), 1))
    }

    private var fillHeight: CGFloat {
        if isExpanded {
            return currentHeight * activeLevel
        }
        return player.isKaraokeEnabled ? buttonSize : 0
    }

    var body: some View {
        Color.clear
            .frame(width: buttonSize, height: buttonSize)
            .overlay(alignment: .bottom) {
                morphingControl
            }
            .zIndex(isExpanded ? 20 : 0)
            #if DEBUG
            .onAppear {
                if previewKaraokeControlExpanded {
                    isExpanded = true
                }
            }
            #endif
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

    private var morphingControl: some View {
        capsuleSurface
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
                        triggerBoundaryHaptic(for: normalized)
                        player.setKaraokeVocalLevel(Float(normalized))
                    }
                    .onEnded { value in
                        if !isExpanded {
                            handleCollapsedTap()
                            return
                        }
                        if isDragging {
                            let finalLevel = dragLevel ?? CGFloat(player.karaokeVocalLevel)
                            isDragging = false
                            dragLevel = nil
                            lastBoundaryHit = nil
                            if finalLevel >= 0.99 {
                                exitFromMaxVocal()
                            } else {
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
                                    exitFromMaxVocal()
                                } else {
                                    triggerBoundaryHaptic(for: normalized)
                                    player.setKaraokeVocalLevel(Float(normalized))
                                    scheduleAutoCollapse()
                                }
                            }
                        }
                    }
            )
            .accessibilityRepresentation {
                if isExpanded {
                    Slider(
                        value: Binding(
                            get: { Double(player.karaokeVocalLevel) },
                            set: { newValue in
                                if newValue >= 0.99 {
                                    exitFromMaxVocal()
                                } else {
                                    player.setKaraokeVocalLevel(Float(newValue))
                                }
                            }
                        ),
                        in: 0...1
                    )
                    .accessibilityLabel("ui.karaoke.vocal_level")
                    .accessibilityValue(accessibilityValue)
                } else {
                    Button {
                        handleCollapsedTap()
                    } label: {
                        Text("ui.karaoke.title")
                    }
                    .accessibilityLabel("ui.karaoke.title")
                    .accessibilityValue(accessibilityValue)
                    .accessibilityHint(
                        player.isKaraokeEnabled
                            ? L10n.string("ui.karaoke.disable")
                            : L10n.string("ui.karaoke.enable")
                    )
                }
            }
    }

    @ViewBuilder
    private var capsuleSurface: some View {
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

        if usesGlassSurface {
            layeredContent
                .glassEffect(.clear.interactive(), in: .capsule)
        } else {
            layeredContent
                .background(.ultraThinMaterial, in: .capsule)
        }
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

    private func handleCollapsedTap() {
        if !player.isKaraokeEnabled {
            player.enableKaraoke()
        }
        withAnimation(animation) {
            isExpanded = true
        }
        scheduleAutoCollapse()
    }

    private func exitFromMaxVocal() {
        cancelCollapseTimer()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(animation) {
            isExpanded = false
        }
        player.exitKaraokeFromMaxVocal()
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
        else if value >= 0.99 { boundary = 100 }
        else { boundary = nil }

        guard let boundary, lastBoundaryHit != boundary else {
            if boundary == nil { lastBoundaryHit = nil }
            return
        }
        lastBoundaryHit = boundary
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
