import SwiftUI

/// 绘光 (Lumiere): Volumetric stage-lighting PV where sweeping spotlight cones
/// illuminate atmospheric haze, drifting dust motes, and silhouettes of lyric words.
struct FoliaLumiereVisualizer: View {
    let input: FoliaVisualizerInput

    @State private var dustCache = DustCache()

    private struct DustMote {
        let x: Double
        let y: Double
        let speedX: Double
        let speedY: Double
        let radius: CGFloat
        let phase: Double
    }

    private final class DustCache {
        var seed: UInt64?
        var motes: [DustMote] = []

        func ensureBuilt(for seed: UInt64) {
            guard self.seed != seed else { return }
            self.seed = seed
            motes = (0..<42).map { i in
                let s = FoliaDeterministicRandom.combine(seed ^ 0x3A17_9C21, UInt64(i &* 48611))
                return DustMote(
                    x: FoliaDeterministicRandom.unit(s ^ 0x1),
                    y: FoliaDeterministicRandom.unit(s ^ 0x2),
                    speedX: FoliaDeterministicRandom.signed(s ^ 0x3) * 0.014,
                    speedY: -0.008 - FoliaDeterministicRandom.unit(s ^ 0x4) * 0.016,
                    radius: CGFloat(1.1 + FoliaDeterministicRandom.unit(s ^ 0x5) * 2.2),
                    phase: FoliaDeterministicRandom.unit(s ^ 0x6) * .pi * 2
                )
            }
        }
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 10, size.height > 10 else { return }
            dustCache.ensureBuilt(for: input.document.seed)

            let t = input.reduceMotion ? 0.0 : input.visualTime
            let beat = input.reduceMotion ? 0.0 : input.audio.beatPulse
            let bass = input.reduceMotion ? 0.0 : input.audio.bass

