import SwiftUI

/// 商籁 (Sonnet): Kinetic graphic-design poster PV with 6 rotating shot compositions,
/// editorial outer frame, musical staff motion graphics, and hero-word hierarchy.
struct FoliaSonnetVisualizer: View {
    let input: FoliaVisualizerInput

    @State private var cache = ShotCache()

    private enum ShotKind: Int, CaseIterable {
        case editorialColumn
        case typeImpact
        case fragmentCollage
        case trackingRibbon
        case posterBlocks
        case quietTableau
    }

    private struct LayoutKey: Equatable {
        let lineID: String
        let widthBucket: Int
        let heightBucket: Int
        let fontScaleBucket: Int
    }

    private struct WordItem {
        let word: FoliaWord
        let isHero: Bool
        let x: CGFloat
        let y: CGFloat
        let width: CGFloat
        let fontSize: CGFloat
        let rotationDeg: Double
    }

    private struct CachedShot {
        let kind: ShotKind
        let items: [WordItem]
    }

    private final class ShotCache {
        var key: LayoutKey?
        var shot: CachedShot?
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 10, size.height > 10 else { return }
            guard let line = input.runtime.displayLine else { return }

            let playTime = input.playbackTime
            let exitElapsed = max(0, playTime - line.endTime)
            let rawLineFade = exitElapsed > 0 ? max(0, 1.0 - exitElapsed / 0.85) : 1.0
            let restingFloor = 0.48 + (input.reduceMotion ? 0 : sin(input.visualTime * 1.4) * 0.05)
            let lineFade = input.runtime.isInterlude ? max(rawLineFade, restingFloor) : rawLineFade
            guard lineFade > 0.01 else { return }

            let key = LayoutKey(
                lineID: line.id,
                widthBucket: Int((size.width / 24).rounded()),
                heightBucket: Int((size.height / 24).rounded()),
                fontScaleBucket: Int((input.fontScale * 20).rounded())
            )
            let shot: CachedShot
            if cache.key == key, let existing = cache.shot {
                shot = existing
            } else {
                let built = buildShot(line: line, size: size)
                cache.key = key
                cache.shot = built
                shot = built
            }

            let t = input.reduceMotion ? 0.0 : input.visualTime
            let accent = input.palette.accentColor
            let primary = input.palette.primaryTextColor
            let secondary = input.palette.secondaryTextColor

            // 1. Procedural editorial motion graphics behind typography
            drawMotionGraphics(
                shot: shot,
                line: line,
                size: size,
                time: t,
                fade: lineFade,
                accent: accent,
                secondary: secondary,
                in: &context
            )

