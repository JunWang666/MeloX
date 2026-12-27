import SwiftUI

/// 调谐 (Tune): Retro pixel & ASCII terminal stage featuring 4 mood scenes,
/// a crisp pixel-grid animated character reacting to beats & lyric keywords, and an upper marquee banner.
struct FoliaTuneVisualizer: View {
    let input: FoliaVisualizerInput

    private enum PropKind {
        case none, umbrella, star, flower, heart, cat, moon, sleep, mug, musicNote
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 10, size.height > 10 else { return }
            let scene = input.tuneScene.resolved(seed: input.document.seed)
            let t = input.reduceMotion ? 0.0 : input.visualTime
            // Subtle stepped terminal clock for authentic retro motion
            let stepT = floor(t * 16.0) / 16.0
            let paperRGB = FoliaTypography.mixRGB(SIMD3(0.032, 0.042, 0.068), input.palette.background, t: 0.45)
            let inkColor = input.palette.primaryTextColor
            let accentColor = input.palette.accentColor

            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(foliaRGB: paperRGB)))

            // 1. Background retro scene
            let groundY: CGFloat
            switch scene {
            case .flight, .auto:
                drawFlightScene(size: size, time: stepT, ink: inkColor, accent: accentColor, in: &context)
                groundY = size.height * 0.64
            case .hills:
                drawHillsScene(size: size, time: stepT, ink: inkColor, accent: accentColor, in: &context)
                groundY = size.height * 0.72
            case .room:
                drawRoomScene(size: size, time: stepT, ink: inkColor, accent: accentColor, in: &context)
                groundY = size.height * 0.74
            case .snow:
                drawSnowScene(size: size, time: stepT, ink: inkColor, accent: accentColor, in: &context)
                groundY = size.height * 0.74
            }

            // 2. Detect keyword-triggered prop from current lyric
            let activeLine = input.runtime.activeLine ?? input.runtime.recentCompletedLine
            let prop = detectProp(in: activeLine?.text ?? "")
            let isChorus = activeLine?.isChorus == true
            let isInterlude = activeLine == nil
            let beat = input.reduceMotion ? 0.0 : input.audio.beatPulse
            let jumpOffset = isChorus ? CGFloat(max(0, sin(stepT * 6.2)) * (10 + beat * 12)) : CGFloat(beat * 4.0)
            let bob = isInterlude ? CGFloat(0) : CGFloat(sin(stepT * 4.2) * 2.5)
            let pixelSize: CGFloat = max(4.0, min(size.width, size.height) * 0.011)
            let actorCenterX = size.width * (scene == .room ? 0.42 : 0.50)
            let actorFootY = groundY - jumpOffset + bob

            drawPixelActor(
                footX: actorCenterX,
                footY: actorFootY,
                px: pixelSize,
                time: stepT,
                isSitting: isInterlude,
                isWaving: isChorus,
                ink: inkColor,
                accent: accentColor,
                in: &context
            )

            drawPropAndParticles(
                prop: prop,
                actorX: actorCenterX,
                actorFootY: actorFootY,
                px: pixelSize,
                size: size,
                time: stepT,
                ink: inkColor,
                accent: accentColor,
                in: &context
            )

            // 3. Upper scrolling pixel lyric banner
            drawLyricBanner(line: activeLine, size: size, ink: inkColor, accent: accentColor, in: &context)
        }
    }

    private func drawFlightScene(size: CGSize, time: TimeInterval, ink: Color, accent: Color, in context: inout GraphicsContext) {
        let glyphs = ["·", "+", "*", "✦"]
        for i in 0..<56 {
            let s = FoliaDeterministicRandom.combine(input.document.seed, UInt64(i &* 9973))
            let speed = 0.04 + FoliaDeterministicRandom.unit(s ^ 0x1) * 0.14
            var x = (FoliaDeterministicRandom.unit(s ^ 0x2) - time * speed).truncatingRemainder(dividingBy: 1.0)
            if x < 0 { x += 1 }
            let y = 0.18 + FoliaDeterministicRandom.unit(s ^ 0x3) * 0.72
            let glyph = glyphs[i % glyphs.count]
            let isAcc = i % 7 == 0
            let res = context.resolve(Text(verbatim: glyph).font(.system(size: isAcc ? 16 : 12, design: .monospaced)).foregroundColor((isAcc ? accent : ink).opacity(isAcc ? 0.85 : 0.42)))
            context.draw(res, at: CGPoint(x: x * size.width, y: y * size.height), anchor: .center)
        }
        // Horizontal pixel nebula streaks
        for i in 0..<6 {
            let sy = size.height * CGFloat(0.28 + Double(i) * 0.11)
            let sx = size.width * CGFloat(1.0 - (time * (0.20 + Double(i) * 0.05) + Double(i) * 0.3).truncatingRemainder(dividingBy: 1.2))
            context.fill(Path(CGRect(x: sx, y: sy, width: 54 + CGFloat(i) * 12, height: 2)), with: .color(accent.opacity(0.26)))
        }
    }

    private func drawHillsScene(size: CGSize, time: TimeInterval, ink: Color, accent: Color, in context: inout GraphicsContext) {
        // Moon
        let mx = size.width * 0.76
        let my = size.height * 0.34
        context.fill(Path(ellipseIn: CGRect(x: mx - 26, y: my - 26, width: 52, height: 52)), with: .color(ink.opacity(0.84)))

        // Layered rolling hills
        for layer in 0..<3 {
            var hill = Path()
            let baseY = size.height * CGFloat(0.62 + Double(layer) * 0.07)
            let amp = CGFloat(28 - layer * 7)
            hill.move(to: CGPoint(x: 0, y: size.height))
            var x: CGFloat = 0
            while x <= size.width + 20 {
                let y = baseY + CGFloat(sin(Double(x) * 0.006 + time * Double(layer + 1) * 0.15 + Double(layer)) * Double(amp))
                hill.addLine(to: CGPoint(x: x, y: y))
                x += 20
            }
            hill.addLine(to: CGPoint(x: size.width, y: size.height))
            hill.closeSubpath()
            let alpha = 0.14 + Double(layer) * 0.10
            context.fill(hill, with: .color((layer == 2 ? accent : ink).opacity(alpha)))
            context.stroke(hill, with: .color(ink.opacity(0.32)), lineWidth: 1.0)
        }
    }

    private func drawRoomScene(size: CGSize, time: TimeInterval, ink: Color, accent: Color, in context: inout GraphicsContext) {
        // Cozy floor line
        let floorY = size.height * 0.74
        context.fill(Path(CGRect(x: 0, y: floorY, width: size.width, height: 2)), with: .color(ink.opacity(0.38)))
        // Night window frame
        let winRect = CGRect(x: size.width * 0.54, y: size.height * 0.32, width: size.width * 0.28, height: size.height * 0.28)
        context.stroke(Path(winRect), with: .color(ink.opacity(0.45)), lineWidth: 2)
        context.fill(Path(CGRect(x: winRect.midX - 1, y: winRect.minY, width: 2, height: winRect.height)), with: .color(ink.opacity(0.3)))
        context.fill(Path(CGRect(x: winRect.minX, y: winRect.midY - 1, width: winRect.width, height: 2)), with: .color(ink.opacity(0.3)))
        context.fill(Path(ellipseIn: CGRect(x: winRect.maxX - 42, y: winRect.minY + 20, width: 18, height: 18)), with: .color(accent.opacity(0.8)))

        // Spinning vinyl turntable on desk
        let deskX = size.width * 0.22
        let deskW: CGFloat = 104
        context.fill(Path(CGRect(x: deskX, y: floorY - 36, width: deskW, height: 4)), with: .color(ink.opacity(0.55)))
        context.fill(Path(CGRect(x: deskX + 6, y: floorY - 32, width: 4, height: 32)), with: .color(ink.opacity(0.35)))
        context.fill(Path(CGRect(x: deskX + deskW - 10, y: floorY - 32, width: 4, height: 32)), with: .color(ink.opacity(0.35)))
        let spinAngle = time * (2.5 + input.audio.beatPulse * 2.0)
        let vinylCenter = CGPoint(x: deskX + 34, y: floorY - 46)
        context.fill(Path(ellipseIn: CGRect(x: vinylCenter.x - 16, y: vinylCenter.y - 6, width: 32, height: 12)), with: .color(accent.opacity(0.65)))
        context.fill(Path(ellipseIn: CGRect(x: vinylCenter.x + CGFloat(cos(spinAngle) * 8) - 2, y: vinylCenter.y - 2, width: 4, height: 4)), with: .color(.white))
    }

    private func drawSnowScene(size: CGSize, time: TimeInterval, ink: Color, accent: Color, in context: inout GraphicsContext) {
        let floorY = size.height * 0.74
        context.fill(Path(CGRect(x: 0, y: floorY, width: size.width, height: size.height - floorY)), with: .color(ink.opacity(0.14)))
        // Pixel snowflakes
        for i in 0..<42 {
            let fx = (Double(i) * 0.043 + sin(time * 0.8 + Double(i)) * 0.02).truncatingRemainder(dividingBy: 1.0)
            let fy = (Double(i) * 0.071 + time * (0.06 + Double(i % 3) * 0.025)).truncatingRemainder(dividingBy: 1.0)
            context.fill(Path(CGRect(x: fx * size.width, y: fy * size.height, width: 3, height: 3)), with: .color(.white.opacity(0.72)))
        }
        // Crackling campfire beside character
        let fireX = size.width * 0.64
        let flameH = CGFloat(14 + sin(time * 12.0) * 4 + input.audio.beatPulse * 6)
        context.fill(
            Path(ellipseIn: CGRect(x: fireX - 54, y: floorY - 34, width: 108, height: 52)),
            with: .radialGradient(
                Gradient(colors: [Color.orange.opacity(0.32), .clear]),
                center: CGPoint(x: fireX, y: floorY - 8),
                startRadius: 2,
                endRadius: 54
            )
        )
        context.fill(Path(CGRect(x: fireX - 10, y: floorY - 4, width: 20, height: 4)), with: .color(Color(red: 0.45, green: 0.25, blue: 0.14)))
        context.fill(Path(CGRect(x: fireX - 6, y: floorY - flameH, width: 12, height: flameH - 2)), with: .color(accent.opacity(0.95)))
        context.fill(Path(CGRect(x: fireX - 3, y: floorY - flameH * 0.65, width: 6, height: flameH * 0.55)), with: .color(Color.yellow))
    }

    private func drawPixelActor(
        footX: CGFloat,
        footY: CGFloat,
        px: CGFloat,
        time: TimeInterval,
        isSitting: Bool,
        isWaving: Bool,
        ink: Color,
        accent: Color,
        in context: inout GraphicsContext
    ) {
        let step = Int(time * 6.0) % 2
        func block(_ gx: CGFloat, _ gy: CGFloat, _ gw: CGFloat, _ gh: CGFloat, _ color: Color) {
            let rect = CGRect(
                x: (footX + gx * px).rounded(),
                y: (footY - gy * px).rounded(),
                width: (gw * px).rounded(),
                height: (gh * px).rounded()
            )
            context.fill(Path(rect), with: .color(color))
        }

        // Legs (4-frame walk / sitting)
        if isSitting {
            block(-3, 2, 6, 2, ink)
        } else {
            block(step == 0 ? -3 : -2, 3, 2, 3, ink)
            block(step == 0 ? 1 : 0, 3, 2, 3, ink)
        }
        // Coat / body
        block(-4, 8, 8, 5, accent)
        // Scarf trailing in breeze
        let scarfW: CGFloat = step == 0 ? 5 : 4
        block(-4 - scarfW, 8, scarfW, 1.5, .white)
        // Head
        block(-4, 15, 8, 7, ink)
        // Cute pixel eyes
        block(-2, 12.5, 1, 1.5, Color(red: 0.08, green: 0.10, blue: 0.14))
        block(1.5, 12.5, 1, 1.5, Color(red: 0.08, green: 0.10, blue: 0.14))
        // Arms
        if isWaving {
            block(4, 11 + CGFloat(step), 2, 4, ink)
            block(-6, 7, 2, 3, ink)
        } else {
            block(-6, 7, 2, 3, ink)
            block(4, 7, 2, 3, ink)
        }
    }

    private func detectProp(in text: String) -> PropKind {
        let low = text.lowercased()
        if low.contains("雨") || low.contains("rain") { return .umbrella }
        if low.contains("星") || low.contains("star") { return .star }
        if low.contains("花") || low.contains("flower") || low.contains("sakura") { return .flower }
        if low.contains("心") || low.contains("爱") || low.contains("love") || low.contains("heart") { return .heart }
        if low.contains("猫") || low.contains("cat") { return .cat }
        if low.contains("月") || low.contains("moon") { return .moon }
        if low.contains("梦") || low.contains("睡") || low.contains("dream") || low.contains("sleep") { return .sleep }
        if low.contains("茶") || low.contains("咖啡") || low.contains("tea") || low.contains("coffee") { return .mug }
        if low.contains("歌") || low.contains("舞") || low.contains("music") || low.contains("dance") || low.contains("song") { return .musicNote }
        return .none
    }

    private func drawPropAndParticles(
        prop: PropKind,
        actorX: CGFloat,
        actorFootY: CGFloat,
        px: CGFloat,
        size: CGSize,
        time: TimeInterval,
        ink: Color,
        accent: Color,
        in context: inout GraphicsContext
    ) {
        let topY = actorFootY - 19 * px
        switch prop {
        case .umbrella:
            context.fill(Path(CGRect(x: actorX - 9 * px, y: topY - 4 * px, width: 18 * px, height: 3 * px)), with: .color(accent))
            context.fill(Path(CGRect(x: actorX - 0.6 * px, y: topY - 1 * px, width: 1.2 * px, height: 10 * px)), with: .color(ink))
        case .star:
            let res = context.resolve(Text(verbatim: "★").font(.system(size: px * 4.2)).foregroundColor(.yellow))
            context.draw(res, at: CGPoint(x: actorX + 8 * px, y: topY + CGFloat(sin(time * 4) * 5)), anchor: .center)
        case .flower:
            let res = context.resolve(Text(verbatim: "✿").font(.system(size: px * 3.8)).foregroundColor(Color(red: 1.0, green: 0.68, blue: 0.80)))
            context.draw(res, at: CGPoint(x: actorX + 8 * px, y: topY + 2 * px), anchor: .center)
        case .heart:
            let res = context.resolve(Text(verbatim: "♥").font(.system(size: px * 3.6)).foregroundColor(.pink))
            context.draw(res, at: CGPoint(x: actorX, y: topY - CGFloat((time * 18).truncatingRemainder(dividingBy: 24))), anchor: .center)
        case .cat:
            context.fill(Path(CGRect(x: actorX + 8 * px, y: actorFootY - 4 * px, width: 6 * px, height: 4 * px)), with: .color(ink))
            context.fill(Path(CGRect(x: actorX + 8 * px, y: actorFootY - 5 * px, width: 1.5 * px, height: 1.5 * px)), with: .color(ink))
            context.fill(Path(CGRect(x: actorX + 12.5 * px, y: actorFootY - 5 * px, width: 1.5 * px, height: 1.5 * px)), with: .color(ink))
        case .moon:
            let res = context.resolve(Text(verbatim: "☾").font(.system(size: px * 4.2)).foregroundColor(.yellow.opacity(0.9)))
            context.draw(res, at: CGPoint(x: actorX - 9 * px, y: topY), anchor: .center)
        case .sleep:
            let res = context.resolve(Text(verbatim: "Zzz").font(.system(size: px * 2.8, weight: .bold, design: .monospaced)).foregroundColor(accent))
            context.draw(res, at: CGPoint(x: actorX + 7 * px, y: topY - CGFloat((time * 12).truncatingRemainder(dividingBy: 18))), anchor: .center)
        case .mug:
            context.fill(Path(CGRect(x: actorX + 6 * px, y: actorFootY - 8 * px, width: 4 * px, height: 3 * px)), with: .color(.white))
        case .musicNote:
            let res = context.resolve(Text(verbatim: "♪ ♫").font(.system(size: px * 3.2, weight: .bold)).foregroundColor(accent))
            context.draw(res, at: CGPoint(x: actorX + 8 * px, y: topY + CGFloat(sin(time * 6) * 5)), anchor: .center)
        case .none:
            break
        }
    }

    private func drawLyricBanner(line: FoliaLine?, size: CGSize, ink: Color, accent: Color, in context: inout GraphicsContext) {
        let text = (line?.text.isEmpty == false ? line?.text : input.document.songTitle) ?? ""
        guard !text.isEmpty else { return }

        let bannerY = size.height * 0.22
        let bannerH: CGFloat = max(46, min(68, size.height * 0.088))
        let bannerRect = CGRect(x: 0, y: bannerY - bannerH * 0.5, width: size.width, height: bannerH)
        context.fill(Path(bannerRect), with: .color(.black.opacity(0.42)))
        context.fill(Path(CGRect(x: 0, y: bannerRect.minY, width: size.width, height: 1.2)), with: .color(accent.opacity(0.45)))
        context.fill(Path(CGRect(x: 0, y: bannerRect.maxY, width: size.width, height: 1.2)), with: .color(accent.opacity(0.45)))

        let fs = min(max(bannerH * 0.48, 20), 34) * CGFloat(input.fontScale)
        let font = Font.system(size: fs, weight: .bold, design: .monospaced)
        let progress = line.map { FoliaDeterministicRandom.clamped((input.playbackTime - $0.startTime) / $0.duration, to: 0...1) } ?? 0.5
        let totalW = FoliaTextMetrics.estimatedWidth(of: text, fontSize: fs)
        let offsetX: CGFloat = totalW > size.width * 0.84
            ? (size.width * 0.5 - totalW * CGFloat(progress))
            : (size.width * 0.5 - totalW * 0.5)

        let resBase = context.resolve(Text(verbatim: text).font(font).foregroundColor(ink.opacity(0.40)))
        context.draw(resBase, at: CGPoint(x: offsetX, y: bannerY), anchor: .leading)

        var litCtx = context
        litCtx.clip(to: Path(CGRect(x: offsetX, y: bannerRect.minY, width: totalW * CGFloat(max(0.05, progress)), height: bannerRect.height)))
        let resLit = litCtx.resolve(Text(verbatim: text).font(font).foregroundColor(accent))
        litCtx.draw(resLit, at: CGPoint(x: offsetX, y: bannerY), anchor: .leading)
    }
}