            // 1. Deep dark-field stage base
            let darkBase = FoliaTypography.mixRGB(SIMD3(0.02, 0.024, 0.042), input.palette.background, t: 0.35)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(foliaRGB: darkBase)))

            // 2. Define 4 sweeping volumetric spotlight cones from overhead rig anchors
            struct SpotBeam {
                let anchorX: CGFloat
                let targetX: CGFloat
                let halfSpread: CGFloat
                let color: Color
                let intensity: Double
            }

            let beamColors: [Color] = [
                input.palette.accentColor,
                input.palette.primaryTextColor,
                Color(foliaRGB: input.palette.keywordRGB(at: 1)),
                Color(foliaRGB: input.palette.keywordRGB(at: 2)),
            ]
            let beams: [SpotBeam] = (0..<4).map { i in
                let di = Double(i)
                let ax = size.width * (0.16 + CGFloat(i) * 0.226)
                let sway = sin(t * (0.34 + di * 0.11) + di * 1.7) * Double(size.width * 0.26)
                let tx = size.width * 0.5 + CGFloat(sway)
                let spread = size.width * CGFloat(0.11 + (i.isMultiple(of: 2) ? 0.04 : 0.02) + bass * 0.045)
                let gain = 0.22 + beat * 0.14 + (i == 1 ? 0.08 : 0.0)
                return SpotBeam(anchorX: ax, targetX: tx, halfSpread: spread, color: beamColors[i], intensity: gain)
            }

            context.drawLayer { layer in
                layer.blendMode = .plusLighter
                for b in beams {
                    var cone = Path()
                    cone.move(to: CGPoint(x: b.anchorX - 8, y: -10))
                    cone.addLine(to: CGPoint(x: b.anchorX + 8, y: -10))
                    cone.addLine(to: CGPoint(x: b.targetX + b.halfSpread, y: size.height + 20))
                    cone.addLine(to: CGPoint(x: b.targetX - b.halfSpread, y: size.height + 20))
                    cone.closeSubpath()

                    layer.fill(
                        cone,
                        with: .linearGradient(
                            Gradient(colors: [
                                b.color.opacity(b.intensity * 0.85),
                                b.color.opacity(b.intensity * 0.34),
                                .clear,
                            ]),
                            startPoint: CGPoint(x: b.anchorX, y: 0),
                            endPoint: CGPoint(x: b.targetX, y: size.height * 0.96)
                        )
                    )
                }

                // Soft atmospheric floor haze ribbon
                let hazeRect = CGRect(x: 0, y: size.height * 0.58, width: size.width, height: size.height * 0.42)
                layer.fill(
                    Path(hazeRect),
                    with: .linearGradient(
                        Gradient(colors: [.clear, input.palette.accentColor.opacity(0.08 + bass * 0.07), .clear]),
                        startPoint: CGPoint(x: 0, y: hazeRect.minY),
                        endPoint: CGPoint(x: 0, y: hazeRect.maxY)
                    )
                )
            }

            func beamIllumination(at pt: CGPoint) -> Double {
                var lit = 0.0
                for b in beams {
                    let frac = max(0, min(1, pt.y / max(size.height, 1)))
                    let cx = b.anchorX + (b.targetX - b.anchorX) * frac
                    let w = max(12, b.halfSpread * frac)
                    let dist = abs(pt.x - cx)
                    if dist < w {
                        let falloff = 1.0 - Double(dist / w)
                        lit += falloff * falloff * 0.85
                    }
                }
                return min(1.0, lit)
            }

            // 3. Drifting dust motes brightening inside spotlight cones
            for m in dustCache.motes {
                var mx = (m.x + t * m.speedX).truncatingRemainder(dividingBy: 1.0)
                var my = (m.y + t * m.speedY).truncatingRemainder(dividingBy: 1.0)
                if mx < 0 { mx += 1 }
                if my < 0 { my += 1 }
                let pt = CGPoint(x: mx * size.width, y: my * size.height)
                let lit = beamIllumination(at: pt)
                let alpha = 0.08 + lit * 0.62
                let r = m.radius * CGFloat(0.85 + lit * 0.55)
                context.fill(
                    Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)),
                    with: .color(Color.white.opacity(alpha))
                )
            }

            // 4. Lyrics illuminated by sweeping light beams & singing progress
            if let line = input.runtime.displayLine, !line.text.isEmpty {
                let playTime = input.playbackTime
                let exitElapsed = max(0, playTime - line.endTime)
                let rawLineFade = exitElapsed > 0 ? max(0, 1.0 - exitElapsed / 0.9) : 1.0
                let restingFloor = 0.48 + (input.reduceMotion ? 0 : sin(input.visualTime * 1.4) * 0.05)
                let lineFade = input.runtime.isInterlude ? max(rawLineFade, restingFloor) : rawLineFade
                if lineFade > 0.01 {
                    let words = line.words.isEmpty ? [
                        FoliaWord(id: line.id, index: 0, text: line.text, startTime: line.startTime, endTime: line.endTime, graphemes: line.graphemes, isCJK: FoliaLyricDocument.containsCJK(line.text))
                    ] : line.words

                    let fs = min(max(min(size.width, size.height) * 0.068, 24), 56) * CGFloat(input.fontScale)
                    let maxRowW = size.width * 0.78
                    let gap = fs * 0.24
                    var rows: [[FoliaWord]] = [[]]
                    var curW: CGFloat = 0
                    for w in words {
                        let ww = FoliaTextMetrics.estimatedWidth(of: w.text, fontSize: fs)
                        let need = rows[rows.count - 1].isEmpty ? ww : gap + ww
                        if !rows[rows.count - 1].isEmpty && curW + need > maxRowW {
                            rows.append([w])
                            curW = ww
                        } else {
                            rows[rows.count - 1].append(w)
                            curW += need
                        }
                    }

                    let rowH = fs * 1.42
                    var cy = size.height * 0.50 - CGFloat(rows.count) * rowH * 0.5 + rowH * 0.5
                    let font = FoliaTypography.font(size: fs, weight: .bold, serif: input.prefersSerif)

                    for row in rows {
                        let widths = row.map { FoliaTextMetrics.estimatedWidth(of: $0.text, fontSize: fs) }
                        let span = widths.reduce(0, +) + gap * CGFloat(max(row.count - 1, 0))
                        let fit = span > maxRowW ? maxRowW / span : 1.0
                        var cx = size.width * 0.5 - (span * fit) * 0.5

                        for (i, w) in row.enumerated() {
                            let ww = widths[i] * fit
                            let pt = CGPoint(x: cx + ww * 0.5, y: cy)
                            let lit = beamIllumination(at: pt)
                            let isWaiting = playTime < w.startTime - line.wordLookahead
                            let isActive = !isWaiting && playTime <= max(w.endTime, w.startTime + 0.16)
                            let baseOpacity = isActive ? 1.0 : (isWaiting ? 0.20 + lit * 0.34 : 0.62 + lit * 0.34)
                            let resolved = context.resolve(
                                Text(verbatim: w.text)
                                    .font(font)
                                    .foregroundColor(isActive ? .white : input.palette.primaryTextColor)
                            )

                            var wCtx = context
                            wCtx.opacity = min(1.0, baseOpacity) * lineFade
                            if (isActive || lit > 0.38) && input.glowIntensity > 0.08 {
                                let glowRadius = fs * CGFloat(isActive ? 0.26 : 0.16)
                                let gColor = isActive ? input.palette.accentColor : Color.white
                                wCtx.drawLayer { layer in
                                    layer.addFilter(.shadow(color: gColor.opacity(min(0.85, (isActive ? 0.72 : lit * 0.5) * input.glowIntensity)), radius: glowRadius))
                                    layer.draw(resolved, at: pt, anchor: .center)
                                }
                            }
                            wCtx.draw(resolved, at: pt, anchor: .center)
                            cx += ww + gap * fit
                        }
                        cy += rowH
                    }
                }
            }

            // 5. Minimal cinema viewfinder corner ticks
            let inset: CGFloat = 24
            let len: CGFloat = 18
            var ticks = Path()
            for (px, py, dx, dy) in [
                (inset, inset, len, len),
                (size.width - inset, inset, -len, len),
                (inset, size.height - inset, len, -len),
                (size.width - inset, size.height - inset, -len, -len),
            ] {
                ticks.move(to: CGPoint(x: px + dx, y: py))
                ticks.addLine(to: CGPoint(x: px, y: py))
                ticks.addLine(to: CGPoint(x: px, y: py + dy))
            }
            context.stroke(ticks, with: .color(.white.opacity(0.24)), lineWidth: 1.0)
        }
    }
}
