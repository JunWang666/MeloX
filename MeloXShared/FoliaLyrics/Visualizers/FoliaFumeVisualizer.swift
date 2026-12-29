import CoreGraphics
import SwiftUI

/// 浮名 (Fume): Full-song editorial/article typographic world with a critically-damped
/// virtual camera tracking the active printing grapheme and continuously splicing
/// the upcoming song directly below behind an inline crisp cover divider.
struct FoliaFumeVisualizer: View {
    let input: FoliaVisualizerInput

    @State private var camera = CameraState()

    struct Metrics: Equatable {
        let baseSize: Double
        let maxWorldWidth: Double
        let dividerWidth: Double
        let coverSize: Double
        let dividerTopGap: Double
        let dividerHeight: Double
        let dividerBottomGap: Double
        let emptySectionHeight: Double
        let focusX: Double

        static let marginX: Double = -26
    }

    struct DividerFrame: Equatable {
        let topY: Double
        let centerY: Double
        let bottomY: Double
        let width: Double
        let coverSize: Double
        let focusX: Double
    }

    struct PreviousTrackSnapshot {
        let document: FoliaLyricDocument
        let coverImage: CGImage?
        let palette: FoliaThemePalette
    }

    struct LayoutKey: Equatable {
        let songID: Int
        let lineCount: Int
        let upcomingSongID: Int?
        let upcomingLineCount: Int
        let widthBucket: Int
        let fontScaleBucket: Int
        let prefersSerif: Bool
    }

    struct ArticleBlock {
        let line: FoliaLine
        let x: Double
        let y: Double
        let width: Double
        let height: Double
        let fontSize: Double
        let isHero: Bool
        let indexLabel: String
        let alignment: Alignment
        let glyphOffsets: [Double]

        enum Alignment {
            case leading, center, trailing
        }
    }

    struct SectionLayout {
        let songID: Int
        let blocks: [ArticleBlock]
        let contentHeight: Double
        let bounds: CGRect
    }

    struct StreamLayout {
        let metrics: Metrics
        let currentSection: SectionLayout
        let leadingDivider: DividerFrame
        let previousSection: SectionLayout?
        let previousOriginY: Double?
        let previousDivider: DividerFrame?
        let upcomingDivider: DividerFrame?
        let upcomingSection: SectionLayout?
        let upcomingOriginY: Double?
        let railTopY: Double
        let railBottomY: Double
    }

    final class CameraState {
        var x: Double = 0
        var y: Double = 0
        var scale: Double = 1.0
        var vx: Double = 0
        var vy: Double = 0
        var vScale: Double = 0
        var lastVisualTime: Double?
        var cachedKey: LayoutKey?
        var cachedStream: StreamLayout?
        var lastCurrentDocument: FoliaLyricDocument?
        var lastCurrentCoverImage: CGImage?
        var lastCurrentPalette: FoliaThemePalette?
        var cachedUpcomingSongID: Int?
        var cachedUpcomingOriginY: Double?
        var previousTrack: PreviousTrackSnapshot?
    }

    // MARK: - Pure Geometry Helpers (shared with unit tests)

    static func computeMetrics(size: CGSize, fontScale: Double) -> Metrics {
        let baseSize = Double(min(max(min(size.width, size.height) * 0.056, 22), 40)) * fontScale
        let isNarrow = size.width < 600
        let maxWorldWidth: Double
        if isNarrow {
            maxWorldWidth = max(Double(size.width) - 86, 196)
        } else {
            maxWorldWidth = max(Double(size.width) * 0.72, 220)
        }
        let dividerWidth = min(maxWorldWidth, 560)
        let coverSize = isNarrow
            ? min(max(baseSize * 2.55, 68), 88)
            : min(max(baseSize * 2.75, 76), 108)
        let dividerTopGap = max(baseSize * 1.9, 56)
        let dividerHeight = coverSize + 36
        let dividerBottomGap = max(baseSize * 1.15, 34)
        let emptySectionHeight = max(baseSize * 1.5, 44)
        let visualContentLeft = Metrics.marginX - 24
        let focusX = isNarrow
            ? (visualContentLeft + dividerWidth) * 0.5
            : dividerWidth * 0.48
        return Metrics(
            baseSize: baseSize,
            maxWorldWidth: maxWorldWidth,
            dividerWidth: dividerWidth,
            coverSize: coverSize,
            dividerTopGap: dividerTopGap,
            dividerHeight: dividerHeight,
            dividerBottomGap: dividerBottomGap,
            emptySectionHeight: emptySectionHeight,
            focusX: focusX
        )
    }

    static func makeLeadingDivider(forOriginY originY: Double, metrics: Metrics) -> DividerFrame {
        let bottomY = originY - metrics.dividerBottomGap
        let topY = bottomY - metrics.dividerHeight
        return DividerFrame(
            topY: topY,
            centerY: topY + metrics.dividerHeight * 0.5,
            bottomY: bottomY,
            width: metrics.dividerWidth,
            coverSize: metrics.coverSize,
            focusX: metrics.focusX
        )
    }

    static func makeUpcomingDivider(afterContentHeight contentHeight: Double, metrics: Metrics) -> DividerFrame {
        let topY = contentHeight + metrics.dividerTopGap
        return DividerFrame(
            topY: topY,
            centerY: topY + metrics.dividerHeight * 0.5,
            bottomY: topY + metrics.dividerHeight,
            width: metrics.dividerWidth,
            coverSize: metrics.coverSize,
            focusX: metrics.focusX
        )
    }

    static func upcomingOriginY(afterContentHeight contentHeight: Double, metrics: Metrics) -> Double {
        contentHeight + metrics.dividerTopGap + metrics.dividerHeight + metrics.dividerBottomGap
    }

