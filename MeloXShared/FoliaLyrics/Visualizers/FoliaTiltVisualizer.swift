import SwiftUI

/// 倾诉 (Tilt): Splits lyrics into 1–4 typographic segments with one featured large
/// italic accent row featuring alternating up/down (±fontPx/6) character stagger,
/// sequential row reveal, short-final-line 1.18x boost, and per-grapheme sine-pulse.
struct FoliaTiltVisualizer: View {
    let input: FoliaVisualizerInput

    @State private var layoutCache = LayoutCache()

    private struct LayoutKey: Equatable {
        let lineID: String
        let widthBucket: Int
        let heightBucket: Int
        let fontScaleBucket: Int
        let isCompact: Bool
    }

    private struct CachedSegment {
        let segment: Segment
        let charWidths: [CGFloat]
        let totalWidth: CGFloat
    }

    private final class LayoutCache {
        var key: LayoutKey?
        var baseFontSize: CGFloat = 44
        var segments: [CachedSegment] = []
    }

    private struct Segment {
        let graphemes: [FoliaGrapheme]
        let text: String
        let startTime: TimeInterval
        let endTime: TimeInterval
        let isTilt: Bool
        let isShortLastLine: Bool
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 10, size.height > 10 else { return }
            guard let line = input.runtime.displayLine else { return }

            let graphemes = line.graphemes
            guard !graphemes.isEmpty else { return }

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
                heightBucket: Int((size.height / 24).rounded()),
                fontScaleBucket: Int((input.fontScale * 20).rounded()),
                isCompact: isCompact
            )
            let baseFontSize: CGFloat
            let cachedSegments: [CachedSegment]
            if layoutCache.key == key {
                baseFontSize = layoutCache.baseFontSize
                cachedSegments = layoutCache.segments
            } else {
                let segments = splitIntoSegments(line: line)
                guard !segments.isEmpty else { return }

                let maxWidth = size.width * (isCompact ? 0.86 : 0.78)
                var fs = min(max(min(size.width, size.height) * (isCompact ? 0.095 : 0.088), 28), 76) * CGFloat(input.fontScale)
                let widest = segments.map { FoliaTextMetrics.estimatedWidth(of: $0.text, fontSize: fs) * ($0.isShortLastLine ? 1.18 : 1.0) }.max() ?? 1
                if widest > maxWidth {
                    fs = max(fs * (maxWidth / widest), 20)
                }
                let rowPitch = fs * 1.48
                let totalH = CGFloat(segments.count) * rowPitch
                let fitY = min(1.0, (size.height * 0.62) / max(totalH, 1))
                fs *= fitY

                let measured: [CachedSegment] = segments.map { seg in
                    let boost: CGFloat = seg.isShortLastLine ? 1.18 : 1.0
                    let segFS = fs * boost
                    let tracking: CGFloat = seg.isTilt ? segFS * 0.04 : 0
                    let widths = seg.graphemes.map { FoliaTextMetrics.estimatedWidth(of: $0.text, fontSize: segFS) }
                    let totalW = widths.reduce(0, +) + tracking * CGFloat(max(seg.graphemes.count - 1, 0))
                    return CachedSegment(segment: seg, charWidths: widths, totalWidth: totalW)
                }
                layoutCache.key = key
                layoutCache.baseFontSize = fs
                layoutCache.segments = measured
                baseFontSize = fs
                cachedSegments = measured
            }
            guard !cachedSegments.isEmpty else { return }

            let effectivePitch = baseFontSize * 1.48
            let startY = size.height * (isCompact ? 0.44 : 0.47) - CGFloat(cachedSegments.count - 1) * effectivePitch * 0.5

