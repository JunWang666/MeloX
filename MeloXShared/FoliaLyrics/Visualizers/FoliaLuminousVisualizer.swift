import SwiftUI

/// 流光 (Luminous / Classic): Per-word deterministic offset/rotation/scale with
/// 3-state spring lift, double-layered luminous halo, chorus ripples, and gentle stage float.
struct FoliaLuminousVisualizer: View {
    let input: FoliaVisualizerInput

    @State private var layoutCache = LayoutCache()

    private struct LayoutKey: Equatable {
        let lineID: String
        let widthBucket: Int
        let fontScaleBucket: Int
        let isCompact: Bool
    }

    private final class LayoutCache {
        var key: LayoutKey?
        var baseFontSize: CGFloat = 40
        var rows: [[MeasuredWord]] = []
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 10, size.height > 10 else { return }

            guard let line = input.runtime.displayLine else {
                return
            }

            let isCompact = size.width < 520
            let key = LayoutKey(
                lineID: line.id,
                widthBucket: Int((size.width / 24).rounded()),
                fontScaleBucket: Int((input.fontScale * 20).rounded()),
                isCompact: isCompact
            )
            let baseFontSize: CGFloat
            let rows: [[MeasuredWord]]
            if layoutCache.key == key {
                baseFontSize = layoutCache.baseFontSize
                rows = layoutCache.rows
            } else {
                let words = line.words.isEmpty ? [
                    FoliaWord(id: line.id, index: 0, text: line.text, startTime: line.startTime, endTime: line.endTime, graphemes: line.graphemes, isCJK: FoliaLyricDocument.containsCJK(line.text))
                ] : line.words
                let fs = min(max(min(size.width, size.height) * (isCompact ? 0.088 : 0.072), 26), 68) * CGFloat(input.fontScale)
                let maxLineWidth = size.width * (isCompact ? 0.86 : 0.78)
                let wrapped = wrapWords(words, baseFontSize: fs, maxLineWidth: maxLineWidth)
                layoutCache.key = key
                layoutCache.baseFontSize = fs
                layoutCache.rows = wrapped
                baseFontSize = fs
                rows = wrapped
            }

            let intensity = input.intensity
            let glowStrength = input.glowIntensity
            let t = input.visualTime
            let playTime = input.playbackTime

            // Breathing stage float matching folia-major's lyricContainerFloat
            let floatY = input.reduceMotion ? 0 : sin(t * (2 * .pi / intensity.floatPeriod)) * intensity.floatDistance
            let floatScale = input.reduceMotion ? 1.0 : 1.0 + sin(t * (2 * .pi / intensity.floatPeriod) * 0.5) * 0.012

            // Line-level enter / exit envelope
            let enterElapsed = playTime - (line.startTime - 0.16)
            let exitElapsed = playTime - line.endTime
            let enterAlpha = input.reduceMotion ? 1.0 : FoliaDeterministicRandom.easeOutCubic(enterElapsed / 0.28)
            let exitFadeWindow = line.index + 1 < input.document.lines.count
                ? max(min(line.renderEndTime - line.endTime, 0.75), 0.25)
                : 1.0
            let rawExitAlpha = exitElapsed > 0 ? max(0, 1.0 - exitElapsed / exitFadeWindow) : 1.0
            let restingFloor = 0.48 + (input.reduceMotion ? 0 : sin(input.visualTime * 1.4) * 0.05)
            let exitAlpha = input.runtime.isInterlude ? max(rawExitAlpha, restingFloor) : rawExitAlpha
            let lineAlpha = enterAlpha * exitAlpha
            guard lineAlpha > 0.01 else { return }

            let lineHeight = baseFontSize * 1.46
            let totalHeight = CGFloat(rows.count) * lineHeight
            let fitScale = min(1.0, (size.height * 0.62) / max(totalHeight, 1))
            let effectiveFontSize = baseFontSize * fitScale
            let effectiveLineHeight = effectiveFontSize * 1.46
            let centerY = size.height * (isCompact ? 0.44 : 0.47) + floatY

            var stageCtx = context
            stageCtx.opacity = lineAlpha
            stageCtx.translateBy(x: size.width * 0.5, y: centerY)
            stageCtx.scaleBy(x: floatScale, y: floatScale)