    /// Recomputes `camera.y` in the new track's local frame so every world coordinate stays
    /// pixel-identical across a natural track advance when already near the divider.
    static func rebasedCameraY(
        oldCameraY: Double,
        oldUpcomingOriginY: Double,
        maxSeamlessDistance: Double = 900,
        manualJumpApproach: Double = 360
    ) -> (y: Double, shouldResetVelocity: Bool) {
        let distanceToUpcoming = oldUpcomingOriginY - oldCameraY
        if distanceToUpcoming <= maxSeamlessDistance {
            return (oldCameraY - oldUpcomingOriginY, false)
        }
        return (-min(max(distanceToUpcoming, 0), manualJumpApproach), true)
    }

    static func buildSectionLayout(
        document: FoliaLyricDocument,
        metrics: Metrics,
        fontScale: Double,
        prefersSerif: Bool,
        trailingBlockLimit: Int? = nil
    ) -> SectionLayout {
        _ = prefersSerif
        let allLines = document.lines
        let startIdx: Int
        if let trailingBlockLimit, allLines.count > trailingBlockLimit {
            startIdx = allLines.count - trailingBlockLimit
        } else {
            startIdx = 0
        }

        guard startIdx < allLines.count else {
            return SectionLayout(
                songID: document.songID,
                blocks: [],
                contentHeight: metrics.emptySectionHeight,
                bounds: CGRect(x: 0, y: 0, width: metrics.dividerWidth, height: metrics.emptySectionHeight)
            )
        }

        let baseSize = metrics.baseSize
        let maxWorldWidth = metrics.maxWorldWidth
        var blocks: [ArticleBlock] = []
        blocks.reserveCapacity(allLines.count - startIdx)

        var cursorY: Double = 0
        var minX = Double.infinity
        var maxX = -Double.infinity
        var minY = Double.infinity
        var maxY = -Double.infinity

        for idx in startIdx..<allLines.count {
            let line = allLines[idx]
            let isHero = line.isChorus || (line.text.count <= 8 && line.hasReadableText)
            var fontSize = isHero ? baseSize * 1.32 : baseSize
            let rawW = Double(FoliaTextMetrics.estimatedWidth(of: line.text, fontSize: CGFloat(fontSize)))
            if rawW > maxWorldWidth {
                fontSize *= maxWorldWidth / rawW
            }

            let widths = line.graphemes.map { Double(FoliaTextMetrics.estimatedWidth(of: $0.text, fontSize: CGFloat(fontSize))) }
            let width = max(widths.reduce(0, +), fontSize)
            let height = fontSize * 1.48

            let alignSeed = FoliaDeterministicRandom.unit(line.seed ^ 0x4B)
            let alignment: ArticleBlock.Alignment = isHero
                ? .center
                : (alignSeed < 0.62 ? .leading : (alignSeed < 0.86 ? .center : .trailing))

            let centerX: Double
            switch alignment {
            case .leading:
                centerX = width * 0.5
            case .center:
                centerX = max(maxWorldWidth * 0.45, width * 0.5)
            case .trailing:
                centerX = max(maxWorldWidth * 0.86 - width * 0.5, width * 0.5)
            }

            let blockY = cursorY + height * 0.5
            blocks.append(
                ArticleBlock(
                    line: line,
                    x: centerX,
                    y: blockY,
                    width: width,
                    height: height,
                    fontSize: fontSize,
                    isHero: isHero,
                    indexLabel: String(format: "%02d", idx + 1),
                    alignment: alignment,
                    glyphOffsets: widths
                )
            )

            minX = min(minX, centerX - width * 0.5)
            maxX = max(maxX, centerX + width * 0.5)
            minY = min(minY, blockY - height * 0.5)
            maxY = max(maxY, blockY + height * 0.5)

            let isLast = idx + 1 == allLines.count
            if isLast {
                cursorY += height
            } else {
                let sectionGap = (allLines[idx + 1].startTime - line.endTime > 2.4) ? height * 0.85 : 0
                cursorY += height + (isHero ? 26 : 16) + sectionGap
            }
        }

        let contentHeight = max(cursorY, metrics.emptySectionHeight)
        let bounds = minX.isFinite
            ? CGRect(x: minX, y: minY, width: max(maxX - minX, 1), height: max(maxY - minY, 1))
            : CGRect(x: 0, y: 0, width: metrics.dividerWidth, height: contentHeight)
        return SectionLayout(
            songID: document.songID,
            blocks: blocks,
            contentHeight: contentHeight,
            bounds: bounds
        )
    }

    static func buildStreamLayout(
        currentDocument: FoliaLyricDocument,
        previousDocument: FoliaLyricDocument?,
        upcomingDocument: FoliaLyricDocument?,
        size: CGSize,
        fontScale: Double,
        prefersSerif: Bool
    ) -> StreamLayout {
        let metrics = computeMetrics(size: size, fontScale: fontScale)
        let currentSection = buildSectionLayout(
            document: currentDocument,
            metrics: metrics,
            fontScale: fontScale,
            prefersSerif: prefersSerif
        )
        let leadingDivider = makeLeadingDivider(forOriginY: 0, metrics: metrics)

        let previousSection: SectionLayout?
        let previousOriginY: Double?
        let previousDivider: DividerFrame?
        if let previousDocument, previousDocument.songID != currentDocument.songID {
            let section = buildSectionLayout(
                document: previousDocument,
                metrics: metrics,
                fontScale: fontScale,
                prefersSerif: prefersSerif,
                trailingBlockLimit: 14
            )
            let prevBottomY = leadingDivider.topY - metrics.dividerTopGap
            let originY = prevBottomY - section.contentHeight
            previousSection = section
            previousOriginY = originY
            previousDivider = makeLeadingDivider(forOriginY: originY, metrics: metrics)
        } else {
            previousSection = nil
            previousOriginY = nil
            previousDivider = nil
        }

        let upcomingDivider: DividerFrame?
        let upcomingSection: SectionLayout?
        let nextOriginY: Double?
        if let upcomingDocument, upcomingDocument.songID != currentDocument.songID {
            upcomingDivider = makeUpcomingDivider(afterContentHeight: currentSection.contentHeight, metrics: metrics)
            let originY = upcomingOriginY(afterContentHeight: currentSection.contentHeight, metrics: metrics)
            upcomingSection = buildSectionLayout(
                document: upcomingDocument,
                metrics: metrics,
                fontScale: fontScale,
                prefersSerif: prefersSerif
            )
            nextOriginY = originY
        } else {
            upcomingDivider = nil
            upcomingSection = nil
            nextOriginY = nil
        }

        let railTopY = (previousDivider?.topY ?? previousOriginY ?? leadingDivider.topY) - 40
        let railBottomY: Double
        if let upcomingSection, let nextOriginY {
            railBottomY = nextOriginY + upcomingSection.contentHeight + 40
        } else if let upcomingDivider {
            railBottomY = upcomingDivider.bottomY + 40
        } else {
            railBottomY = currentSection.contentHeight + 40
        }

        return StreamLayout(
            metrics: metrics,
            currentSection: currentSection,
            leadingDivider: leadingDivider,
            previousSection: previousSection,
            previousOriginY: previousOriginY,
            previousDivider: previousDivider,
            upcomingDivider: upcomingDivider,
            upcomingSection: upcomingSection,
            upcomingOriginY: nextOriginY,
            railTopY: railTopY,
            railBottomY: railBottomY
        )
    }