            for (segIdx, cached) in cachedSegments.enumerated() {
                let seg = cached.segment
                let isVisible = playTime >= seg.startTime - 0.14
                guard isVisible else { continue }

                let enterElapsed = max(playTime - (seg.startTime - 0.14), 0)
                let enterProgress = input.reduceMotion ? 1.0 : FoliaDeterministicRandom.easeOutCubic(enterElapsed / 0.34)
                let slideY = CGFloat((1.0 - enterProgress) * 26.0)
                let segAlpha = enterProgress * lineFade

                let boost: CGFloat = seg.isShortLastLine ? 1.18 : 1.0
                let segFontSize = baseFontSize * boost
                let segY = startY + CGFloat(segIdx) * effectivePitch + slideY
                let yStagger = seg.isTilt ? segFontSize / 6.0 : 0

                let font = FoliaTypography.font(
                    size: segFontSize,
                    weight: seg.isTilt ? .light : .semibold,
                    serif: input.prefersSerif,
                    italic: seg.isTilt
                )

                let baseRGB = seg.isTilt ? input.palette.accent : input.palette.primaryText
                let accentRGB = seg.isTilt ? input.palette.primaryText : input.palette.accent

                let charWidths = cached.charWidths
                let tracking: CGFloat = seg.isTilt ? segFontSize * 0.04 : 0
                var cursorX = size.width * 0.5 - cached.totalWidth * 0.5
                var visibleIndex = 0

                for (gIdx, g) in seg.graphemes.enumerated() {
                    let gW = charWidths[gIdx]
                    let midX = cursorX + gW * 0.5
                    cursorX += gW + tracking

                    if g.isWhitespace { continue }

                    let staggerOffset = seg.isTilt ? (visibleIndex.isMultiple(of: 2) ? -yStagger : yStagger) : 0
                    visibleIndex += 1

                    let pulse = charPulseIntensity(playbackTime: playTime, grapheme: g)
                    let scale: CGFloat = input.reduceMotion ? 1.0 : (1.0 + CGFloat(pulse) * 0.16)
                    let colorRGB = FoliaTypography.mixRGB(baseRGB, accentRGB, t: pulse * (seg.isTilt ? 0.35 : 0.72))

                    var charCtx = context
                    charCtx.opacity = segAlpha * (playTime >= g.startTime - 0.08 ? 1.0 : 0.42)
                    charCtx.translateBy(x: midX, y: segY + staggerOffset)
                    charCtx.scaleBy(x: scale, y: scale)

                    let resolved = charCtx.resolve(Text(verbatim: g.text).font(font).foregroundColor(Color(foliaRGB: colorRGB)))
                    if pulse > 0.35 && input.glowIntensity > 0.08 {
                        let gColor = Color(foliaRGB: seg.isTilt ? input.palette.accent : input.palette.glow)
                        charCtx.drawLayer { layer in
                            layer.addFilter(.shadow(color: gColor.opacity(min(0.82 * pulse * input.glowIntensity, 0.92)), radius: segFontSize * 0.22))
                            layer.draw(resolved, at: .zero, anchor: .center)
                        }
                    }
                    charCtx.draw(resolved, at: .zero, anchor: .center)
                }
            }
        }
    }

    private func charPulseIntensity(playbackTime: TimeInterval, grapheme: FoliaGrapheme) -> Double {
        let rawDuration = max(grapheme.endTime - grapheme.startTime, 0.05)
        let duration = min(max(rawDuration, 0.20), 0.85)
        let elapsed = playbackTime - grapheme.startTime
        if elapsed < 0 { return 0 }
        if elapsed <= duration {
            return sin((elapsed / duration) * .pi)
        }
        let after = elapsed - duration
        let ramp = duration * 1.2
        if after >= ramp { return 0.22 }
        return 0.22 * (after / ramp)
    }

    private func splitIntoSegments(line: FoliaLine) -> [Segment] {
        let graphemes = line.graphemes
        guard !graphemes.isEmpty else { return [] }

        let nonSpaceCount = graphemes.filter { !$0.isWhitespace }.count
        if line.isInterlude || nonSpaceCount <= 5 {
            return [
                Segment(
                    graphemes: graphemes,
                    text: line.text,
                    startTime: line.startTime,
                    endTime: line.endTime,
                    isTilt: nonSpaceCount > 2,
                    isShortLastLine: false
                )
            ]
        }

        // Log-length line count matching folia-major's determineLineCount
        let normalized = log(Double(nonSpaceCount) + 4.0) / log(24.0)
        let jitter = 0.72 + FoliaDeterministicRandom.unit(line.seed ^ 0x101) * 0.56
        let score = normalized * jitter
        let desiredCount: Int
        if score < 0.52 { desiredCount = 2 }
        else if score < 1.02 { desiredCount = 2 }
        else if score < 1.48 { desiredCount = 3 }
        else { desiredCount = 4 }

        // Split cleanly at word boundaries when possible
        let words = line.words
        var buckets: [[FoliaGrapheme]] = []
        if words.count >= desiredCount {
            var remaining = words.count
            var cursor = 0
            for c in 0..<desiredCount {
                let left = desiredCount - c
                let take = left == 1 ? remaining : max(1, Int((Double(remaining) / Double(left)).rounded()))
                let slice = words[cursor..<(cursor + take)]
                var segGraphemes: [FoliaGrapheme] = []
                for (i, word) in slice.enumerated() {
                    if i > 0 && !word.isCJK {
                        segGraphemes.append(FoliaGrapheme(text: " ", startTime: word.startTime, endTime: word.startTime, wordIndex: word.index, isWhitespace: true))
                    }
                    segGraphemes.append(contentsOf: word.graphemes)
                }
                buckets.append(segGraphemes)
                cursor += take
                remaining -= take
            }
        } else {
            let chunk = max(1, Int((Double(graphemes.count) / Double(desiredCount)).rounded(.up)))
            var i = 0
            while i < graphemes.count {
                let end = min(i + chunk, graphemes.count)
                buckets.append(Array(graphemes[i..<end]))
                i = end
            }
        }

        let tiltPick = Int(FoliaDeterministicRandom.unit(line.seed ^ 0x202) * Double(buckets.count)) % max(buckets.count, 1)

        return buckets.enumerated().compactMap { idx, items in
            let text = items.map(\.text).joined().trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { return nil }
            let isShortLast: Bool
            if idx == buckets.count - 1 && buckets.count >= 2 {
                let prevLen = buckets[idx - 1].filter { !$0.isWhitespace }.count
                let curLen = items.filter { !$0.isWhitespace }.count
                isShortLast = curLen <= 2 && curLen * 2 <= prevLen && idx != tiltPick
            } else {
                isShortLast = false
            }
            return Segment(
                graphemes: items,
                text: text,
                startTime: items.first?.startTime ?? line.startTime,
                endTime: items.last?.endTime ?? line.endTime,
                isTilt: idx == tiltPick,
                isShortLastLine: isShortLast
            )
        }
    }
}
