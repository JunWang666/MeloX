import SwiftUI

/// 心象 (Mindscape / Cadenza): Semantic hero-word emphasis (1.46x–1.72x) with
/// organic collision-free scatter, kinetic accent beams, and layered draw order
/// (waiting -> passed -> active on top).
struct FoliaMindscapeVisualizer: View {
    let input: FoliaVisualizerInput

    @State private var layoutCache = LayoutCache()

    private struct LayoutKey: Equatable {
        let lineID: String
        let widthBucket: Int
        let heightBucket: Int
        let fontScaleBucket: Int
        let intensity: FoliaAnimationIntensity
    }

    private struct StaticSlot {
        let word: FoliaWord
        let isHero: Bool
        let x: CGFloat
        let y: CGFloat
        let width: CGFloat
        let fontSize: CGFloat
        let rotateDeg: Double
        let entryOffsetX: CGFloat
        let entryOffsetY: CGFloat
    }

    private final class LayoutCache {
        var key: LayoutKey?
        var slots: [StaticSlot] = []
    }

    private struct Placement {
        let slot: StaticSlot
        let status: Status

        enum Status {
            case waiting, passed, active
        }
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 10, size.height > 10 else { return }
            guard let line = input.runtime.displayLine else { return }

            let playTime = input.playbackTime
            let exitElapsed = playTime - line.endTime
            let rawLineFade = exitElapsed > 0 ? max(0, 1.0 - exitElapsed / 0.9) : 1.0
            let restingFloor = 0.48 + (input.reduceMotion ? 0 : sin(input.visualTime * 1.4) * 0.05)
            let lineFade = input.runtime.isInterlude ? max(rawLineFade, restingFloor) : rawLineFade
            guard lineFade > 0.01 else { return }

            let key = LayoutKey(
                lineID: line.id,
                widthBucket: Int((size.width / 24).rounded()),
                heightBucket: Int((size.height / 24).rounded()),
                fontScaleBucket: Int((input.fontScale * 20).rounded()),
                intensity: input.intensity
            )
            let slots: [StaticSlot]
            if layoutCache.key == key {
                slots = layoutCache.slots
            } else {
                let words = line.words.isEmpty ? [
                    FoliaWord(id: line.id, index: 0, text: line.text, startTime: line.startTime, endTime: line.endTime, graphemes: line.graphemes, isCJK: FoliaLyricDocument.containsCJK(line.text))
                ] : line.words
                let heroIdx = selectHeroIndex(in: words)
                let isCompact = size.width < 520
                let baseSize = min(max(min(size.width, size.height) * (isCompact ? 0.078 : 0.064), 24), 56) * CGFloat(input.fontScale)
                let built = buildStaticSlots(
                    words: words,
                    heroIndex: heroIdx,
                    line: line,
                    size: size,
                    baseFontSize: baseSize
                )
                layoutCache.key = key
                layoutCache.slots = built
                slots = built
            }

            let lookahead = line.wordLookahead
            let placements: [Placement] = slots.map { slot in
                let status: Placement.Status
                if playTime < slot.word.startTime - lookahead {
                    status = .waiting
                } else if playTime <= max(slot.word.endTime, slot.word.startTime + 0.16) {
                    status = .active
                } else {
                    status = .passed
                }
                return Placement(slot: slot, status: status)
            }

            // Draw decorative ambient accent beam behind active hero word
            if let hero = placements.first(where: { $0.slot.isHero }), hero.status != .waiting {
                let beamAlpha = (hero.status == .active ? 0.24 : 0.08) * lineFade
                var beamCtx = context
                beamCtx.translateBy(x: hero.slot.x, y: hero.slot.y)
                beamCtx.rotate(by: .degrees(hero.slot.rotateDeg - 4))
                let beamW = hero.slot.width * 1.45 + 90
                let beamH = hero.slot.fontSize * 0.16
                let beamRect = CGRect(x: -beamW * 0.5, y: hero.slot.fontSize * 0.34, width: beamW, height: beamH)
                beamCtx.fill(
                    Path(roundedRect: beamRect, cornerRadius: beamH * 0.5),
                    with: .linearGradient(
                        Gradient(colors: [.clear, input.palette.accentColor.opacity(beamAlpha), .clear]),
                        startPoint: CGPoint(x: beamRect.minX, y: beamRect.midY),
                        endPoint: CGPoint(x: beamRect.maxX, y: beamRect.midY)
                    )
                )
            }

