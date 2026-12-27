import SwiftUI

/// 浮名 (Fume): Full-song editorial/article typographic world with a critically-damped
/// virtual camera tracking the active printing grapheme and pulling back to an overview near the end.
struct FoliaFumeVisualizer: View {
    let input: FoliaVisualizerInput

    @State private var camera = CameraState()

    final class CameraState {
        var x: Double = 0
        var y: Double = 0
        var scale: Double = 1.0
        var vx: Double = 0
        var vy: Double = 0
        var vScale: Double = 0
        var lastVisualTime: Double?
        var cachedKey: LayoutKey?
        var cachedLayout: ArticleLayout?
    }

    struct LayoutKey: Equatable {
        let songID: Int
        let lineCount: Int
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

    struct ArticleLayout {
        let blocks: [ArticleBlock]
        let bounds: CGRect
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 20, size.height > 20, !input.document.lines.isEmpty else { return }

            let key = LayoutKey(
                songID: input.document.songID,
                lineCount: input.document.lines.count,
                widthBucket: Int((size.width / 80).rounded()),
                fontScaleBucket: Int((input.fontScale * 20).rounded()),
                prefersSerif: input.prefersSerif
            )
            let layout: ArticleLayout
            if camera.cachedKey == key, let existing = camera.cachedLayout {
                layout = existing
            } else {
                let built = buildArticleLayout(document: input.document, size: size)
                camera.cachedKey = key
                camera.cachedLayout = built
                camera.lastVisualTime = nil
                if let first = built.blocks.first {
                    camera.x = first.x + first.width * 0.3
                    camera.y = first.y
                    camera.scale = 1.0
                }
                layout = built
            }

            guard !layout.blocks.isEmpty else { return }

            let playTime = input.playbackTime
            let lastReadableIndex = layout.blocks.lastIndex(where: { $0.line.hasReadableText }) ?? (layout.blocks.count - 1)
            let lastBlock = layout.blocks[lastReadableIndex]
            let isOverview = playTime >= lastBlock.line.startTime + lastBlock.line.duration * 0.55

            let targetX: Double
            let targetY: Double
            let targetScale: Double

            if isOverview {
                targetX = Double(layout.bounds.midX)
                targetY = Double(layout.bounds.midY)
                let fitX = Double(size.width * 0.80) / max(Double(layout.bounds.width), 1)
                let fitY = Double(size.height * 0.72) / max(Double(layout.bounds.height), 1)
                targetScale = FoliaDeterministicRandom.clamped(min(fitX, fitY), to: 0.24...1.0)
            } else {
                let activeIdx = input.runtime.activeIndex ?? 0
                let block = layout.blocks[min(max(activeIdx, 0), layout.blocks.count - 1)]
                let printedProgress = FoliaDeterministicRandom.clamped(
                    (playTime - block.line.startTime) / max(block.line.duration, 0.2),
                    to: 0...1
                )
                let smoothOffset = block.width * printedProgress * 0.62
                let localStartX = block.x - block.width * 0.5
                targetX = block.alignment == .center
                    ? block.x + (printedProgress - 0.5) * block.width * 0.28
                    : localStartX + smoothOffset + block.width * 0.16
                targetY = block.y
                let baseTargetScale = block.isHero ? 1.18 : 1.05
                targetScale = baseTargetScale * (1.0 + input.audio.beatPulse * 0.025)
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
                let smoothTime = isOverview ? 0.85 : (0.34 / input.intensity.cameraExcursionScale)
                camera.x = FoliaDeterministicRandom.smoothDamp(current: camera.x, target: targetX, velocity: &camera.vx, smoothTime: smoothTime, deltaTime: dt)
                camera.y = FoliaDeterministicRandom.smoothDamp(current: camera.y, target: targetY, velocity: &camera.vy, smoothTime: smoothTime, deltaTime: dt)
                camera.scale = FoliaDeterministicRandom.smoothDamp(current: camera.scale, target: targetScale, velocity: &camera.vScale, smoothTime: smoothTime * 1.25, deltaTime: dt)
            }

            var worldCtx = context
            worldCtx.translateBy(x: size.width * 0.5, y: size.height * 0.46)
            worldCtx.scaleBy(x: camera.scale, y: camera.scale)
            worldCtx.translateBy(x: -camera.x, y: -camera.y)

            // Visible world rect for frustum culling
            let invScale = 1.0 / max(camera.scale, 0.1)
            let halfH = Double(size.height) * 0.68 * invScale
            let minVisY = camera.y - halfH
            let maxVisY = camera.y + halfH

            // Subtle architectural left margin guide line
            let marginX = Double(layout.bounds.minX) - 26
            var rulePath = Path()
            rulePath.move(to: CGPoint(x: marginX, y: Double(layout.bounds.minY) - 40))
            rulePath.addLine(to: CGPoint(x: marginX, y: Double(layout.bounds.maxY) + 40))
            worldCtx.stroke(rulePath, with: .color(input.palette.secondaryTextColor.opacity(0.14)), lineWidth: 1)