    // MARK: - View Body

    var body: some View {
        Canvas { context, size in
            guard size.width > 20, size.height > 20 else { return }
            let hasCurrentMetadata = !input.document.songTitle.isEmpty || input.artworkURL != nil || input.crispCoverImage != nil
            guard !input.document.lines.isEmpty || hasCurrentMetadata else { return }

            let stream = resolveStreamLayout(size: size)
            let playTime = input.playbackTime
            let upcoming = input.upcomingChapter
            let upcomingPalette = upcoming?.palette ?? input.palette
            let upcomingDoc = upcoming?.document
            let incomingTime = upcoming?.estimatedIncomingPlaybackTime
            let autoMixProgress = upcoming?.autoMixProgress

            let currentBlocks = stream.currentSection.blocks
            let firstReadableBlock = currentBlocks.first(where: { $0.line.hasReadableText })
            let lastReadableIndex = currentBlocks.lastIndex(where: { $0.line.hasReadableText })
            let lastReadableBlock = lastReadableIndex.map { currentBlocks[$0] }
            let hasFinishedLastLine: Bool = {
                guard let lastReadableBlock else { return true }
                return playTime >= lastReadableBlock.line.endTime + 0.35
            }()

            let upcomingFirstReadableStart = stream.upcomingSection?.blocks.first(where: { $0.line.hasReadableText })?.line.startTime
            let incomingVocalsActive: Bool = {
                guard stream.upcomingSection != nil,
                      !(stream.upcomingSection?.blocks.isEmpty ?? true),
                      let incomingTime,
                      let upcomingFirstReadableStart else {
                    return false
                }
                return incomingTime >= upcomingFirstReadableStart - 0.35
                    && (hasFinishedLastLine || (autoMixProgress ?? 0) >= 0.42)
            }()

            let upcomingRuntime: FoliaRuntimeState? = {
                guard incomingVocalsActive, let upcomingDoc, let incomingTime else { return nil }
                return FoliaRuntimeState.resolve(document: upcomingDoc, at: incomingTime)
            }()

            let targetX: Double
            let targetY: Double
            let targetScale: Double
            let smoothTime: Double
            let isOverview: Bool
            var leadingEmphasis: Double = 0.25
            var upcomingEmphasis: Double = 0.22
            let isNarrow = size.width < 600

            if incomingVocalsActive,
               let upcomingSection = stream.upcomingSection,
               let upcomingOriginY = stream.upcomingOriginY,
               let incomingTime {
                isOverview = false
                let activeIdx = min(max(upcomingRuntime?.activeIndex ?? 0, 0), upcomingSection.blocks.count - 1)
                let block = upcomingSection.blocks[activeIdx]
                let printedProgress = FoliaDeterministicRandom.clamped(
                    (incomingTime - block.line.startTime) / max(block.line.duration, 0.2),
                    to: 0...1
                )
                let localStartX = block.x - block.width * 0.5
                let rawTargetX = block.alignment == .center
                    ? block.x + (printedProgress - 0.5) * block.width * 0.28
                    : localStartX + block.width * printedProgress * 0.62 + block.width * 0.16
                let baseTargetScale = isNarrow ? (block.isHero ? 1.04 : 0.98) : (block.isHero ? 1.18 : 1.05)
                targetScale = baseTargetScale * (1.0 + input.audio.beatPulse * 0.025)
                targetX = isNarrow
                    ? clampedHorizontalCameraX(rawTargetX, size: size, scale: targetScale, metrics: stream.metrics)
                    : rawTargetX
                targetY = upcomingOriginY + block.y
                smoothTime = 0.40 / input.intensity.cameraExcursionScale
                upcomingEmphasis = 0.90
            } else if currentBlocks.isEmpty {
                isOverview = false
                if let upcomingDivider = stream.upcomingDivider, (autoMixProgress ?? 0) >= 0.50 {
                    targetScale = isNarrow ? 0.98 : 1.02
                    targetX = upcomingDivider.focusX
                    targetY = upcomingDivider.centerY + 24
                    smoothTime = 0.72
                    upcomingEmphasis = 1.0
                } else {
                    targetScale = isNarrow ? 0.98 : 1.04
                    targetX = stream.leadingDivider.focusX
                    targetY = stream.leadingDivider.centerY + 22
                    smoothTime = 0.55
                    leadingEmphasis = 0.95
                }
            } else if let upcomingDivider = stream.upcomingDivider,
                      let lastReadableBlock,
                      hasFinishedLastLine || ((autoMixProgress ?? 0) >= 0.30 && playTime >= lastReadableBlock.line.startTime + lastReadableBlock.line.duration * 0.65) {
                isOverview = false
                targetScale = isNarrow ? 0.98 : 1.02
                targetX = upcomingDivider.focusX
                targetY = upcomingDivider.centerY + 26
                smoothTime = 0.72
                upcomingEmphasis = 1.0
            } else if stream.upcomingDivider == nil,
                      let lastReadableBlock,
                      playTime >= lastReadableBlock.line.startTime + lastReadableBlock.line.duration * 0.55 {
                isOverview = true
                targetX = Double(stream.currentSection.bounds.midX)
                targetY = Double(stream.currentSection.bounds.midY)
                let fitX = Double(size.width * 0.80) / max(Double(stream.currentSection.bounds.width), 1)
                let fitY = Double(size.height * 0.72) / max(Double(stream.currentSection.bounds.height), 1)
                targetScale = FoliaDeterministicRandom.clamped(min(fitX, fitY), to: 0.24...1.0)
                smoothTime = 0.85
            } else if let firstReadableBlock, playTime < firstReadableBlock.line.startTime {
                isOverview = false
                let untilFirst = firstReadableBlock.line.startTime - playTime
                if untilFirst > 1.6 {
                    targetScale = isNarrow ? 0.98 : 1.02
                    targetX = stream.leadingDivider.focusX
                    targetY = stream.leadingDivider.centerY + 26
                    smoothTime = 0.58
                    leadingEmphasis = 0.98
                } else {
                    let localStartX = firstReadableBlock.x - firstReadableBlock.width * 0.5
                    let rawTargetX = firstReadableBlock.alignment == .center ? firstReadableBlock.x : localStartX + firstReadableBlock.width * 0.16
                    targetScale = isNarrow ? (firstReadableBlock.isHero ? 1.04 : 0.98) : (firstReadableBlock.isHero ? 1.16 : 1.05)
                    targetX = isNarrow
                        ? clampedHorizontalCameraX(rawTargetX, size: size, scale: targetScale, metrics: stream.metrics)
                        : rawTargetX
                    targetY = firstReadableBlock.y
                    smoothTime = 0.48
                    leadingEmphasis = 0.65
                }
            } else {
                isOverview = false
                let activeIdx = min(max(input.runtime.activeIndex ?? 0, 0), currentBlocks.count - 1)
                let block = currentBlocks[activeIdx]
                let printedProgress = FoliaDeterministicRandom.clamped(
                    (playTime - block.line.startTime) / max(block.line.duration, 0.2),
                    to: 0...1
                )
                let localStartX = block.x - block.width * 0.5
                let baseTargetX = block.alignment == .center
                    ? block.x + (printedProgress - 0.5) * block.width * 0.28
                    : localStartX + block.width * printedProgress * 0.62 + block.width * 0.16
                var baseTargetY = block.y

                if input.runtime.isInterlude,
                   activeIdx + 1 < currentBlocks.count,
                   let progress = input.runtime.interludeProgress,
                   progress > 0.65 {
                    let driftT = FoliaDeterministicRandom.easeInOutCubic((progress - 0.65) / 0.35) * 0.35
                    baseTargetY += (currentBlocks[activeIdx + 1].y - block.y) * driftT
                }

                let baseTargetScale = isNarrow ? (block.isHero ? 1.04 : 0.98) : (block.isHero ? 1.18 : 1.05)
                targetScale = baseTargetScale * (1.0 + input.audio.beatPulse * 0.025)
                targetX = isNarrow
                    ? clampedHorizontalCameraX(baseTargetX, size: size, scale: targetScale, metrics: stream.metrics)
                    : baseTargetX
                targetY = baseTargetY
                smoothTime = 0.34 / input.intensity.cameraExcursionScale
                if activeIdx == 0 {
                    leadingEmphasis = 0.62
                }
                if activeIdx + 1 >= currentBlocks.count, stream.upcomingDivider != nil {
                    upcomingEmphasis = 0.65
                }
            }

            let dt: Double
            if let last = camera.lastVisualTime {
                dt = max(0, min(input.visualTime - last, 0.12))
            } else {
                dt = 0
            }
            camera.lastVisualTime = input.visualTime

            if input.reduceMotion || dt == 0 {
                camera.x = targetX
                camera.y = targetY
                camera.scale = targetScale
                camera.vx = 0
                camera.vy = 0
                camera.vScale = 0
            } else {
                camera.x = FoliaDeterministicRandom.smoothDamp(current: camera.x, target: targetX, velocity: &camera.vx, smoothTime: smoothTime, deltaTime: dt)
                camera.y = FoliaDeterministicRandom.smoothDamp(current: camera.y, target: targetY, velocity: &camera.vy, smoothTime: smoothTime, deltaTime: dt)
                camera.scale = FoliaDeterministicRandom.smoothDamp(current: camera.scale, target: targetScale, velocity: &camera.vScale, smoothTime: smoothTime * 1.25, deltaTime: dt)
            }

            var worldCtx = context
            worldCtx.translateBy(x: size.width * 0.5, y: size.height * 0.46)
            worldCtx.scaleBy(x: camera.scale, y: camera.scale)
            worldCtx.translateBy(x: -camera.x, y: -camera.y)

            let invScale = 1.0 / max(camera.scale, 0.1)
            let halfH = Double(size.height) * 0.72 * invScale
            let minVisY = camera.y - halfH
            let maxVisY = camera.y + halfH

            // Continuous architectural left margin rail spanning previous -> current -> upcoming.
            let marginX = Metrics.marginX
            var railPath = Path()
            railPath.move(to: CGPoint(x: marginX, y: stream.railTopY))
            railPath.addLine(to: CGPoint(x: marginX, y: stream.railBottomY))
            worldCtx.stroke(railPath, with: .color(input.palette.secondaryTextColor.opacity(0.14)), lineWidth: 1)

            // 1. Previous track tail (archived smoothly above leading divider after advance)
            if let prevSnapshot = camera.previousTrack,
               let prevSection = stream.previousSection,
               let prevOriginY = stream.previousOriginY {
                if let prevDivider = stream.previousDivider {
                    drawDivider(
                        in: &worldCtx,
                        frame: prevDivider,
                        metrics: stream.metrics,
                        title: prevSnapshot.document.songTitle,
                        artist: prevSnapshot.document.artistName,
                        coverImage: prevSnapshot.coverImage,
                        palette: prevSnapshot.palette,
                        eyebrow: L10n.string("ui.player.now_playing"),
                        autoMixProgress: nil,
                        emphasis: 0.14,
                        minVisY: minVisY,
                        maxVisY: maxVisY
                    )
                }
                drawArchivedBlocks(
                    in: &worldCtx,
                    blocks: prevSection.blocks,
                    originY: prevOriginY,
                    palette: prevSnapshot.palette,
                    marginX: marginX,
                    minVisY: minVisY,
                    maxVisY: maxVisY
                )
            }

            // 2. Leading cover divider for current track
            drawDivider(
                in: &worldCtx,
                frame: stream.leadingDivider,
                metrics: stream.metrics,
                title: input.document.songTitle,
                artist: input.document.artistName,
                coverImage: input.crispCoverImage,
                palette: input.palette,
                eyebrow: L10n.string("ui.player.now_playing"),
                autoMixProgress: nil,
                emphasis: leadingEmphasis,
                minVisY: minVisY,
                maxVisY: maxVisY
            )

            // 3. Current track lyrics (or editorial breathing indicator when empty)
            if currentBlocks.isEmpty {
                drawEmptySectionIndicator(
                    in: &worldCtx,
                    metrics: stream.metrics,
                    originY: 0,
                    palette: input.palette,
                    message: input.unavailableMessage,
                    minVisY: minVisY,
                    maxVisY: maxVisY
                )
            } else {
                drawSongBlocks(
                    in: &worldCtx,
                    blocks: currentBlocks,
                    originY: 0,
                    playTime: playTime,
                    activeIndex: input.runtime.activeIndex,
                    palette: input.palette,
                    isOverview: isOverview,
                    isUpcomingPreview: false,
                    marginX: marginX,
                    minVisY: minVisY,
                    maxVisY: maxVisY
                )
            }

            // 4. Inline upcoming cover divider + spliced next-song lyrics
            if let upcomingDoc,
               let upcomingDivider = stream.upcomingDivider,
               let upcomingSection = stream.upcomingSection,
               let upcomingOriginY = stream.upcomingOriginY {
                let isAutoMix = autoMixProgress != nil
                drawDivider(
                    in: &worldCtx,
                    frame: upcomingDivider,
                    metrics: stream.metrics,
                    title: upcomingDoc.songTitle,
                    artist: upcomingDoc.artistName,
                    coverImage: upcoming?.crispCoverImage,
                    palette: upcomingPalette,
                    eyebrow: L10n.string(isAutoMix ? "ui.player.mixing" : "ui.player.up_next"),
                    autoMixProgress: autoMixProgress,
                    emphasis: upcomingEmphasis,
                    minVisY: minVisY,
                    maxVisY: maxVisY
                )

                if upcomingSection.blocks.isEmpty {
                    drawEmptySectionIndicator(
                        in: &worldCtx,
                        metrics: stream.metrics,
                        originY: upcomingOriginY,
                        palette: upcomingPalette,
                        message: nil,
                        minVisY: minVisY,
                        maxVisY: maxVisY
                    )
                } else {
                    drawSongBlocks(
                        in: &worldCtx,
                        blocks: upcomingSection.blocks,
                        originY: upcomingOriginY,
                        playTime: incomingVocalsActive ? (incomingTime ?? -1) : -1,
                        activeIndex: incomingVocalsActive ? upcomingRuntime?.activeIndex : nil,
                        palette: upcomingPalette,
                        isOverview: false,
                        isUpcomingPreview: !incomingVocalsActive,
                        marginX: marginX,
                        minVisY: minVisY,
                        maxVisY: maxVisY
                    )
                }
            }
        }
    }

