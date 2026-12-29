import SwiftUI

/// 云阶 (Partita): Stepped poetic staggered chunks with alternating left/right offsets,
/// Folia's signature animated L-shaped architectural guide lines, and luminous word reveals.
struct FoliaPartitaVisualizer: View {
    let input: FoliaVisualizerInput

    @State private var layoutCache = LayoutCache()

    private struct LayoutKey: Equatable {
        let lineID: String
        let widthBucket: Int
        let fontScaleBucket: Int
        let intensity: FoliaAnimationIntensity
        let isCompact: Bool
    }

    private final class LayoutCache {
        var key: LayoutKey?
        var baseFontSize: CGFloat = 36
        var chunks: [Chunk] = []
    }

    private struct Chunk {
        let words: [FoliaWord]
        let rowIndex: Int
        let startTime: TimeInterval
        let endTime: TimeInterval
        let staggerX: CGFloat
        let width: CGFloat
        let fontSize: CGFloat
        let guideOnLeft: Bool
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 10, size.height > 10 else { return }
            guard let line = input.runtime.displayLine else { return }

            let playTime = input.playbackTime
            let exitElapsed = playTime - line.endTime
            let rawLineFade = exitElapsed > 0 ? max(0, 1.0 - exitElapsed / 0.85) : 1.0
            let restingFloor = 0.48 + (input.reduceMotion ? 0 : sin(input.visualTime * 1.4) * 0.05)
            let lineFade = input.runtime.isInterlude ? max(rawLineFade, restingFloor) : rawLineFade
            guard lineFade > 0.01 else { return }

            let isCompact = size.width < 520
            let key = LayoutKey(
                lineID: line.id,
                widthBucket: Int((size.width / 24).rounded()),
                fontScaleBucket: Int((input.fontScale * 20).rounded()),
                intensity: input.intensity,
                isCompact: isCompact
            )
            let baseFontSize: CGFloat
            let chunks: [Chunk]
            if layoutCache.key == key {
                baseFontSize = layoutCache.baseFontSize
                chunks = layoutCache.chunks
            } else {
                let words = line.words.isEmpty ? [
                    FoliaWord(id: line.id, index: 0, text: line.text, startTime: line.startTime, endTime: line.endTime, graphemes: line.graphemes, isCJK: FoliaLyricDocument.containsCJK(line.text))
                ] : line.words
                let fs = min(max(min(size.width, size.height) * (isCompact ? 0.082 : 0.068), 24), 56) * CGFloat(input.fontScale)
                let built = buildChunks(words: words, line: line, size: size, baseFontSize: fs)
                layoutCache.key = key
                layoutCache.baseFontSize = fs
                layoutCache.chunks = built
                baseFontSize = fs
                chunks = built
            }
            guard !chunks.isEmpty else { return }

            let rowPitch = baseFontSize * 1.85
            let totalH = CGFloat(chunks.count) * rowPitch
            let fitY = min(1.0, (size.height * 0.62) / max(totalH, 1))
            let effectivePitch = rowPitch * fitY
            let floatY = input.reduceMotion ? 0 : sin(input.visualTime * (2 * .pi / input.intensity.floatPeriod)) * input.intensity.floatDistance * 0.75

            let startY = size.height * (isCompact ? 0.44 : 0.47) - CGFloat(chunks.count - 1) * effectivePitch * 0.5 + floatY