            // 2. Render words according to shot template
            let pulse = input.reduceMotion ? 0.0 : input.audio.beatPulse
            for item in shot.items {
                let elapsed = max(0, playTime - (item.word.startTime - line.wordLookahead))
                let isWaiting = playTime < item.word.startTime - line.wordLookahead
                let isActive = !isWaiting && playTime <= max(item.word.endTime, item.word.startTime + 0.16)
                let enterP = isWaiting ? 0.0 : FoliaDeterministicRandom.easeOutCubic(min(1.0, elapsed / 0.28))

                var wCtx = context
                let alpha = (isWaiting ? 0.12 : (isActive ? 1.0 : 0.78)) * lineFade
                wCtx.opacity = alpha

                let slideX: CGFloat = isWaiting ? 18 : CGFloat((1.0 - enterP) * (item.isHero ? -28 : 22))
                let scale: CGFloat = item.isHero && isActive ? (1.0 + CGFloat(pulse * 0.045)) : 1.0
                wCtx.translateBy(x: item.x + slideX, y: item.y)
                wCtx.rotate(by: .degrees(item.rotationDeg))
                wCtx.scaleBy(x: scale, y: scale)

                if item.isHero && enterP > 0.05 {
                    let barH = item.fontSize * 0.16
                    let blockRect = CGRect(
                        x: -item.width * 0.52,
                        y: item.fontSize * 0.34,
                        width: item.width * 1.04 * CGFloat(enterP),
                        height: barH
                    )
                    wCtx.fill(Path(blockRect), with: .color(accent.opacity(isActive ? 0.88 : 0.45)))

                    if shot.kind == .posterBlocks {
                        let cardRect = CGRect(
                            x: -item.width * 0.56,
                            y: -item.fontSize * 0.62,
                            width: item.width * 1.12,
                            height: item.fontSize * 1.24
                        )
                        wCtx.fill(Path(cardRect), with: .color(accent.opacity(0.16)))
                        wCtx.stroke(Path(cardRect), with: .color(accent.opacity(0.55)), lineWidth: 1.2)
                    }
                }

                let weight: Font.Weight = item.isHero ? .black : (shot.kind == .quietTableau ? .medium : .bold)
                let font = FoliaTypography.font(size: item.fontSize, weight: weight, serif: input.prefersSerif || shot.kind == .editorialColumn)
                let color = (item.isHero && isActive) ? accent : primary
                let resolved = wCtx.resolve(Text(verbatim: item.word.text).font(font).foregroundColor(color))

                if item.isHero && isActive && input.glowIntensity > 0.08 {
                    wCtx.drawLayer { layer in
                        layer.addFilter(.shadow(color: accent.opacity(0.55 * input.glowIntensity), radius: item.fontSize * 0.18))
                        layer.draw(resolved, at: .zero, anchor: .center)
                    }
                }
                wCtx.draw(resolved, at: .zero, anchor: .center)
            }