    // MARK: - Stream Cache & Seamless Rebase

    private func clampedHorizontalCameraX(
        _ rawX: Double,
        size: CGSize,
        scale: Double,
        metrics: Metrics
    ) -> Double {
        let visibleHalfW = Double(size.width) * 0.5 / max(scale, 0.2)
        let contentMinX = Metrics.marginX - 24
        let contentMaxX = metrics.dividerWidth + 14
        let minCenterX = contentMaxX - visibleHalfW
        let maxCenterX = contentMinX + visibleHalfW
        if minCenterX <= maxCenterX {
            return FoliaDeterministicRandom.clamped(rawX, to: minCenterX...maxCenterX)
        }
        return (contentMinX + contentMaxX) * 0.5
    }

    private func resolveStreamLayout(size: CGSize) -> StreamLayout {
        let upcomingDoc = input.upcomingChapter?.document
        let key = LayoutKey(
            songID: input.document.songID,
            lineCount: input.document.lines.count,
            upcomingSongID: upcomingDoc?.songID,
            upcomingLineCount: upcomingDoc?.lines.count ?? 0,
            widthBucket: Int((size.width / 80).rounded()),
            fontScaleBucket: Int((input.fontScale * 20).rounded()),
            prefersSerif: input.prefersSerif
        )

        if camera.cachedKey == key, let existing = camera.cachedStream {
            camera.lastCurrentDocument = input.document
            if let cover = input.crispCoverImage {
                camera.lastCurrentCoverImage = cover
            }
            camera.lastCurrentPalette = input.palette
            return existing
        }

        let previousSongID = camera.cachedKey?.songID
        let songChanged = previousSongID != nil && previousSongID != key.songID

        if songChanged {
            if let prevDoc = camera.lastCurrentDocument,
               prevDoc.songID != input.document.songID,
               camera.cachedUpcomingSongID == key.songID,
               let prevUpcomingOriginY = camera.cachedUpcomingOriginY {
                // Natural advance into the already-spliced upcoming chapter: rebase without a jump.
                camera.previousTrack = PreviousTrackSnapshot(
                    document: prevDoc,
                    coverImage: camera.lastCurrentCoverImage,
                    palette: camera.lastCurrentPalette ?? input.palette
                )
                let rebased = Self.rebasedCameraY(
                    oldCameraY: camera.y,
                    oldUpcomingOriginY: prevUpcomingOriginY
                )
                camera.y = rebased.y
                if rebased.shouldResetVelocity {
                    camera.vy = 0
                }
            } else {
                // Unrelated jump (e.g., picked a song from queue/search).
                camera.previousTrack = nil
                camera.lastVisualTime = nil
            }
        }

        let built = Self.buildStreamLayout(
            currentDocument: input.document,
            previousDocument: camera.previousTrack?.document,
            upcomingDocument: upcomingDoc,
            size: size,
            fontScale: input.fontScale,
            prefersSerif: input.prefersSerif
        )

        if camera.cachedKey == nil || (songChanged && camera.previousTrack == nil) {
            let firstReadable = built.currentSection.blocks.first(where: { $0.line.hasReadableText })
            if input.playbackTime < (firstReadable?.line.startTime ?? .infinity) - 1.6 || firstReadable == nil {
                camera.x = built.leadingDivider.focusX
                camera.y = built.leadingDivider.centerY + 26
                camera.scale = 1.02
            } else if let firstReadable {
                camera.x = firstReadable.x + firstReadable.width * 0.1
                camera.y = firstReadable.y
                camera.scale = 1.05
            }
            camera.vx = 0
            camera.vy = 0
            camera.vScale = 0
            camera.lastVisualTime = nil
        }

        camera.cachedKey = key
        camera.cachedStream = built
        camera.cachedUpcomingSongID = upcomingDoc?.songID
        camera.cachedUpcomingOriginY = built.upcomingOriginY
        camera.lastCurrentDocument = input.document
        camera.lastCurrentCoverImage = input.crispCoverImage
        camera.lastCurrentPalette = input.palette
        return built
    }

