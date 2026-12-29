import SwiftUI

/// 凝彩 (Tempera): Printmaking & collage PV with bold geometric color planes,
/// engraved hatching lines, halftone circles, stamp numerals, and inverted typography.
struct FoliaTemperaVisualizer: View {
    let input: FoliaVisualizerInput

    var body: some View {
        Canvas { context, size in
            guard size.width > 10, size.height > 10 else { return }
            guard let line = input.runtime.displayLine else { return }

            let playTime = input.playbackTime
            let exitElapsed = max(0, playTime - line.endTime)
            let rawLineFade = exitElapsed > 0 ? max(0, 1.0 - exitElapsed / 0.72) : 1.0
            let restingFloor = 0.48 + (input.reduceMotion ? 0 : sin(input.visualTime * 1.4) * 0.05)
            let lineFade = input.runtime.isInterlude ? max(rawLineFade, restingFloor) : rawLineFade
            guard lineFade > 0.01 else { return }

            let s = line.seed
            let isFlash = input.temperaHighContrastBlocks && line.isChorus && input.audio.beatPulse > 0.72 && !input.reduceMotion
            let accent = input.palette.accentColor
            let secondary = Color(foliaRGB: input.palette.keywordRGB(at: line.index + 1))
            let cream = Color(red: 0.965, green: 0.945, blue: 0.898)
            let deepInk = Color(red: 0.075, green: 0.078, blue: 0.105)

            // 1. Base editorial print paper
            let bgColor = isFlash ? cream.opacity(0.92 * lineFade) : input.palette.backgroundColor.opacity(0.55 * lineFade)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(bgColor))

            // 2. Bold geometric collage color planes (hard-cut per line)
            let panelLayout = Int(s % 4)
            let panelRect: CGRect
            let secondaryRect: CGRect
            switch panelLayout {
            case 0:
                panelRect = CGRect(x: size.width * 0.08, y: size.height * 0.24, width: size.width * 0.62, height: size.height * 0.50)
                secondaryRect = CGRect(x: size.width * 0.64, y: size.height * 0.16, width: size.width * 0.26, height: size.height * 0.34)
            case 1:
                panelRect = CGRect(x: size.width * 0.24, y: size.height * 0.22, width: size.width * 0.68, height: size.height * 0.48)
                secondaryRect = CGRect(x: size.width * 0.06, y: size.height * 0.46, width: size.width * 0.28, height: size.height * 0.32)
            case 2:
                panelRect = CGRect(x: size.width * 0.14, y: size.height * 0.28, width: size.width * 0.72, height: size.height * 0.42)
                secondaryRect = CGRect(x: size.width * 0.18, y: size.height * 0.14, width: size.width * 0.24, height: size.height * 0.22)
            default:
                panelRect = CGRect(x: size.width * 0.10, y: size.height * 0.20, width: size.width * 0.54, height: size.height * 0.54)
                secondaryRect = CGRect(x: size.width * 0.56, y: size.height * 0.44, width: size.width * 0.34, height: size.height * 0.32)
            }

            let primaryPanelColor: Color = input.temperaHighContrastBlocks
                ? (isFlash ? deepInk : cream)
                : input.palette.backgroundColor.opacity(0.84)
            let secondaryPanelColor = isFlash ? secondary.opacity(0.92) : accent.opacity(0.88)

            let dropShift: CGFloat = 10
            context.fill(Path(panelRect.offsetBy(dx: dropShift, dy: dropShift)), with: .color(Color.black.opacity(0.28 * lineFade)))
            context.fill(Path(secondaryRect), with: .color(secondaryPanelColor.opacity(lineFade)))

            // Engraved diagonal hatching lines over secondary panel
            var hatch = Path()
            let step: CGFloat = 9
            var hx = secondaryRect.minX - secondaryRect.height
            while hx < secondaryRect.maxX {
                let p1 = CGPoint(x: max(secondaryRect.minX, hx), y: secondaryRect.minY + max(0, secondaryRect.minX - hx))
                let p2 = CGPoint(x: min(secondaryRect.maxX, hx + secondaryRect.height), y: min(secondaryRect.maxY, secondaryRect.minY + (secondaryRect.maxX - hx)))
                if p1.y <= secondaryRect.maxY && p2.x >= secondaryRect.minX {
                    hatch.move(to: p1)
                    hatch.addLine(to: p2)
                }
                hx += step
            }
            context.stroke(hatch, with: .color(deepInk.opacity(0.22 * lineFade)), lineWidth: 1.0)

            // Main high-contrast card
            context.fill(Path(panelRect), with: .color(primaryPanelColor.opacity(0.96 * lineFade)))
            context.stroke(Path(panelRect), with: .color((isFlash ? cream : deepInk).opacity(0.32 * lineFade)), lineWidth: 1.5)

            // Halftone decorative circle badge
            let badgeR = min(size.width, size.height) * 0.085
            let badgeCenter = CGPoint(x: panelRect.maxX - badgeR * 0.35, y: panelRect.minY + badgeR * 0.25)
            context.fill(
                Path(ellipseIn: CGRect(x: badgeCenter.x - badgeR, y: badgeCenter.y - badgeR, width: badgeR * 2, height: badgeR * 2)),
                with: .color(secondary.opacity(0.84 * lineFade))
            )

            // Stamp numeral inside badge
            let stampText = context.resolve(
                Text(verbatim: String(format: "%02d", max(1, line.index + 1)))
                    .font(.system(size: badgeR * 0.68, weight: .black).monospacedDigit())
                    .foregroundColor(deepInk.opacity(0.92 * lineFade))
            )
            context.draw(stampText, at: badgeCenter, anchor: .center)

            // 3. Words stamped onto main panel with crisp contrast inversion
            let words = line.words.isEmpty ? [
                FoliaWord(id: line.id, index: 0, text: line.text, startTime: line.startTime, endTime: line.endTime, graphemes: line.graphemes, isCJK: FoliaLyricDocument.containsCJK(line.text))
            ] : line.words

            let baseFs = min(max(panelRect.height * 0.16, 22), 48) * CGFloat(input.fontScale)
            let maxRowW = panelRect.width * 0.84
            let gap = baseFs * 0.22

            var rows: [[FoliaWord]] = [[]]
            var curW: CGFloat = 0
            for w in words {
                let ww = FoliaTextMetrics.estimatedWidth(of: w.text, fontSize: baseFs)
                let need = rows[rows.count - 1].isEmpty ? ww : gap + ww
                if !rows[rows.count - 1].isEmpty && curW + need > maxRowW {
                    rows.append([w])
                    curW = ww
                } else {
                    rows[rows.count - 1].append(w)
                    curW += need
                }
            }

            let rowH = baseFs * 1.38
            let totalH = CGFloat(rows.count) * rowH
            var cy = panelRect.midY - totalH * 0.5 + rowH * 0.5
            let textOnPanel: Color = input.temperaHighContrastBlocks ? (isFlash ? cream : deepInk) : input.palette.primaryTextColor

            for row in rows {
                let widths = row.map { FoliaTextMetrics.estimatedWidth(of: $0.text, fontSize: baseFs) }
                let rowSpan = widths.reduce(0, +) + gap * CGFloat(max(row.count - 1, 0))
                let fit = rowSpan > maxRowW ? maxRowW / rowSpan : 1.0
                let fs = baseFs * fit
                var cx = panelRect.midX - (rowSpan * fit) * 0.5

                for (i, w) in row.enumerated() {
                    let ww = widths[i] * fit
                    let elapsed = max(0, playTime - (w.startTime - line.wordLookahead))
                    let isWaiting = playTime < w.startTime - line.wordLookahead
                    let isActive = !isWaiting && playTime <= max(w.endTime, w.startTime + 0.16)
                    let spring = isWaiting ? 0.0 : FoliaDeterministicRandom.dampedSpring(elapsed: elapsed, stiffness: 280, damping: 18)

                    var wCtx = context
                    wCtx.opacity = (isWaiting ? 0.16 : 1.0) * lineFade
                    let ws = FoliaDeterministicRandom.combine(line.seed, UInt64(w.index &* 9973))
                    let rot = FoliaDeterministicRandom.signed(ws) * 2.8 * input.intensity.rotationScale
                    let scale = isWaiting ? 0.88 : (0.90 + CGFloat(spring) * 0.14)
                    wCtx.translateBy(x: cx + ww * 0.5, y: cy)
                    wCtx.rotate(by: .degrees(rot))
                    wCtx.scaleBy(x: scale, y: scale)

                    if isActive {
                        let highlight = CGRect(x: -ww * 0.54, y: -fs * 0.58, width: ww * 1.08, height: fs * 1.16)
                        wCtx.fill(Path(highlight), with: .color(accent.opacity(0.95)))
                    }

                    let resolved = wCtx.resolve(
                        Text(verbatim: w.text)
                            .font(FoliaTypography.font(size: fs, weight: .black, serif: input.prefersSerif))
                            .foregroundColor(isActive ? deepInk : textOnPanel)
                    )
                    wCtx.draw(resolved, at: .zero, anchor: .center)
                    cx += ww + gap * fit
                }
                cy += rowH
            }
        }
    }
}
