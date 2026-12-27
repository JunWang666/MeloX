import SwiftUI

/// 隐喻 (Metaphor): Experimental paper-and-ink physics animation featuring flat 2D orthographic cuts,
/// progressive scientific lineart diagrams, spiral metaball collisions, and archival crop marks.
struct FoliaMetaphorVisualizer: View {
    let input: FoliaVisualizerInput

    private var formulas: [String] {
        ["ΔE·Δt ≥ ħ/2", "λ = h / p", "S = ∫ L dt", "∇·E = ρ/ε₀", "ψ(x,t) = Ae^{i(kx−ωt)}", "E² = p²c² + m²c⁴"]
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 10, size.height > 10 else { return }

            let activeLine = input.runtime.activeLine ?? input.runtime.recentCompletedLine
            let isNegativeShot = (activeLine?.isChorus == true) && Int(activeLine?.index ?? 0).isMultiple(of: 2)
            let isLightPaper = input.metaphorInvertColors != isNegativeShot

            let paperColor = isLightPaper
                ? Color(red: 0.953, green: 0.937, blue: 0.902)
                : Color(red: 0.055, green: 0.058, blue: 0.072)
            let inkColor = isLightPaper
                ? Color(red: 0.078, green: 0.086, blue: 0.106)
                : Color(red: 0.945, green: 0.930, blue: 0.895)
            let accent = input.palette.accentColor
            let subtleInk = inkColor.opacity(0.26)

            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(paperColor))

            // Subtle architectural halftone dot clusters on paper margins
            var dots = Path()
            let step: CGFloat = 22
            for row in 0..<6 {
                for col in 0..<8 {
                    let dx = 48 + CGFloat(col) * step
                    let dy = 68 + CGFloat(row) * step
                    dots.addEllipse(in: CGRect(x: dx - 1.4, y: dy - 1.4, width: 2.8, height: 2.8))
                }
            }
            for row in 0..<5 {
                for col in 0..<7 {
                    let dx = size.width - 190 + CGFloat(col) * step
                    let dy = size.height - 170 + CGFloat(row) * step
                    dots.addEllipse(in: CGRect(x: dx - 1.2, y: dy - 1.2, width: 2.4, height: 2.4))
                }
            }
            context.fill(dots, with: .color(inkColor.opacity(0.08)))

            let seed = activeLine?.seed ?? input.document.seed
            let t = input.reduceMotion ? 0.0 : input.visualTime
            let lineProgress = activeLine.map { FoliaDeterministicRandom.clamped((input.playbackTime - $0.startTime) / $0.duration, to: 0...1) } ?? 0.5

            // 1. Progressive scientific lineart diagrams in outer negative space
            let figRadius = min(size.width, size.height) * 0.145
            let leftCenter = CGPoint(x: size.width * 0.16, y: size.height * 0.34)
            let rightCenter = CGPoint(x: size.width * 0.84, y: size.height * 0.64)
            let figKindA = Int(seed % 6)
            let figKindB = Int((seed &>> 4) % 6)
            drawScientificFigure(kind: figKindA, center: leftCenter, radius: figRadius, progress: min(1.0, lineProgress * 1.4), color: subtleInk, accent: accent.opacity(0.55), in: &context)
            drawScientificFigure(kind: figKindB == figKindA ? (figKindB + 1) % 6 : figKindB, center: rightCenter, radius: figRadius * 0.92, progress: min(1.0, max(0, lineProgress * 1.3 - 0.1)), color: subtleInk, accent: accent.opacity(0.55), in: &context)