    // MARK: - Drawing Helpers

    private func drawDivider(
        in worldCtx: inout GraphicsContext,
        frame: DividerFrame,
        metrics: Metrics,
        title: String,
        artist: String,
        coverImage: CGImage?,
        palette: FoliaThemePalette,
        eyebrow: String,
        autoMixProgress: Double?,
        emphasis: Double,
        minVisY: Double,
        maxVisY: Double
    ) {
        guard frame.bottomY >= minVisY - 40 && frame.topY <= maxVisY + 40 else { return }

        let marginX = Metrics.marginX
        let clampedEmphasis = FoliaDeterministicRandom.clamped(emphasis, to: 0.1...1.0)
        let lineEndX = frame.width
        let accentSegmentEndX = min(marginX + 120, lineEndX)

        // Top & bottom editorial hairlines
        var hairlines = Path()
        hairlines.move(to: CGPoint(x: marginX, y: frame.topY))
        hairlines.addLine(to: CGPoint(x: lineEndX, y: frame.topY))
        hairlines.move(to: CGPoint(x: marginX, y: frame.bottomY))
        hairlines.addLine(to: CGPoint(x: lineEndX, y: frame.bottomY))
        worldCtx.stroke(hairlines, with: .color(palette.secondaryTextColor.opacity(0.14 + clampedEmphasis * 0.08)), lineWidth: 1)

        var accentRule = Path()
        accentRule.move(to: CGPoint(x: marginX, y: frame.topY))
        accentRule.addLine(to: CGPoint(x: accentSegmentEndX, y: frame.topY))
        worldCtx.stroke(accentRule, with: .color(palette.accentColor.opacity(0.28 + clampedEmphasis * 0.56)), lineWidth: 1.5)

        // Editorial diamond marker on the left architectural rail
        let diamondHalf: CGFloat = 4.0
        var diamond = Path()
        let dc = CGPoint(x: marginX, y: frame.centerY)
        diamond.move(to: CGPoint(x: dc.x, y: dc.y - diamondHalf))
        diamond.addLine(to: CGPoint(x: dc.x + diamondHalf, y: dc.y))
        diamond.addLine(to: CGPoint(x: dc.x, y: dc.y + diamondHalf))
        diamond.addLine(to: CGPoint(x: dc.x - diamondHalf, y: dc.y))
        diamond.closeSubpath()
        worldCtx.drawLayer { layer in
            if input.glowIntensity > 0.05 && clampedEmphasis > 0.4 {
                layer.addFilter(.shadow(color: palette.glowColor.opacity(0.65 * clampedEmphasis * input.glowIntensity), radius: 7))
            }
            layer.fill(diamond, with: .color(palette.accentColor.opacity(0.45 + clampedEmphasis * 0.52)))
        }

        // Crisp rounded-square cover art (aspect-fill)
        let coverRect = CGRect(
            x: 0,
            y: frame.centerY - frame.coverSize * 0.5,
            width: frame.coverSize,
            height: frame.coverSize
        )
        let coverRadius = min(max(frame.coverSize * 0.14, 10), 16)
        let coverShape = Path(roundedRect: coverRect, cornerRadius: coverRadius, style: .continuous)

        worldCtx.drawLayer { shadowLayer in
            shadowLayer.addFilter(.shadow(color: .black.opacity(0.44), radius: 14, x: 0, y: 8))
            if input.glowIntensity > 0.05 {
                shadowLayer.addFilter(.shadow(color: palette.glowColor.opacity(0.20 + clampedEmphasis * 0.24), radius: 22))
            }
            shadowLayer.fill(coverShape, with: .color(palette.backgroundColor.opacity(0.92)))
        }

        if let coverImage, coverImage.width > 0, coverImage.height > 0 {
            var imgCtx = worldCtx
            imgCtx.clip(to: coverShape)
            let imgW = Double(coverImage.width)
            let imgH = Double(coverImage.height)
            let fillScale = max(Double(coverRect.width) / imgW, Double(coverRect.height) / imgH)
            let drawW = imgW * fillScale
            let drawH = imgH * fillScale
            let drawRect = CGRect(
                x: Double(coverRect.midX) - drawW * 0.5,
                y: Double(coverRect.midY) - drawH * 0.5,
                width: drawW,
                height: drawH
            )
            imgCtx.draw(Image(decorative: coverImage, scale: 1.0), in: drawRect)
        } else {
            worldCtx.fill(coverShape, with: .color(palette.accentColor.opacity(0.22)))
            let note = worldCtx.resolve(
                Image(systemName: "music.note")
                    .symbolRenderingMode(.monochrome)
            )
            let iconSize = frame.coverSize * 0.34
            let iconRect = CGRect(
                x: Double(coverRect.midX) - iconSize * 0.5,
                y: Double(coverRect.midY) - iconSize * 0.5,
                width: iconSize,
                height: iconSize
            )
            var iconCtx = worldCtx
            iconCtx.opacity = 0.72
            iconCtx.draw(note, in: iconRect)
        }

        worldCtx.stroke(coverShape, with: .color(.white.opacity(0.18 + clampedEmphasis * 0.08)), lineWidth: 0.9)

        // Text column: eyebrow (+ AutoMix capsule progress bar), wrapped title, single-line artist
        let textX = frame.coverSize + 18
        let maxTextW = max(frame.width - textX, 96)
        let eyebrowFont = Font.system(size: 10.5, weight: .semibold, design: .monospaced)
        let eyebrowText = worldCtx.resolve(
            Text(verbatim: eyebrow)
                .font(eyebrowFont)
                .foregroundColor(palette.accentColor.opacity(0.68 + clampedEmphasis * 0.30))
        )
        let eyebrowSize = eyebrowText.measure(in: CGSize(width: maxTextW, height: 18))

        let titleFontSize = min(max(metrics.baseSize * 0.80, 17), 30)
        let titleFont = FoliaTypography.font(size: CGFloat(titleFontSize), weight: .bold, serif: input.prefersSerif)
        let displayTitle = title.isEmpty ? "—" : title
        let titleText = worldCtx.resolve(
            Text(verbatim: displayTitle)
                .font(titleFont)
                .foregroundColor(palette.primaryTextColor.opacity(0.62 + clampedEmphasis * 0.36))
        )
        let maxTitleH = titleFontSize * 2.55
        let measuredTitleSize = titleText.measure(in: CGSize(width: maxTextW, height: 400))
        let drawTitleH = min(Double(measuredTitleSize.height), maxTitleH)

        let artistFontSize = min(max(metrics.baseSize * 0.45, 12), 17)
        let artistFont = FoliaTypography.font(size: CGFloat(artistFontSize), weight: .medium, serif: input.prefersSerif)
        let hasArtist = !artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let artistText = hasArtist
            ? worldCtx.resolve(
                Text(verbatim: artist)
                    .font(artistFont)
                    .foregroundColor(palette.secondaryTextColor.opacity(0.48 + clampedEmphasis * 0.34))
            )
            : nil
        let artistLineH = artistFontSize * 1.38

        let eyebrowToTitleGap = 4.0
        let titleToArtistGap = hasArtist ? 4.0 : 0.0
        let totalTextH = Double(eyebrowSize.height) + eyebrowToTitleGap + drawTitleH + (hasArtist ? (titleToArtistGap + artistLineH) : 0)
        var cursorY = frame.centerY - totalTextH * 0.5

        worldCtx.draw(
            eyebrowText,
            in: CGRect(x: textX, y: cursorY, width: maxTextW, height: Double(eyebrowSize.height))
        )

        if let autoMixProgress {
            let barW = 68.0
            let barH = 3.2
            let barX = textX + Double(eyebrowSize.width) + 10
            if barX + barW <= textX + maxTextW {
                let barY = cursorY + (Double(eyebrowSize.height) - barH) * 0.5
                let trackRect = CGRect(x: barX, y: barY, width: barW, height: barH)
                worldCtx.fill(Path(roundedRect: trackRect, cornerRadius: barH * 0.5), with: .color(.white.opacity(0.18)))
                let clamped = FoliaDeterministicRandom.clamped(autoMixProgress, to: 0...1)
                let fillW = max(barH, barW * clamped)
                let fillRect = CGRect(x: barX, y: barY, width: fillW, height: barH)
                worldCtx.fill(Path(roundedRect: fillRect, cornerRadius: barH * 0.5), with: .color(palette.accentColor.opacity(0.92)))
            }
        }

        cursorY += Double(eyebrowSize.height) + eyebrowToTitleGap

        let titleRect = CGRect(x: textX, y: cursorY, width: maxTextW, height: drawTitleH)
        worldCtx.drawLayer { textLayer in
            textLayer.clip(to: Path(titleRect))
            textLayer.draw(titleText, in: CGRect(x: textX, y: cursorY, width: maxTextW, height: max(Double(measuredTitleSize.height), drawTitleH)))
        }

        if let artistText {
            cursorY += drawTitleH + titleToArtistGap
            let artistRect = CGRect(x: textX, y: cursorY, width: maxTextW, height: artistLineH)
            worldCtx.drawLayer { artistLayer in
                artistLayer.clip(to: Path(artistRect))
                artistLayer.draw(artistText, in: artistRect)
            }
        }
    }