            for chunk in chunks {
                let fs = chunk.fontSize * fitY
                let chunkY = startY + CGFloat(chunk.rowIndex) * effectivePitch
                let isWaiting = playTime < chunk.startTime - line.wordLookahead
                let isActive = playTime >= chunk.startTime - line.wordLookahead && playTime <= chunk.endTime
                let enterProgress = input.reduceMotion
                    ? (isWaiting ? 0.0 : 1.0)
                    : FoliaDeterministicRandom.dampedSpring(elapsed: max(playTime - (chunk.startTime - line.wordLookahead), 0), stiffness: 200, damping: 20)

                let slideDir: CGFloat = chunk.guideOnLeft ? -36 : 36
                let cx = size.width * 0.5 + chunk.staggerX + slideDir * CGFloat(1.0 - min(enterProgress, 1.0))
                let chunkAlpha = (isWaiting ? 0.0 : min(1.0, enterProgress * 1.4)) * lineFade
                guard chunkAlpha > 0.01 else { continue }

                let chunkAccent = input.palette.keywordColor(at: chunk.rowIndex)
                let scaledW = chunk.width * fitY

                // Folia's signature L-shaped architectural guide lines
                if input.partitaShowsGuideLines {
                    let grow = CGFloat(FoliaDeterministicRandom.clamped(enterProgress, to: 0...1))
                    let lineColor = isActive
                        ? chunkAccent.opacity(0.92 * lineFade)
                        : Color.white.opacity(0.24 * lineFade)

                    let guideCtx = context
                    let anchorX = chunk.guideOnLeft ? (cx - scaledW * 0.5 - 12) : (cx + scaledW * 0.5 + 12)
                    let bottomY = chunkY + fs * 0.62

                    var vLine = Path()
                    vLine.move(to: CGPoint(x: anchorX, y: bottomY + 10))
                    vLine.addLine(to: CGPoint(x: anchorX, y: bottomY + 10 - 34 * grow))

                    var hLine = Path()
                    let hTargetX = chunk.guideOnLeft
                        ? anchorX + (scaledW + 34) * grow
                        : anchorX - (scaledW + 34) * grow
                    hLine.move(to: CGPoint(x: anchorX + (chunk.guideOnLeft ? -8 : 8), y: bottomY + 2))
                    hLine.addLine(to: CGPoint(x: hTargetX, y: bottomY + 2))

                    if isActive && input.glowIntensity > 0.05 {
                        // Dual-stroke glow avoids allocating an offscreen GPU shadow target.
                        let haloColor = chunkAccent.opacity(min(0.24 * input.glowIntensity, 0.36) * lineFade)
                        guideCtx.stroke(vLine, with: .color(haloColor), lineWidth: 4.2)
                        guideCtx.stroke(hLine, with: .color(haloColor), lineWidth: 4.2)
                        guideCtx.stroke(vLine, with: .color(lineColor), lineWidth: 1.5)
                        guideCtx.stroke(hLine, with: .color(lineColor), lineWidth: 1.5)
                    } else {
                        guideCtx.stroke(vLine, with: .color(lineColor), lineWidth: 1.0)
                        guideCtx.stroke(hLine, with: .color(lineColor), lineWidth: 1.0)
                    }
                }

                // Draw each word inside this chunk
                let spacing = fs * 0.14
                var wordCursorX = cx - scaledW * 0.5
                for word in chunk.words {
                    let wordW = FoliaTextMetrics.estimatedWidth(of: word.text, fontSize: fs)
                    let midX = wordCursorX + wordW * 0.5
                    wordCursorX += wordW + spacing

                    let wActiveStart = word.startTime - line.wordLookahead
                    let wActiveEnd = max(word.endTime, word.startTime + 0.14)
                    let wActive = playTime >= wActiveStart && playTime <= wActiveEnd
                    let wWaiting = playTime < wActiveStart

                    let wSpring = input.reduceMotion ? 1.0 : FoliaDeterministicRandom.dampedSpring(elapsed: max(playTime - wActiveStart, 0), stiffness: 220, damping: 18)
                    let scale: CGFloat = wActive ? (1.0 + CGFloat(min(wSpring, 1.25)) * 0.14) : 1.0
                    let wordColorRGB = input.palette.keywordRGB(at: word.index)
                    let displayRGB = wActive
                        ? FoliaTypography.mixRGB(input.palette.primaryText, wordColorRGB, t: 0.72)
                        : input.palette.primaryText

                    var wordCtx = context
                    wordCtx.opacity = (wWaiting ? 0.28 : 1.0) * chunkAlpha
                    wordCtx.translateBy(x: midX, y: chunkY)
                    wordCtx.scaleBy(x: scale, y: scale)

                    if line.isChorus && wActive && !input.reduceMotion {
                        let rp = FoliaDeterministicRandom.clamped((playTime - word.startTime) / 0.52, to: 0...1)
                        if rp > 0 && rp < 1 {
                            let r = fs * (0.42 + CGFloat(rp) * 1.15)
                            wordCtx.stroke(
                                Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)),
                                with: .color(Color(foliaRGB: wordColorRGB).opacity((1.0 - rp) * 0.5)),
                                lineWidth: 1.4
                            )
                        }
                    }