            // Italic serif formula annotations
            let fA = formulas[Int(seed % UInt64(formulas.count))]
            let fB = formulas[Int((seed &>> 7) % UInt64(formulas.count))]
            let resA = context.resolve(Text(verbatim: fA).font(.system(size: 13, weight: .regular, design: .serif).italic()).foregroundColor(inkColor.opacity(0.42)))
            let resB = context.resolve(Text(verbatim: fB).font(.system(size: 13, weight: .regular, design: .serif).italic()).foregroundColor(inkColor.opacity(0.42)))
            context.draw(resA, at: CGPoint(x: leftCenter.x, y: leftCenter.y + figRadius + 18), anchor: .center)
            context.draw(resB, at: CGPoint(x: rightCenter.x, y: rightCenter.y + figRadius + 12), anchor: .center)

            // 2. Metaball collision experiment (two spheres converging -> shockwave + spiral debris)
            drawCollisionExperiment(size: size, time: t, seed: seed, ink: inkColor, accent: accent, in: &context)

            // 3. Flat 2D orthographic lyric typography with stepped zoom cuts
            if let line = activeLine, !line.text.isEmpty {
                let isCompact = size.width < 520
                let baseFs = min(max(min(size.width, size.height) * (isCompact ? 0.072 : 0.068), 26), 58) * CGFloat(input.fontScale)
                // Stepped camera zoom (no fake 3D tilt)
                let zoomTier: CGFloat = lineProgress < 0.34 ? 1.04 : (lineProgress < 0.68 ? 1.00 : 0.94)
                let driftX: CGFloat = input.reduceMotion ? 0 : CGFloat(sin(t * 0.28) * 6)

                let words = line.words.isEmpty ? [
                    FoliaWord(id: line.id, index: 0, text: line.text, startTime: line.startTime, endTime: line.endTime, graphemes: line.graphemes, isCJK: FoliaLyricDocument.containsCJK(line.text))
                ] : line.words
                let maxRowW = size.width * 0.64
                let gap = baseFs * 0.26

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

                var lyCtx = context
                lyCtx.translateBy(x: size.width * 0.5 + driftX, y: size.height * 0.49)
                lyCtx.scaleBy(x: zoomTier, y: zoomTier)

                let rowH = baseFs * 1.44
                var cy = -CGFloat(rows.count) * rowH * 0.5 + rowH * 0.5
                for row in rows {
                    let widths = row.map { FoliaTextMetrics.estimatedWidth(of: $0.text, fontSize: baseFs) }
                    let span = widths.reduce(0, +) + gap * CGFloat(max(row.count - 1, 0))
                    let fit = span > maxRowW ? maxRowW / span : 1.0
                    let fs = baseFs * fit
                    var cx = -(span * fit) * 0.5
                    for (i, w) in row.enumerated() {
                        let ww = widths[i] * fit
                        let isWaiting = input.playbackTime < w.startTime - line.wordLookahead
                        let isActive = !isWaiting && input.playbackTime <= max(w.endTime, w.startTime + 0.16)
                        let font = FoliaTypography.font(size: fs, weight: w.isCJK ? .medium : .light, serif: input.prefersSerif)
                        let col = isActive ? accent : inkColor.opacity(isWaiting ? 0.18 : 0.90)
                        let resolved = lyCtx.resolve(Text(verbatim: w.text).font(font).foregroundColor(col))
                        lyCtx.draw(resolved, at: CGPoint(x: cx + ww * 0.5, y: cy), anchor: .center)
                        if isActive {
                            let ulRect = CGRect(x: cx, y: cy + fs * 0.56, width: ww, height: 1.8)
                            lyCtx.fill(Path(ulRect), with: .color(accent))
                        }
                        cx += ww + gap * fit
                    }
                    cy += rowH
                }
            }