    private func drawEmptySectionIndicator(
        in worldCtx: inout GraphicsContext,
        metrics: Metrics,
        originY: Double,
        palette: FoliaThemePalette,
        message: String?,
        minVisY: Double,
        maxVisY: Double
    ) {
        let centerY = originY + metrics.emptySectionHeight * 0.45
        guard centerY + 30 >= minVisY && centerY - 30 <= maxVisY else { return }

        let dotSpacing = 12.0
        for idx in 0..<3 {
            let phase = input.reduceMotion ? 0.6 : (sin(input.visualTime * 2.2 - Double(idx) * 0.8) * 0.5 + 0.5)
            let r = 3.2 + phase * 1.4
            let cx = 6.0 + Double(idx) * dotSpacing
            let rect = CGRect(x: cx - r, y: centerY - r, width: r * 2, height: r * 2)
            worldCtx.fill(Path(ellipseIn: rect), with: .color(palette.accentColor.opacity(0.30 + phase * 0.62)))
        }

        if let message, !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let text = worldCtx.resolve(
                Text(verbatim: message)
                    .font(FoliaTypography.font(size: 13, weight: .medium, serif: input.prefersSerif))
                    .foregroundColor(palette.secondaryTextColor.opacity(0.54))
            )
            worldCtx.draw(text, at: CGPoint(x: 48, y: centerY), anchor: .leading)
        }
    }

    private func drawArchivedBlocks(
        in worldCtx: inout GraphicsContext,
        blocks: [ArticleBlock],
        originY: Double,
        palette: FoliaThemePalette,
        marginX: Double,
        minVisY: Double,
        maxVisY: Double
    ) {
        for block in blocks {
            let worldY = originY + block.y
            guard worldY + block.height >= minVisY && worldY - block.height <= maxVisY else { continue }

            let stampText = Text(verbatim: block.indexLabel)
                .font(Font.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(palette.secondaryTextColor.opacity(0.16))
            worldCtx.draw(worldCtx.resolve(stampText), at: CGPoint(x: marginX - 10, y: worldY), anchor: .trailing)

            let font = FoliaTypography.font(
                size: CGFloat(block.fontSize),
                weight: block.isHero ? .heavy : .semibold,
                serif: input.prefersSerif
            )
            let lineLeft = block.x - block.width * 0.5
            let resolved = worldCtx.resolve(
                Text(verbatim: block.line.text)
                    .font(font)
                    .foregroundColor(palette.primaryTextColor.opacity(0.24))
            )
            worldCtx.draw(resolved, at: CGPoint(x: lineLeft, y: worldY), anchor: .leading)
        }
    }

    private func drawSongBlocks(
        in worldCtx: inout GraphicsContext,
        blocks: [ArticleBlock],
        originY: Double,
        playTime: TimeInterval,
        activeIndex: Int?,
        palette: FoliaThemePalette,
        isOverview: Bool,
        isUpcomingPreview: Bool,
        marginX: Double,
        minVisY: Double,
        maxVisY: Double
    ) {
        for (idx, block) in blocks.enumerated() {
            let worldY = originY + block.y
            guard worldY + block.height >= minVisY && worldY - block.height <= maxVisY else { continue }

            let line = block.line
            let isPast = !isUpcomingPreview && playTime > line.endTime
            let isActive = !isUpcomingPreview && idx == activeIndex && playTime >= line.startTime - 0.15 && playTime <= line.renderEndTime

            let stampOpacity = isActive ? 0.82 : (isUpcomingPreview ? (idx < 3 ? 0.30 : 0.18) : 0.24)
            let stampColor = (isActive ? palette.accentColor : palette.secondaryTextColor).opacity(stampOpacity)
            let stampText = Text(verbatim: block.indexLabel)
                .font(Font.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(stampColor)
            worldCtx.draw(worldCtx.resolve(stampText), at: CGPoint(x: marginX - 10, y: worldY), anchor: .trailing)

            if block.isHero {
                var sep = Path()
                sep.move(to: CGPoint(x: marginX, y: worldY - block.height * 0.72))
                sep.addLine(to: CGPoint(x: marginX + 120, y: worldY - block.height * 0.72))
                worldCtx.stroke(sep, with: .color(palette.accentColor.opacity(isActive ? 0.55 : 0.18)), lineWidth: 1)
            }

            let font = FoliaTypography.font(
                size: CGFloat(block.fontSize),
                weight: block.isHero ? .heavy : .semibold,
                serif: input.prefersSerif
            )
            let lineLeft = block.x - block.width * 0.5

            if isOverview {
                let alpha = line.hasReadableText ? 0.68 : 0.2
                let resolved = worldCtx.resolve(Text(verbatim: line.text).font(font).foregroundColor(palette.primaryTextColor.opacity(alpha)))
                worldCtx.draw(resolved, at: CGPoint(x: lineLeft, y: worldY), anchor: .leading)
                continue
            }

            if isPast {
                let since = playTime - line.endTime
                let held = max(0.18, 0.58 - min(since / 14.0, 0.40))
                let resolved = worldCtx.resolve(Text(verbatim: line.text).font(font).foregroundColor(palette.primaryTextColor.opacity(held)))
                worldCtx.draw(resolved, at: CGPoint(x: lineLeft, y: worldY), anchor: .leading)
                continue
            }

            if !isActive {
                let futureAlpha = isUpcomingPreview ? (idx < 3 ? 0.28 : 0.16) : 0.14
                let resolved = worldCtx.resolve(Text(verbatim: line.text).font(font).foregroundColor(palette.secondaryTextColor.opacity(futureAlpha)))
                worldCtx.draw(resolved, at: CGPoint(x: lineLeft, y: worldY), anchor: .leading)
                continue
            }

            // Active block: render grapheme-by-grapheme with ink-printing glow cursor
            var cursorX = lineLeft
            for (gIdx, g) in line.graphemes.enumerated() {
                let gW = gIdx < block.glyphOffsets.count ? block.glyphOffsets[gIdx] : block.fontSize * 0.5
                let midX = cursorX + gW * 0.5
                cursorX += gW

                let revealed = playTime >= g.startTime - 0.04
                let isPrinting = playTime >= g.startTime - 0.04 && playTime <= max(g.endTime + 0.16, g.startTime + 0.22)

                let color: Color
                if isPrinting {
                    color = palette.accentColor
                } else if revealed {
                    color = palette.primaryTextColor
                } else {
                    color = palette.secondaryTextColor.opacity(0.16)
                }

                let resolved = worldCtx.resolve(Text(verbatim: g.text).font(font).foregroundColor(color))
                if isPrinting && input.glowIntensity > 0.05 {
                    worldCtx.drawLayer { layer in
                        layer.addFilter(.shadow(color: palette.glowColor.opacity(min(0.85 * input.glowIntensity, 0.92)), radius: CGFloat(block.fontSize * 0.24)))
                        layer.draw(resolved, at: CGPoint(x: midX, y: worldY), anchor: .center)
                    }
                }
                worldCtx.draw(resolved, at: CGPoint(x: midX, y: worldY), anchor: .center)

                if isPrinting {
                    let dotRect = CGRect(x: midX - 2.2, y: worldY + block.fontSize * 0.62, width: 4.4, height: 4.4)
                    worldCtx.fill(Path(ellipseIn: dotRect), with: .color(palette.accentColor.opacity(0.85)))
                }
            }
        }
    }
}