                    let font = FoliaTypography.font(size: fs, weight: .bold, serif: input.prefersSerif)
                    let resolved = wordCtx.resolve(Text(verbatim: word.text).font(font).foregroundColor(Color(foliaRGB: displayRGB)))
                    if wActive && input.glowIntensity > 0.08 {
                        let gColor = Color(foliaRGB: wordColorRGB)
                        wordCtx.drawLayer { layer in
                            layer.addFilter(.shadow(color: gColor.opacity(min(0.85 * input.glowIntensity, 0.92)), radius: fs * 0.24))
                            layer.draw(resolved, at: .zero, anchor: .center)
                        }
                    }
                    wordCtx.draw(resolved, at: .zero, anchor: .center)
                }
            }
        }
    }

    private func buildChunks(words: [FoliaWord], line: FoliaLine, size: CGSize, baseFontSize: CGFloat) -> [Chunk] {
        guard !words.isEmpty else { return [] }
        let targetChunks: Int
        if words.count <= 2 {
            targetChunks = words.count
        } else if words.count <= 5 {
            targetChunks = 2
        } else if words.count <= 9 {
            targetChunks = 3
        } else {
            targetChunks = 4
        }

        var grouped: [[FoliaWord]] = []
        var remaining = words.count
        var cursor = 0
        for c in 0..<targetChunks {
            let chunksLeft = targetChunks - c
            let count: Int
            if chunksLeft == 1 {
                count = remaining
            } else {
                let avg = Double(remaining) / Double(chunksLeft)
                let jitter = FoliaDeterministicRandom.signed(FoliaDeterministicRandom.combine(line.seed, UInt64(c &* 719))) * 0.45
                count = max(1, min(remaining - (chunksLeft - 1), Int((avg + jitter).rounded())))
            }
            grouped.append(Array(words[cursor..<(cursor + count)]))
            cursor += count
            remaining -= count
        }

        let maxStagger = min(size.width * 0.14, 110) * CGFloat(input.intensity.spreadScale)
        let maxChunkW = size.width * 0.68

        return grouped.enumerated().map { idx, chunkWords in
            let guideLeft = idx.isMultiple(of: 2)
            let s = FoliaDeterministicRandom.combine(line.seed, UInt64(idx &* 4099))
            let staggerMag = maxStagger * CGFloat(0.45 + FoliaDeterministicRandom.unit(s) * 0.55)
            let staggerX = guideLeft ? -staggerMag : staggerMag

            let spacing = baseFontSize * 0.14
            let rawW = chunkWords.reduce(CGFloat(0)) { $0 + FoliaTextMetrics.estimatedWidth(of: $1.text, fontSize: baseFontSize) }
                + spacing * CGFloat(max(chunkWords.count - 1, 0))
            let fs = rawW > maxChunkW ? baseFontSize * (maxChunkW / rawW) : baseFontSize
            let scaledSpacing = fs * 0.14
            let width = chunkWords.reduce(CGFloat(0)) { $0 + FoliaTextMetrics.estimatedWidth(of: $1.text, fontSize: fs) }
                + scaledSpacing * CGFloat(max(chunkWords.count - 1, 0))

            return Chunk(
                words: chunkWords,
                rowIndex: idx,
                startTime: chunkWords.first?.startTime ?? line.startTime,
                endTime: chunkWords.last?.endTime ?? line.endTime,
                staggerX: staggerX,
                width: width,
                fontSize: fs,
                guideOnLeft: guideLeft
            )
        }
    }
}
