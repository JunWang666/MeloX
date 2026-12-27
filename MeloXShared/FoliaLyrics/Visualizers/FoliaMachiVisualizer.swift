import SwiftUI

/// 町景 (Machi): Isometric miniature night street-corner diorama (Konbini, Gas Station, Kowloon Bar)
/// with live LED pixel-grid lyric billboard, wet asphalt neon reflections, rain ripples, and passing headlights.
struct FoliaMachiVisualizer: View {
    let input: FoliaVisualizerInput

    var body: some View {
        Canvas { context, size in
            guard size.width > 10, size.height > 10 else { return }
            let scene = input.machiScene.resolved(seed: input.document.seed)
            let t = input.reduceMotion ? 0.0 : input.visualTime
            let beat = input.reduceMotion ? 0.0 : input.audio.beatPulse
            let activeLine = input.runtime.activeLine ?? input.runtime.recentCompletedLine

            // 1. Nocturnal city sky backdrop
            let skyTop: Color
            let skyBot: Color
            switch scene {
            case .kowloon:
                skyTop = Color(red: 0.028, green: 0.022, blue: 0.072)
                skyBot = Color(red: 0.14, green: 0.055, blue: 0.18)
            case .station:
                skyTop = Color(red: 0.032, green: 0.048, blue: 0.095)
                skyBot = Color(red: 0.14, green: 0.10, blue: 0.16)
            default:
                skyTop = Color(red: 0.025, green: 0.040, blue: 0.088)
                skyBot = Color(red: 0.08, green: 0.12, blue: 0.21)
            }
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(Gradient(colors: [skyTop, skyBot]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height))
            )

            // 2. Isometric floating plinth base
            let cx = size.width * 0.5
            let cy = size.height * 0.56
            let scale = min(size.width / 760.0, size.height / 540.0)
            let rx = 245 * scale
            let ry = 112 * scale
            let plinthH = 26 * scale

            let topPt = CGPoint(x: cx, y: cy - ry)
            let rightPt = CGPoint(x: cx + rx, y: cy)
            let botPt = CGPoint(x: cx, y: cy + ry)
            let leftPt = CGPoint(x: cx - rx, y: cy)

            var leftWall = Path()
            leftWall.move(to: leftPt)
            leftWall.addLine(to: botPt)
            leftWall.addLine(to: CGPoint(x: botPt.x, y: botPt.y + plinthH))
            leftWall.addLine(to: CGPoint(x: leftPt.x, y: leftPt.y + plinthH))
            leftWall.closeSubpath()
            context.fill(leftWall, with: .color(Color(red: 0.07, green: 0.08, blue: 0.12)))

            var rightWall = Path()
            rightWall.move(to: rightPt)
            rightWall.addLine(to: botPt)
            rightWall.addLine(to: CGPoint(x: botPt.x, y: botPt.y + plinthH))
            rightWall.addLine(to: CGPoint(x: rightPt.x, y: rightPt.y + plinthH))
            rightWall.closeSubpath()
            context.fill(rightWall, with: .color(Color(red: 0.045, green: 0.052, blue: 0.082)))

            var deck = Path()
            deck.move(to: topPt)
            deck.addLine(to: rightPt)
            deck.addLine(to: botPt)
            deck.addLine(to: leftPt)
            deck.closeSubpath()
            context.fill(deck, with: .color(Color(red: 0.095, green: 0.105, blue: 0.145)))
            context.stroke(deck, with: .color(.white.opacity(0.14)), lineWidth: 1.0)

            // 3. Scene-specific architecture & neon lighting
            let accent = input.palette.accentColor
            let altNeon = Color(foliaRGB: input.palette.keywordRGB(at: 1))
            let ledRect: CGRect
            switch scene {
            case .station:
                ledRect = drawStationScene(cx: cx, cy: cy, s: scale, time: t, beat: beat, accent: accent, alt: altNeon, in: &context)
            case .kowloon:
                ledRect = drawKowloonScene(cx: cx, cy: cy, s: scale, time: t, beat: beat, accent: accent, alt: altNeon, in: &context)
            default:
                ledRect = drawKonbiniScene(cx: cx, cy: cy, s: scale, time: t, beat: beat, accent: accent, alt: altNeon, in: &context)
            }

            // 4. Wet-asphalt beat ripple & passing car light beam
            let rippleR = CGFloat(14 + beat * 44) * scale
            context.stroke(
                Path(ellipseIn: CGRect(x: cx + 28 * scale - rippleR, y: cy + 40 * scale - rippleR * 0.42, width: rippleR * 2, height: rippleR * 0.84)),
                with: .color(accent.opacity(0.18 + beat * 0.25)),
                lineWidth: 1.1
            )

            // 5. Crisp LED pixel-grid lyric screen inside scene billboard
            drawLEDScreen(rect: ledRect, line: activeLine, accent: accent, in: &context)

            // 6. Subtle falling night rain
            var rain = Path()
            for i in 0..<28 {
                let rxPos = CGFloat((Double(i) * 0.047 + t * 0.12).truncatingRemainder(dividingBy: 1.0)) * size.width
                let ryPos = CGFloat((Double(i) * 0.083 + t * 0.85).truncatingRemainder(dividingBy: 1.0)) * size.height
                rain.move(to: CGPoint(x: rxPos, y: ryPos))
                rain.addLine(to: CGPoint(x: rxPos - 5, y: ryPos + 18))
            }
            context.stroke(rain, with: .color(.white.opacity(0.13)), lineWidth: 0.9)
        }
    }

    private func drawKonbiniScene(cx: CGFloat, cy: CGFloat, s: CGFloat, time: TimeInterval, beat: Double, accent: Color, alt: Color, in context: inout GraphicsContext) -> CGRect {
        // Store body
        let body = CGRect(x: cx - 145 * s, y: cy - 118 * s, width: 220 * s, height: 110 * s)
        context.fill(Path(body), with: .color(Color(red: 0.15, green: 0.16, blue: 0.22)))
        // Warm glowing interior windows
        let win = CGRect(x: body.minX + 14 * s, y: body.minY + 46 * s, width: 192 * s, height: 52 * s)
        context.fill(Path(win), with: .color(Color(red: 1.0, green: 0.90, blue: 0.68, opacity: 0.72)))
        // Signature 3-stripe fascia band
        context.fill(Path(CGRect(x: body.minX - 6 * s, y: body.minY + 26 * s, width: body.width + 12 * s, height: 6 * s)), with: .color(accent))
        context.fill(Path(CGRect(x: body.minX - 6 * s, y: body.minY + 32 * s, width: body.width + 12 * s, height: 5 * s)), with: .color(.white.opacity(0.92)))
        context.fill(Path(CGRect(x: body.minX - 6 * s, y: body.minY + 37 * s, width: body.width + 12 * s, height: 5 * s)), with: .color(alt))
        // Streetlamp & soft light cone
        let lx = cx + 115 * s
        let ly = cy - 92 * s
        context.fill(Path(CGRect(x: lx, y: ly, width: 4 * s, height: 102 * s)), with: .color(.white.opacity(0.45)))
        context.fill(
            Path(ellipseIn: CGRect(x: lx - 36 * s, y: cy - 10 * s, width: 76 * s, height: 34 * s)),
            with: .color(Color(red: 1.0, green: 0.88, blue: 0.64, opacity: 0.24 + beat * 0.08))
        )
        // Roof billboard LED screen
        return CGRect(x: cx - 155 * s, y: cy - 208 * s, width: 310 * s, height: 78 * s)
    }

    private func drawStationScene(cx: CGFloat, cy: CGFloat, s: CGFloat, time: TimeInterval, beat: Double, accent: Color, alt: Color, in context: inout GraphicsContext) -> CGRect {
        // Canopy roof
        let canopy = CGRect(x: cx - 160 * s, y: cy - 102 * s, width: 250 * s, height: 22 * s)
        context.fill(Path(canopy), with: .color(Color(red: 0.16, green: 0.18, blue: 0.24)))
        context.fill(Path(CGRect(x: canopy.minX, y: canopy.maxY - 4 * s, width: canopy.width, height: 4 * s)), with: .color(accent))
        // Pillars & fuel pumps
        context.fill(Path(CGRect(x: canopy.minX + 26 * s, y: canopy.maxY, width: 10 * s, height: 72 * s)), with: .color(.white.opacity(0.28)))
        context.fill(Path(CGRect(x: canopy.maxX - 36 * s, y: canopy.maxY, width: 10 * s, height: 72 * s)), with: .color(.white.opacity(0.28)))
        // Warm glow under canopy
        context.fill(
            Path(CGRect(x: canopy.minX + 18 * s, y: canopy.maxY, width: canopy.width - 36 * s, height: 72 * s)),
            with: .linearGradient(Gradient(colors: [Color(red: 1.0, green: 0.88, blue: 0.62, opacity: 0.28), .clear]), startPoint: CGPoint(x: cx, y: canopy.maxY), endPoint: CGPoint(x: cx, y: canopy.maxY + 72 * s))
        )
        // Pylon price board displaying live timestamp
        let pylon = CGRect(x: cx + 116 * s, y: cy - 122 * s, width: 44 * s, height: 118 * s)
        context.fill(Path(roundedRect: pylon, cornerRadius: 5 * s), with: .color(Color(red: 0.11, green: 0.12, blue: 0.17)))
        let secs = max(0, Int(input.playbackTime))
        let res = context.resolve(Text(verbatim: String(format: "%d:%02d", secs / 60, secs % 60)).font(.system(size: 11 * s, weight: .bold).monospacedDigit()).foregroundColor(alt))
        context.draw(res, at: CGPoint(x: pylon.midX, y: pylon.minY + 26 * s), anchor: .center)
        // Ad-truck cargo screen
        return CGRect(x: cx - 155 * s, y: cy - 208 * s, width: 310 * s, height: 82 * s)
    }

    private func drawKowloonScene(cx: CGFloat, cy: CGFloat, s: CGFloat, time: TimeInterval, beat: Double, accent: Color, alt: Color, in context: inout GraphicsContext) -> CGRect {
        // Dense tenement blocks behind alley
        let b1 = CGRect(x: cx - 185 * s, y: cy - 188 * s, width: 110 * s, height: 185 * s)
        let b2 = CGRect(x: cx + 75 * s, y: cy - 168 * s, width: 110 * s, height: 165 * s)
        context.fill(Path(b1), with: .color(Color(red: 0.08, green: 0.07, blue: 0.14)))
        context.fill(Path(b2), with: .color(Color(red: 0.07, green: 0.09, blue: 0.16)))
        // Apartment window grids
        for (bx, by) in [(b1.minX + 14 * s, b1.minY + 22 * s), (b2.minX + 14 * s, b2.minY + 22 * s)] {
            for r in 0..<5 {
                for c in 0..<3 {
                    let lit = (r * 7 + c * 13) % 3 != 0
                    let wc = lit ? Color(red: 1.0, green: 0.84, blue: 0.56, opacity: 0.62) : Color.black.opacity(0.4)
                    context.fill(Path(CGRect(x: bx + CGFloat(c) * 28 * s, y: by + CGFloat(r) * 26 * s, width: 16 * s, height: 14 * s)), with: .color(wc))
                }
            }
        }
        // Protruding vertical neon signs
        let neonPink = Color(red: 1.0, green: 0.28, blue: 0.66, opacity: 0.78 + beat * 0.2)
        let neonCyan = Color(red: 0.22, green: 0.92, blue: 1.0, opacity: 0.78 + beat * 0.2)
        context.fill(Path(roundedRect: CGRect(x: b1.maxX - 8 * s, y: cy - 122 * s, width: 18 * s, height: 64 * s), cornerRadius: 3 * s), with: .color(neonPink))
        context.fill(Path(roundedRect: CGRect(x: b2.minX - 10 * s, y: cy - 106 * s, width: 18 * s, height: 56 * s), cornerRadius: 3 * s), with: .color(neonCyan))
        // Glowing bar awning
        context.fill(Path(CGRect(x: cx - 72 * s, y: cy - 28 * s, width: 144 * s, height: 12 * s)), with: .color(alt.opacity(0.82)))
        // Hologram preview of upcoming line
        if let next = input.runtime.upcomingLines.first, !next.text.isEmpty {
            let holo = context.resolve(Text(verbatim: next.text).font(.system(size: max(10, 12 * s), weight: .semibold, design: .monospaced)).foregroundColor(neonCyan.opacity(0.55)))
            context.draw(holo, at: CGPoint(x: cx, y: cy - 68 * s), anchor: .center)
        }
        return CGRect(x: cx - 155 * s, y: cy - 208 * s, width: 310 * s, height: 82 * s)
    }

    private func drawLEDScreen(rect: CGRect, line: FoliaLine?, accent: Color, in context: inout GraphicsContext) {
        let frame = Path(roundedRect: rect, cornerRadius: 10)
        context.fill(frame, with: .color(Color(red: 0.03, green: 0.04, blue: 0.065, opacity: 0.92)))
        context.stroke(frame, with: .color(accent.opacity(0.75 + input.audio.beatPulse * 0.25)), lineWidth: 2.0)

        // Subtle LED horizontal scanlines
        var lines = Path()
        var ly = rect.minY + 6
        while ly < rect.maxY {
            lines.move(to: CGPoint(x: rect.minX + 4, y: ly))
            lines.addLine(to: CGPoint(x: rect.maxX - 4, y: ly))
            ly += 5
        }
        context.stroke(lines, with: .color(.white.opacity(0.06)), lineWidth: 0.8)

        let displayText = (line?.text.isEmpty == false ? line?.text : input.document.songTitle) ?? "MACHI"
        let unitW = FoliaTextMetrics.estimatedWidth(of: displayText, fontSize: 100) / 100.0
        let maxFit = (rect.width * 0.88) / max(1.0, unitW)
        let fs = min(rect.height * 0.42, maxFit) * CGFloat(min(input.fontScale, 1.25))
        let font = Font.system(size: max(fs, 12), weight: .bold, design: .monospaced)

        let progress = line.map { FoliaDeterministicRandom.clamped((input.playbackTime - $0.startTime) / $0.duration, to: 0...1) } ?? 1.0
        let resDim = context.resolve(Text(verbatim: displayText).font(font).foregroundColor(.white.opacity(0.28)))
        context.draw(resDim, at: CGPoint(x: rect.midX, y: rect.midY - 6), anchor: .center)

        var litCtx = context
        let tw = FoliaTextMetrics.estimatedWidth(of: displayText, fontSize: fs)
        let startX = rect.midX - tw * 0.5
        litCtx.clip(to: Path(CGRect(x: startX, y: rect.minY, width: tw * CGFloat(max(0.05, progress)), height: rect.height)))
        let resLit = litCtx.resolve(Text(verbatim: displayText).font(font).foregroundColor(accent))
        litCtx.draw(resLit, at: CGPoint(x: rect.midX, y: rect.midY - 6), anchor: .center)

        // Bottom ticker marquee inside billboard
        let ticker = input.document.artistName.isEmpty ? "FOLIA // MACHI" : input.document.artistName
        let resTick = context.resolve(Text(verbatim: ticker).font(.system(size: 10, weight: .medium).monospaced()).foregroundColor(.white.opacity(0.55)))
        context.draw(resTick, at: CGPoint(x: rect.midX, y: rect.maxY - 12), anchor: .center)
    }
}