            // 4. Fixed 4-corner archival crop marks
            let inset: CGFloat = 22
            let arm: CGFloat = 14
            var crops = Path()
            for (px, py, dx, dy) in [
                (inset, inset, arm, arm),
                (size.width - inset, inset, -arm, arm),
                (inset, size.height - inset, arm, -arm),
                (size.width - inset, size.height - inset, -arm, -arm),
            ] {
                crops.move(to: CGPoint(x: px + dx, y: py))
                crops.addLine(to: CGPoint(x: px, y: py))
                crops.addLine(to: CGPoint(x: px, y: py + dy))
            }
            context.stroke(crops, with: .color(inkColor.opacity(0.45)), lineWidth: 1.1)
        }
    }

    private func drawCollisionExperiment(
        size: CGSize,
        time: TimeInterval,
        seed: UInt64,
        ink: Color,
        accent: Color,
        in context: inout GraphicsContext
    ) {
        let cycle = 3.2
        let phase = time.truncatingRemainder(dividingBy: cycle)
        let origin = CGPoint(x: size.width * 0.5, y: size.height * 0.49)
        let impactTime = 1.0

        if phase < impactTime {
            // Two ink spheres accelerating toward collision center
            let u = phase / impactTime
            let dist = CGFloat((1.0 - u * u) * Double(min(size.width, size.height) * 0.36))
            let r: CGFloat = 7.0 + CGFloat(u * 4.0)
            let p1 = CGPoint(x: origin.x - dist, y: origin.y - dist * 0.25)
            let p2 = CGPoint(x: origin.x + dist, y: origin.y + dist * 0.25)
            context.fill(Path(ellipseIn: CGRect(x: p1.x - r, y: p1.y - r, width: r * 2, height: r * 2)), with: .color(ink.opacity(0.35)))
            context.fill(Path(ellipseIn: CGRect(x: p2.x - r, y: p2.y - r, width: r * 2, height: r * 2)), with: .color(accent.opacity(0.45)))
        } else {
            let after = phase - impactTime
            let u = min(1.0, after / (cycle - impactTime))
            let ringR = CGFloat(FoliaDeterministicRandom.easeOutCubic(u)) * min(size.width, size.height) * 0.34
            let ringAlpha = (1.0 - u) * (0.42 + input.audio.beatPulse * 0.22)
            context.stroke(
                Path(ellipseIn: CGRect(x: origin.x - ringR, y: origin.y - ringR, width: ringR * 2, height: ringR * 2)),
                with: .color(accent.opacity(ringAlpha)),
                lineWidth: 1.4
            )
            // Spiral decelerating ink droplets
            for i in 0..<10 {
                let s = FoliaDeterministicRandom.combine(seed, UInt64(i &* 4391))
                let baseAngle = Double(i) * (2 * .pi / 10.0) + FoliaDeterministicRandom.unit(s) * 0.3
                let spiralAngle = baseAngle + u * 1.4 * (i.isMultiple(of: 2) ? 1.0 : -1.0)
                let dist = CGFloat(FoliaDeterministicRandom.easeOutCubic(u) * (0.45 + FoliaDeterministicRandom.unit(s ^ 0x2) * 0.65)) * ringR
                let px = origin.x + cos(spiralAngle) * dist
                let py = origin.y + sin(spiralAngle) * dist
                let dr = CGFloat((1.0 - u * 0.6) * 4.5)
                context.fill(
                    Path(ellipseIn: CGRect(x: px - dr, y: py - dr, width: dr * 2, height: dr * 2)),
                    with: .color((i % 3 == 0 ? accent : ink).opacity((1.0 - u) * 0.55))
                )
            }
        }
    }

    private func drawScientificFigure(
        kind: Int,
        center: CGPoint,
        radius: CGFloat,
        progress: Double,
        color: Color,
        accent: Color,
        in context: inout GraphicsContext
    ) {
        guard progress > 0.02 else { return }
        var ctx = context
        ctx.translateBy(x: center.x, y: center.y)
        ctx.opacity = min(1.0, progress * 1.3)

        var path = Path()
        switch kind {
        case 0:
            // Planetary orbits + node dot
            for i in 0..<3 {
                let rx = radius * CGFloat(0.45 + Double(i) * 0.25)
                let ry = rx * 0.55
                var el = Path(ellipseIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
                el = el.applying(CGAffineTransform(rotationAngle: CGFloat(i) * 0.45 - 0.3))
                path.addPath(el)
            }
            ctx.fill(Path(ellipseIn: CGRect(x: -4, y: -4, width: 8, height: 8)), with: .color(accent))
        case 1:
            // Crystal lattice 3x3 nodes & connectors
            let step = radius * 0.65
            for r in -1...1 {
                for c in -1...1 {
                    let p = CGPoint(x: CGFloat(c) * step, y: CGFloat(r) * step)
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)), with: .color(c == 0 && r == 0 ? accent : color))
                    if c < 1 {
                        path.move(to: p)
                        path.addLine(to: CGPoint(x: p.x + step, y: p.y))
                    }
                    if r < 1 {
                        path.move(to: p)
                        path.addLine(to: CGPoint(x: p.x, y: p.y + step))
                    }
                }
            }
        case 2:
            // Feynman diagram with wavy photon propagator
            path.move(to: CGPoint(x: -radius, y: -radius * 0.7))
            path.addLine(to: CGPoint(x: -radius * 0.32, y: 0))
            path.addLine(to: CGPoint(x: -radius, y: radius * 0.7))
            path.move(to: CGPoint(x: radius, y: -radius * 0.7))
            path.addLine(to: CGPoint(x: radius * 0.32, y: 0))
            path.addLine(to: CGPoint(x: radius, y: radius * 0.7))
            var wave = Path()
            let steps = 20
            for i in 0...steps {
                let u = Double(i) / Double(steps)
                let x = -radius * 0.32 + CGFloat(u) * radius * 0.64
                let y = CGFloat(sin(u * .pi * 6.0)) * radius * 0.14
                if i == 0 { wave.move(to: CGPoint(x: x, y: y)) } else { wave.addLine(to: CGPoint(x: x, y: y)) }
            }
            ctx.stroke(wave, with: .color(accent), lineWidth: 1.4)
        case 3:
            // Bubble-chamber spiral tracks
            for s in 0..<4 {
                let dir = s.isMultiple(of: 2) ? 1.0 : -1.0
                var sp = Path()
                for i in 0...40 {
                    let u = Double(i) / 40.0
                    let r = radius * CGFloat(u)
                    let a = Double(s) * 1.55 + u * 2.8 * dir
                    let pt = CGPoint(x: cos(a) * r, y: sin(a) * r)
                    if i == 0 { sp.move(to: pt) } else { sp.addLine(to: pt) }
                }
                path.addPath(sp)
            }
        case 4:
            // Higgs double-well potential curve
            path.move(to: CGPoint(x: -radius, y: 0))
            path.addLine(to: CGPoint(x: radius, y: 0))
            path.move(to: CGPoint(x: 0, y: -radius * 0.85))
            path.addLine(to: CGPoint(x: 0, y: radius * 0.7))
            var curve = Path()
            for i in 0...48 {
                let u = Double(i) / 48.0 * 2.0 - 1.0
                let v = (u * u * u * u - 1.05 * u * u) * 0.9
                let pt = CGPoint(x: CGFloat(u) * radius * 0.88, y: CGFloat(-v) * radius * 0.82)
                if i == 0 { curve.move(to: pt) } else { curve.addLine(to: pt) }
            }
            ctx.stroke(curve, with: .color(accent), lineWidth: 1.5)
        default:
            // Molecular hexagon ring + bonds
            for i in 0..<6 {
                let a = Double(i) * (.pi / 3.0)
                let pt = CGPoint(x: cos(a) * radius * 0.62, y: sin(a) * radius * 0.62)
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            path.closeSubpath()
            for i in 0..<6 {
                let a = Double(i) * (.pi / 3.0)
                path.move(to: CGPoint(x: cos(a) * radius * 0.62, y: sin(a) * radius * 0.62))
                path.addLine(to: CGPoint(x: cos(a) * radius * 0.95, y: sin(a) * radius * 0.95))
            }
        }
        ctx.stroke(path, with: .color(color), lineWidth: 1.1)
    }
}