            // 3. Outer editorial frame & crop marks
            if input.sonnetShowsOuterFrame {
                drawOuterFrame(line: line, size: size, time: t, fade: lineFade, color: primary, accent: accent, in: &context)
            }
        }
    }

    private func buildShot(line: FoliaLine, size: CGSize) -> CachedShot {
        let allKinds = ShotKind.allCases
        let rawIdx = Int(FoliaDeterministicRandom.combine(line.seed, 0x9F11) % UInt64(allKinds.count))
        let prevIdx = line.index > 0 ? Int(FoliaDeterministicRandom.combine(input.document.seed, UInt64(line.index - 1) &* 0x9F11) % UInt64(allKinds.count)) : -1
        let kind = allKinds[rawIdx == prevIdx ? (rawIdx + 1) % allKinds.count : rawIdx]

        let words = line.words.isEmpty ? [
            FoliaWord(id: line.id, index: 0, text: line.text, startTime: line.startTime, endTime: line.endTime, graphemes: line.graphemes, isCJK: FoliaLyricDocument.containsCJK(line.text))
        ] : line.words

        let heroIdx = pickHeroIndex(words)
        let isCompact = size.width < 520
        let baseFont = min(max(min(size.width, size.height) * (isCompact ? 0.072 : 0.062), 22), 52) * CGFloat(input.fontScale)
        let maxRowW = size.width * (isCompact ? 0.80 : 0.72)

        struct Raw {
            let word: FoliaWord
            let isHero: Bool
            let fs: CGFloat
            let w: CGFloat
        }

        let raws: [Raw] = words.enumerated().map { idx, w in
            let hero = idx == heroIdx
            let mult: CGFloat = switch kind {
            case .typeImpact: hero ? 1.78 : 0.82
            case .posterBlocks: hero ? 1.56 : 0.90
            case .quietTableau: hero ? 1.24 : 0.92
            default: hero ? 1.52 : 0.90
            }
            let fs = baseFont * mult
            return Raw(word: w, isHero: hero, fs: fs, w: FoliaTextMetrics.estimatedWidth(of: w.text, fontSize: fs))
        }

        var rows: [[Raw]] = [[]]
        var curW: CGFloat = 0
        let gap = baseFont * 0.24
        for r in raws {
            let need = rows[rows.count - 1].isEmpty ? r.w : gap + r.w
            if !rows[rows.count - 1].isEmpty && curW + need > maxRowW {
                rows.append([r])
                curW = r.w
            } else {
                rows[rows.count - 1].append(r)
                curW += need
            }
        }

        let rowHeights = rows.map { row in (row.map(\.fs).max() ?? baseFont) * 1.32 }
        let totalH = rowHeights.reduce(0, +)
        let anchorX: CGFloat = switch kind {
        case .editorialColumn: size.width * 0.16
        case .trackingRibbon: size.width * 0.5
        default: size.width * 0.5
        }
        var curY = size.height * 0.48 - totalH * 0.5
        var items: [WordItem] = []

        for (rIdx, row) in rows.enumerated() {
            let rH = rowHeights[rIdx]
            let rSpan = row.reduce(CGFloat(0)) { $0 + $1.w } + gap * CGFloat(max(row.count - 1, 0))
            let fit = rSpan > maxRowW ? maxRowW / rSpan : 1.0
            var curX: CGFloat
            switch kind {
            case .editorialColumn:
                curX = anchorX
            case .fragmentCollage:
                let shift = CGFloat(FoliaDeterministicRandom.signed(line.seed ^ UInt64(rIdx &* 131)) * Double(size.width * 0.08))
                curX = size.width * 0.5 - rSpan * fit * 0.5 + shift
            default:
                curX = size.width * 0.5 - rSpan * fit * 0.5
            }

            for r in row {
                let ww = r.w * fit
                let fs = r.fs * fit
                let s = FoliaDeterministicRandom.combine(line.seed, UInt64(r.word.index &* 0x45D9))
                let rot: Double = kind == .fragmentCollage
                    ? FoliaDeterministicRandom.signed(s) * 4.5 * input.intensity.rotationScale
                    : (kind == .trackingRibbon ? -2.0 * input.intensity.rotationScale : 0)
                let jitterY: CGFloat = kind == .fragmentCollage ? CGFloat(FoliaDeterministicRandom.signed(s ^ 0x55) * 12) : 0
                items.append(WordItem(word: r.word, isHero: r.isHero, x: curX + ww * 0.5, y: curY + rH * 0.5 + jitterY, width: ww, fontSize: fs, rotationDeg: rot))
                curX += ww + gap * fit
            }
            curY += rH
        }
        return CachedShot(kind: kind, items: items)
    }

    private func pickHeroIndex(_ words: [FoliaWord]) -> Int {
        var best = 0
        var bestScore = -1.0
        for (i, w) in words.enumerated() where w.isReadable {
            let lenScore = w.isCJK ? 0.35 : min(Double(w.text.count) * 0.08, 0.45)
            let score = lenScore + min(w.duration * 0.22, 0.4)
            if score > bestScore {
                bestScore = score
                best = i
            }
        }
        return best
    }

    private func drawMotionGraphics(
        shot: CachedShot,
        line: FoliaLine,
        size: CGSize,
        time: TimeInterval,
        fade: Double,
        accent: Color,
        secondary: Color,
        in context: inout GraphicsContext
    ) {
        let pulse = input.reduceMotion ? 0.0 : input.audio.beatPulse
        let cx = size.width * 0.5
        let cy = size.height * 0.48
        let minDim = min(size.width, size.height)

        // Concentric celestial rings
        var rings = Path()
        let r1 = minDim * (0.28 + CGFloat(pulse * 0.02))
        let r2 = minDim * 0.40
        rings.addEllipse(in: CGRect(x: cx - r1, y: cy - r1, width: r1 * 2, height: r1 * 2))
        rings.addEllipse(in: CGRect(x: cx - r2, y: cy - r2, width: r2 * 2, height: r2 * 2))
        context.stroke(rings, with: .color(secondary.opacity(0.11 * fade)), lineWidth: 1.0)

        // 5-line musical staff gently waving across background
        var staff = Path()
        let staffBaseY = shot.kind == .trackingRibbon ? size.height * 0.48 : size.height * 0.72
        for k in -2...2 {
            let baseY = staffBaseY + CGFloat(k) * 9
            var x: CGFloat = 0
            var first = true
            while x <= size.width {
                let wy = baseY + CGFloat(sin(Double(x) * 0.008 + time * 1.1 + Double(k) * 0.22) * (5 + pulse * 6))
                if first {
                    staff.move(to: CGPoint(x: x, y: wy))
                    first = false
                } else {
                    staff.addLine(to: CGPoint(x: x, y: wy))
                }
                x += 28
            }
        }
        context.stroke(staff, with: .color(accent.opacity(0.14 * fade)), lineWidth: 0.9)

        // Subtle architectural crosshair lines
        var cross = Path()
        cross.move(to: CGPoint(x: cx, y: size.height * 0.14))
        cross.addLine(to: CGPoint(x: cx, y: size.height * 0.84))
        cross.move(to: CGPoint(x: size.width * 0.10, y: cy))
        cross.addLine(to: CGPoint(x: size.width * 0.90, y: cy))
        context.stroke(cross, with: .color(secondary.opacity(0.06 * fade)), style: StrokeStyle(lineWidth: 0.75, dash: [4, 6]))

        // Editorial corner dot matrix
        var dots = Path()
        let dotOriginX = size.width * 0.78
        let dotOriginY = size.height * 0.18
        for r in 0..<4 {
            for c in 0..<6 {
                let dx = dotOriginX + CGFloat(c) * 10
                let dy = dotOriginY + CGFloat(r) * 10
                dots.addEllipse(in: CGRect(x: dx - 1.2, y: dy - 1.2, width: 2.4, height: 2.4))
            }
        }
        context.fill(dots, with: .color(accent.opacity(0.24 * fade)))
    }

    private func drawOuterFrame(
        line: FoliaLine,
        size: CGSize,
        time: TimeInterval,
        fade: Double,
        color: Color,
        accent: Color,
        in context: inout GraphicsContext
    ) {
        let inset = min(size.width, size.height) * 0.048
        let rect = CGRect(x: inset, y: inset, width: size.width - inset * 2, height: size.height - inset * 2)
        context.stroke(Path(rect), with: .color(color.opacity(0.14 * fade)), lineWidth: 0.8)

        let tick: CGFloat = 14
        var corners = Path()
        for (px, py, dx, dy) in [
            (rect.minX, rect.minY, tick, tick),
            (rect.maxX, rect.minY, -tick, tick),
            (rect.minX, rect.maxY, tick, -tick),
            (rect.maxX, rect.maxY, -tick, -tick),
        ] {
            corners.move(to: CGPoint(x: px + dx, y: py))
            corners.addLine(to: CGPoint(x: px, y: py))
            corners.addLine(to: CGPoint(x: px, y: py + dy))
        }
        context.stroke(corners, with: .color(accent.opacity(0.55 * fade)), lineWidth: 1.5)

        let tag = String(format: "NO.%02d  //  SONNET", max(1, line.index + 1))
        let resolvedTag = context.resolve(
            Text(verbatim: tag)
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundColor(color.opacity(0.52 * fade))
        )
        context.draw(resolvedTag, at: CGPoint(x: rect.maxX - 8, y: rect.minY + 12), anchor: .trailing)

        let secs = max(0, Int(input.playbackTime))
        let tc = String(format: "%02d:%02d", secs / 60, secs % 60)
        let resolvedTC = context.resolve(
            Text(verbatim: tc)
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundColor(accent.opacity(0.58 * fade))
        )
        context.draw(resolvedTC, at: CGPoint(x: rect.maxX - 8, y: rect.maxY - 12), anchor: .trailing)
    }
}