            // Layered draw order: waiting first, passed second, active on top.
            for statusPass in [Placement.Status.waiting, .passed, .active] {
                for p in placements where p.status == statusPass {
                    drawPlacement(p, line: line, lineFade: lineFade, in: &context)
                }
            }
        }
    }

    private func selectHeroIndex(in words: [FoliaWord]) -> Int {
        guard !words.isEmpty else { return 0 }
        let count = words.count
        var bestIdx = 0
        var bestScore = -1.0
        for (idx, word) in words.enumerated() where word.isReadable {
            let semanticWeight = word.isCJK ? 0.28 : min(Double(word.text.count) * 0.09, 0.42)
            let centerBias = 1.0 - abs(Double(idx) - Double(count - 1) * 0.5) / max(Double(count), 1.0)
            let durationWeight = min(word.duration * 0.18, 0.35)
            let score = semanticWeight + centerBias * 0.25 + durationWeight
            if score > bestScore {
                bestScore = score
                bestIdx = idx
            }
        }
        return bestIdx
    }

    private func buildStaticSlots(
        words: [FoliaWord],
        heroIndex: Int,
        line: FoliaLine,
        size: CGSize,
        baseFontSize: CGFloat
    ) -> [StaticSlot] {
        let isCompact = size.width < 520
        let maxRowWidth = size.width * (isCompact ? 0.84 : 0.74)
        let centerY = size.height * (isCompact ? 0.44 : 0.47)

        struct RawSlot {
            let word: FoliaWord
            let isHero: Bool
            let fontSize: CGFloat
            let width: CGFloat
        }

        let slots: [RawSlot] = words.enumerated().map { idx, word in
            let isHero = idx == heroIndex
            let fs = isHero ? baseFontSize * 1.50 : baseFontSize * 0.96
            let w = FoliaTextMetrics.estimatedWidth(of: word.text, fontSize: fs)
            return RawSlot(word: word, isHero: isHero, fontSize: fs, width: w)
        }

        // Flow into balanced rows
        var rows: [[RawSlot]] = [[]]
        var rowW: CGFloat = 0
        let gap = baseFontSize * 0.24
        for slot in slots {
            let need = rows[rows.count - 1].isEmpty ? slot.width : gap + slot.width
            if !rows[rows.count - 1].isEmpty && rowW + need > maxRowWidth {
                rows.append([slot])
                rowW = slot.width
            } else {
                rows[rows.count - 1].append(slot)
                rowW += need
            }
        }

        let rowHeights = rows.map { row in (row.map(\.fontSize).max() ?? baseFontSize) * 1.38 }
        let totalH = rowHeights.reduce(0, +)
        var cursorY = centerY - totalH * 0.5
        var result: [StaticSlot] = []

        for (rIdx, row) in rows.enumerated() {
            let rH = rowHeights[rIdx]
            let rSpan = row.reduce(CGFloat(0)) { $0 + $1.width } + gap * CGFloat(max(row.count - 1, 0))
            let fitScale = rSpan > maxRowWidth ? maxRowWidth / rSpan : 1.0
            var cursorX = size.width * 0.5 - (rSpan * fitScale) * 0.5

            for slot in row {
                let s = FoliaDeterministicRandom.combine(line.seed, UInt64(slot.word.index &* 0x85EB_CA6B))
                let wordW = slot.width * fitScale
                let fs = slot.fontSize * fitScale
                let jitterX = CGFloat(FoliaDeterministicRandom.signed(s ^ 0x1A) * 10 * input.intensity.spreadScale)
                let jitterY = CGFloat(FoliaDeterministicRandom.signed(s ^ 0x2B) * (slot.isHero ? 6 : 16) * input.intensity.spreadScale)
                let rot = FoliaDeterministicRandom.signed(s ^ 0x3C) * (slot.isHero ? 3.5 : 5.5) * input.intensity.rotationScale
                let eX = CGFloat(FoliaDeterministicRandom.signed(s ^ 0x4D) * 26)
                let eY = CGFloat(FoliaDeterministicRandom.range(s ^ 0x5E, min: 14, max: 30))

                result.append(
                    StaticSlot(
                        word: slot.word,
                        isHero: slot.isHero,
                        x: cursorX + wordW * 0.5 + jitterX,
                        y: cursorY + rH * 0.5 + jitterY,
                        width: wordW,
                        fontSize: fs,
                        rotateDeg: rot,
                        entryOffsetX: eX,
                        entryOffsetY: eY
                    )
                )
                cursorX += wordW + gap * fitScale
            }
            cursorY += rH
        }
        return result
    }

    private func drawPlacement(
        _ p: Placement,
        line: FoliaLine,
        lineFade: Double,
        in context: inout GraphicsContext
    ) {
        let slot = p.slot
        let playTime = input.playbackTime
        let wordColor = slot.isHero ? input.palette.accent : input.palette.keywordRGB(at: slot.word.index)

        var ctx = context
        let alpha: Double
        let scale: CGFloat
        let ox: CGFloat
        let oy: CGFloat
        let textRGB: SIMD3<Double>
        let glowAmt: Double

        switch p.status {
        case .waiting:
            alpha = 0.14 * lineFade
            scale = 0.90
            ox = slot.entryOffsetX * 0.45
            oy = slot.entryOffsetY * 0.45
            textRGB = input.palette.secondaryText
            glowAmt = 0
        case .active:
            let elapsed = max(playTime - (slot.word.startTime - line.wordLookahead), 0)
            let spring = FoliaDeterministicRandom.dampedSpring(elapsed: elapsed, stiffness: 200, damping: 17)
            let progress = FoliaDeterministicRandom.clamped((playTime - slot.word.startTime) / slot.word.duration, to: 0...1)
            alpha = min(1.0, 0.45 + elapsed * 7.5) * lineFade
            scale = 0.85 + CGFloat(spring) * (slot.isHero ? 0.28 : 0.22) + CGFloat(input.audio.beatPulse * 0.05)
            ox = slot.entryOffsetX * CGFloat(1.0 - min(spring, 1.0))
            oy = slot.entryOffsetY * CGFloat(1.0 - min(spring, 1.0))
            textRGB = FoliaTypography.mixRGB(input.palette.primaryText, wordColor, t: 0.45 + sin(progress * .pi) * 0.55)
            glowAmt = (slot.isHero ? 1.15 : 0.85) * input.glowIntensity
        case .passed:
            let since = max(playTime - slot.word.endTime, 0)
            let settle = FoliaDeterministicRandom.easeOutCubic(since / 0.5)
            alpha = (slot.isHero ? 0.94 : 0.72) * lineFade
            scale = 1.0 + CGFloat((1.0 - settle) * 0.10)
            ox = 0
            oy = -CGFloat(min(since * 1.4, 5.0))
            textRGB = FoliaTypography.mixRGB(wordColor, input.palette.primaryText, t: slot.isHero ? 0.35 : 0.78)
            glowAmt = slot.isHero ? 0.36 * max(0, 1.0 - since / 2.2) * input.glowIntensity : 0
        }

        ctx.opacity = alpha
        ctx.translateBy(x: slot.x + ox, y: slot.y + oy)
        ctx.rotate(by: .degrees(slot.rotateDeg))
        ctx.scaleBy(x: scale, y: scale)

        let font = FoliaTypography.font(
            size: slot.fontSize,
            weight: slot.isHero ? .heavy : .semibold,
            serif: input.prefersSerif
        )
        let resolved = ctx.resolve(Text(verbatim: slot.word.text).font(font).foregroundColor(Color(foliaRGB: textRGB)))

        if glowAmt > 0.16 {
            let radius = slot.fontSize * (slot.isHero ? 0.30 : 0.22)
            let gColor = Color(foliaRGB: wordColor)
            ctx.drawLayer { layer in
                layer.addFilter(.shadow(color: gColor.opacity(min(0.90 * glowAmt, 0.95)), radius: radius))
                layer.draw(resolved, at: .zero, anchor: .center)
            }
        }
        ctx.draw(resolved, at: .zero, anchor: .center)

        // Subtle onset spark motes for active hero word
        if slot.isHero && p.status == .active && !input.reduceMotion {
            let elapsed = max(playTime - slot.word.startTime, 0)
            if elapsed < 0.65 {
                let sp = elapsed / 0.65
                for i in 0..<6 {
                    let s = FoliaDeterministicRandom.combine(line.seed, UInt64(i &* 977))
                    let angle = FoliaDeterministicRandom.unit(s ^ 0x1) * .pi * 2
                    let dist = (0.55 + CGFloat(FoliaDeterministicRandom.easeOutCubic(sp)) * 0.95) * slot.fontSize
                    let px = cos(angle) * dist * 1.4
                    let py = sin(angle) * dist * 0.75
                    let r = (1.0 - sp) * 3.0 + 0.8
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)),
                        with: .color(input.palette.accentColor.opacity((1.0 - sp) * 0.75))
                    )
                }
            }
        }
    }
}