            let startY = -CGFloat(rows.count - 1) * effectiveLineHeight * 0.5

            for (rowIndex, row) in rows.enumerated() {
                let rowY = startY + CGFloat(rowIndex) * effectiveLineHeight
                let totalRowWidth = row.reduce(CGFloat(0)) { $0 + $1.width * fitScale }
                let spacing = effectiveFontSize * 0.14
                let rowSpan = totalRowWidth + spacing * CGFloat(max(row.count - 1, 0))
                var cursorX = -rowSpan * 0.5

                for item in row {
                    let word = item.word
                    let wordW = item.width * fitScale
                    let baseX = cursorX + wordW * 0.5
                    cursorX += wordW + spacing

                    let wordSeed = FoliaDeterministicRandom.combine(line.seed, UInt64(word.index &* 0x9E37_79B9))
                    let scatterX = CGFloat(FoliaDeterministicRandom.signed(wordSeed ^ 0x11) * 14.0 * intensity.spreadScale)
                    let scatterY = CGFloat(FoliaDeterministicRandom.signed(wordSeed ^ 0x22) * 12.0 * intensity.spreadScale)
                    let baseRotate = input.luminousEnableWordRotation
                        ? FoliaDeterministicRandom.signed(wordSeed ^ 0x33) * 4.5 * intensity.rotationScale
                        : 0
                    let passedRotate = input.luminousEnableWordRotation
                        ? FoliaDeterministicRandom.signed(wordSeed ^ 0x44) * 9.0 * intensity.rotationScale
                        : 0
                    let configScale = 0.96 + FoliaDeterministicRandom.unit(wordSeed ^ 0x55) * 0.14

                    let lookahead = line.wordLookahead
                    let activeStart = word.startTime - lookahead
                    let activeEnd = max(word.endTime, word.startTime + 0.14)
                    let isWaiting = playTime < activeStart
                    let isActive = playTime >= activeStart && playTime <= activeEnd

                    let alpha: Double
                    let scale: CGFloat
                    let offsetX: CGFloat
                    let offsetY: CGFloat
                    let rotateDeg: Double
                    let colorMix: Double
                    let glowAmt: Double

                    if input.reduceMotion {
                        alpha = isWaiting ? 0.25 : 1.0
                        scale = isActive ? 1.08 : 1.0
                        offsetX = 0
                        offsetY = 0
                        rotateDeg = 0
                        colorMix = isActive ? 1.0 : 0.0
                        glowAmt = isActive ? 0.8 : 0.0
                    } else if isWaiting {
                        let pre = FoliaDeterministicRandom.clamped((playTime - (activeStart - 0.35)) / 0.35, to: 0...1)
                        alpha = 0.04 + pre * 0.16
                        scale = 0.68 + CGFloat(pre) * 0.16
                        offsetX = scatterX + CGFloat(sin(Double(scatterY)) * 22.0 * (1.0 - pre))
                        offsetY = scatterY + CGFloat(cos(Double(scatterX)) * 18.0 * (1.0 - pre))
                        rotateDeg = baseRotate + 10.0 * (1.0 - pre) * (input.luminousEnableWordRotation ? 1 : 0)
                        colorMix = 0
                        glowAmt = 0
                    } else if isActive {
                        let elapsed = max(playTime - activeStart, 0)
                        let spring = FoliaDeterministicRandom.dampedSpring(elapsed: elapsed, stiffness: 210, damping: 18)
                        let activeProgress = FoliaDeterministicRandom.clamped((playTime - word.startTime) / word.duration, to: 0...1)
                        alpha = min(1.0, 0.35 + elapsed * 9.0)
                        let peakScale = configScale * (1.22 + CGFloat(input.audio.beatPulse) * 0.06)
                        scale = 0.78 + (peakScale - 0.78) * CGFloat(spring)
                        offsetX = scatterX * CGFloat(1.0 - min(spring, 1.1))
                        offsetY = scatterY * CGFloat(1.0 - min(spring, 1.1))
                        rotateDeg = baseRotate * (1.0 - min(spring, 1.0))
                        colorMix = 0.35 + sin(activeProgress * .pi) * 0.65
                        glowAmt = 0.65 + sin(activeProgress * .pi) * 0.55
                    } else {
                        let sinceEnd = max(playTime - activeEnd, 0)
                        let settle = FoliaDeterministicRandom.easeOutCubic(sinceEnd / 0.45)
                        let drift = min(sinceEnd / 4.2, 1.0)
                        alpha = 1.0 - settle * (intensity == .chaotic ? 0.10 : 0.20)
                        scale = configScale * (1.22 - CGFloat(settle) * 0.22)
                        offsetX = scatterX * CGFloat(settle * 0.6)
                        offsetY = scatterY * CGFloat(settle * 0.6) - CGFloat(drift * 4.0)
                        rotateDeg = baseRotate + passedRotate * drift
                        colorMix = max(0, 1.0 - settle * 0.92)
                        glowAmt = max(0, (1.0 - sinceEnd / 0.9) * 0.45)
                    }

                    // Draw chorus ripple ring behind active word
                    if line.isChorus && isActive && !input.reduceMotion {
                        let rp = FoliaDeterministicRandom.clamped((playTime - word.startTime) / 0.58, to: 0...1)
                        if rp > 0 && rp < 1 {
                            let rippleR = effectiveFontSize * (0.45 + CGFloat(FoliaDeterministicRandom.easeOutCubic(rp)) * 1.45)
                            let rippleRect = CGRect(x: baseX + offsetX - rippleR, y: rowY + offsetY - rippleR, width: rippleR * 2, height: rippleR * 2)
                            let rippleColor = input.palette.keywordColor(at: word.index).opacity((1.0 - rp) * 0.55)
                            stageCtx.stroke(Path(ellipseIn: rippleRect), with: .color(rippleColor), lineWidth: 1.6)
                        }
                    }

                    let activeRGB = input.palette.keywordRGB(at: word.index)
                    let textRGB = FoliaTypography.mixRGB(input.palette.primaryText, activeRGB, t: colorMix)
                    let font = FoliaTypography.font(size: effectiveFontSize, weight: .bold, serif: input.prefersSerif)
                    let resolved = stageCtx.resolve(Text(verbatim: word.text).font(font).foregroundColor(Color(foliaRGB: textRGB)))

                    var wordCtx = stageCtx
                    wordCtx.opacity = alpha * lineAlpha
                    wordCtx.translateBy(x: baseX + offsetX, y: rowY + offsetY)
                    wordCtx.rotate(by: .degrees(rotateDeg))
                    wordCtx.scaleBy(x: scale, y: scale)

                    if glowAmt * glowStrength > 0.22 {
                        let gColor = Color(foliaRGB: activeRGB)
                        let radius = effectiveFontSize * (0.20 + CGFloat(glowAmt) * 0.18)
                        wordCtx.drawLayer { layer in
                            layer.addFilter(.shadow(color: gColor.opacity(min(0.88 * glowAmt * glowStrength, 0.94)), radius: radius))
                            layer.draw(resolved, at: .zero, anchor: .center)
                        }
                    }
                    wordCtx.draw(resolved, at: .zero, anchor: .center)
                }
            }
        }
    }

    private struct MeasuredWord {
        let word: FoliaWord
        let width: CGFloat
    }

    private func wrapWords(_ words: [FoliaWord], baseFontSize: CGFloat, maxLineWidth: CGFloat) -> [[MeasuredWord]] {
        let spacing = baseFontSize * 0.14
        var rows: [[MeasuredWord]] = [[]]
        var currentWidth: CGFloat = 0

        for word in words {
            let w = FoliaTextMetrics.estimatedWidth(of: word.text, fontSize: baseFontSize)
            let needed = rows[rows.count - 1].isEmpty ? w : spacing + w
            if !rows[rows.count - 1].isEmpty && currentWidth + needed > maxLineWidth {
                rows.append([MeasuredWord(word: word, width: w)])
                currentWidth = w
            } else {
                rows[rows.count - 1].append(MeasuredWord(word: word, width: w))
                currentWidth += needed
            }
        }
        return rows.filter { !$0.isEmpty }
    }
}