            let activeIndex = input.runtime.activeIndex

            for (idx, block) in layout.blocks.enumerated() {
                guard block.y + block.height >= minVisY && block.y - block.height <= maxVisY else {
                    continue
                }
                let line = block.line
                let isPast = playTime > line.endTime
                let isActive = idx == activeIndex && playTime >= line.startTime - 0.15 && playTime <= line.renderEndTime

                // Editorial line index stamp
                let stampPos = CGPoint(x: marginX - 10, y: block.y)
                let stampText = Text(verbatim: block.indexLabel)
                    .font(Font.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor((isActive ? input.palette.accentColor : input.palette.secondaryTextColor).opacity(isActive ? 0.82 : 0.24))
                worldCtx.draw(worldCtx.resolve(stampText), at: stampPos, anchor: .trailing)

                // Horizontal editorial divider before hero/chorus blocks
                if block.isHero {
                    var sep = Path()
                    sep.move(to: CGPoint(x: marginX, y: block.y - block.height * 0.72))
                    sep.addLine(to: CGPoint(x: marginX + 120, y: block.y - block.height * 0.72))
                    worldCtx.stroke(sep, with: .color(input.palette.accentColor.opacity(isActive ? 0.55 : 0.18)), lineWidth: 1)
                }

                let font = FoliaTypography.font(
                    size: CGFloat(block.fontSize),
                    weight: block.isHero ? .heavy : .semibold,
                    serif: input.prefersSerif
                )
                let lineLeft = block.x - block.width * 0.5

                if isOverview {
                    let alpha = line.hasReadableText ? 0.68 : 0.2
                    let text = Text(verbatim: line.text).font(font).foregroundColor(input.palette.primaryTextColor.opacity(alpha))
                    worldCtx.draw(worldCtx.resolve(text), at: CGPoint(x: lineLeft, y: block.y), anchor: .leading)
                    continue
                }

                if isPast {
                    let since = playTime - line.endTime
                    let held = max(0.18, 0.58 - min(since / 14.0, 0.40))
                    let resolved = worldCtx.resolve(Text(verbatim: line.text).font(font).foregroundColor(input.palette.primaryTextColor.opacity(held)))
                    worldCtx.draw(resolved, at: CGPoint(x: lineLeft, y: block.y), anchor: .leading)
                    continue
                }

                if !isActive {
                    // Future block faintly printed into paper
                    let resolved = worldCtx.resolve(Text(verbatim: line.text).font(font).foregroundColor(input.palette.secondaryTextColor.opacity(0.12)))
                    worldCtx.draw(resolved, at: CGPoint(x: lineLeft, y: block.y), anchor: .leading)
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
                        color = input.palette.accentColor
                    } else if revealed {
                        color = input.palette.primaryTextColor
                    } else {
                        color = input.palette.secondaryTextColor.opacity(0.16)
                    }

                    let resolved = worldCtx.resolve(Text(verbatim: g.text).font(font).foregroundColor(color))
                    if isPrinting && input.glowIntensity > 0.05 {
                        worldCtx.drawLayer { layer in
                            layer.addFilter(.shadow(color: input.palette.glowColor.opacity(min(0.85 * input.glowIntensity, 0.92)), radius: CGFloat(block.fontSize * 0.24)))
                            layer.draw(resolved, at: CGPoint(x: midX, y: block.y), anchor: .center)
                        }
                    }
                    worldCtx.draw(resolved, at: CGPoint(x: midX, y: block.y), anchor: .center)

                    // Tiny glowing ink-nib cursor beneath current grapheme
                    if isPrinting {
                        let dotRect = CGRect(x: midX - 2.2, y: block.y + block.fontSize * 0.62, width: 4.4, height: 4.4)
                        worldCtx.fill(Path(ellipseIn: dotRect), with: .color(input.palette.accentColor.opacity(0.85)))
                    }
                }
            }
        }
    }

    private func buildArticleLayout(document: FoliaLyricDocument, size: CGSize) -> ArticleLayout {
        let baseSize = Double(min(max(min(size.width, size.height) * 0.056, 22), 40)) * input.fontScale
        var blocks: [ArticleBlock] = []
        var cursorY: Double = 0
        var minX = Double.infinity
        var maxX = -Double.infinity
        var minY = Double.infinity
        var maxY = -Double.infinity

        let maxWorldWidth = Double(size.width) * 0.72

        for (idx, line) in document.lines.enumerated() {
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
                centerX = maxWorldWidth * 0.45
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

            let sectionGap = (idx + 1 < document.lines.count && document.lines[idx + 1].startTime - line.endTime > 2.4) ? height * 0.85 : 0
            cursorY += height + (isHero ? 26 : 16) + sectionGap
        }

        let bounds = minX.isFinite
            ? CGRect(x: minX, y: minY, width: max(maxX - minX, 1), height: max(maxY - minY, 1))
            : .zero
        return ArticleLayout(blocks: blocks, bounds: bounds)
    }
}
