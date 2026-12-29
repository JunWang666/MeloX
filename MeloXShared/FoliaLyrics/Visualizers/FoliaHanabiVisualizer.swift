import SwiftUI

/// 花火 (Hanabi): Japanese summer-festival lyric PV with deterministic rising firework bursts,
/// gentle continuous sky rotation, chorus bloom lift, and cute collage accents.
struct FoliaHanabiVisualizer: View {
    let input: FoliaVisualizerInput

    @State private var skyCache = SkyCache()

    private struct SkyStar {
        let x: Double
        let y: Double
        let radius: CGFloat
        let freq: Double
        let phase: Double
    }

    private final class SkyCache {
        var seed: UInt64?
        var stars: [SkyStar] = []

        func ensureBuilt(for seed: UInt64) {
            guard self.seed != seed else { return }
            self.seed = seed
            stars = (0..<64).map { i in
                let s = FoliaDeterministicRandom.combine(seed ^ 0xF10A_33B7, UInt64(i &* 65537))
                return SkyStar(
                    x: FoliaDeterministicRandom.unit(s ^ 0x1),
                    y: FoliaDeterministicRandom.unit(s ^ 0x2) * 0.72,
                    radius: CGFloat(0.9 + FoliaDeterministicRandom.unit(s ^ 0x3) * 1.8),
                    freq: 1.1 + FoliaDeterministicRandom.unit(s ^ 0x4) * 2.2,
                    phase: FoliaDeterministicRandom.unit(s ^ 0x5) * .pi * 2
                )
            }
        }
    }

    private var kawaiiPalette: [Color] {
        [
            Color(red: 1.0, green: 0.54, blue: 0.68),
            Color(red: 1.0, green: 0.84, blue: 0.42),
            Color(red: 0.48, green: 0.88, blue: 0.98),
            Color(red: 0.78, green: 0.64, blue: 1.0),
            Color(red: 0.56, green: 0.96, blue: 0.76),
        ]
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 10, size.height > 10 else { return }
            skyCache.ensureBuilt(for: input.document.seed)

            let t = input.reduceMotion ? 0.0 : input.visualTime
            let playTime = input.playbackTime
            let activeLine = input.runtime.displayLine
            let isChorus = activeLine?.isChorus == true

            // 1. Deep summer-festival night sky gradient
            let skyTop = Color(red: 0.032, green: 0.038, blue: 0.115)
            let skyMid = Color(foliaRGB: FoliaTypography.mixRGB(SIMD3(0.065, 0.075, 0.21), input.palette.accent, t: 0.22))
            let horizonGlow = isChorus
                ? input.palette.accentColor.opacity(0.32)
                : Color(red: 0.22, green: 0.12, blue: 0.26, opacity: 0.48)
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(
                    Gradient(colors: [skyTop, skyMid, horizonGlow]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )

            // 2. Twinkling zenith stars
            for star in skyCache.stars {
                let blink = 0.28 + 0.72 * (sin(t * star.freq + star.phase) * 0.5 + 0.5)
                let rect = CGRect(x: star.x * size.width - star.radius, y: star.y * size.height - star.radius, width: star.radius * 2, height: star.radius * 2)
                context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(blink * 0.72)))
            }

            // 3. Deterministic fireworks bursts (pure playback-time driven -> seek-safe)
            let interval = isChorus ? 1.05 : 1.75
            let currentSlot = Int(floor(max(0, playTime) / interval))
            for slot in max(0, currentSlot - 2)...(currentSlot + 1) {
                let burstTime = Double(slot) * interval
                let age = playTime - burstTime
                if age >= -0.52 && age <= 1.75 {
                    drawFirework(slot: slot, age: age, isChorus: isChorus, size: size, in: &context)
                }
            }

            // 4. Optional left-edge scrolling cinema filmstrip + kawaii collage strips
            if input.hanabiShowsCollage {
                drawCollageChrome(size: size, time: t, line: activeLine, in: &context)
            }

            // 5. Block-styled candy-colored lyric typography with subtle swing rotation
            if let line = activeLine, !line.text.isEmpty {
                let exitElapsed = max(0, playTime - line.endTime)
                let rawLineFade = exitElapsed > 0 ? max(0, 1.0 - exitElapsed / 0.85) : 1.0
                let restingFloor = 0.48 + (input.reduceMotion ? 0 : sin(input.visualTime * 1.4) * 0.05)
                let lineFade = input.runtime.isInterlude ? max(rawLineFade, restingFloor) : rawLineFade
                if lineFade > 0.01 {
                    let swingDeg = input.reduceMotion ? 0 : sin(t * 0.55 + Double(line.index)) * 2.8 * input.intensity.rotationScale
                    drawLyricBlocks(line: line, size: size, swingDeg: swingDeg, fade: lineFade, in: &context)
                }
            }
        }
    }

    private func drawFirework(
        slot: Int,
        age: TimeInterval,
        isChorus: Bool,
        size: CGSize,
        in context: inout GraphicsContext
    ) {
        let s = FoliaDeterministicRandom.combine(input.document.seed ^ 0x7711_5209, UInt64(bitPattern: Int64(slot &* 2654435761)))
        let cx = size.width * CGFloat(0.16 + FoliaDeterministicRandom.unit(s ^ 0x1) * 0.68)
        let cy = size.height * CGFloat(0.16 + FoliaDeterministicRandom.unit(s ^ 0x2) * 0.42)
        let baseR = min(size.width, size.height) * CGFloat((isChorus ? 0.21 : 0.16) + FoliaDeterministicRandom.unit(s ^ 0x3) * 0.07)
        let cMain = kawaiiPalette[Int(s % UInt64(kawaiiPalette.count))]
        let cInner = kawaiiPalette[Int((s &>> 5) % UInt64(kawaiiPalette.count))]

        if age < 0 {
            // Rising comet launch trail
            let u = 1.0 + age / 0.52
            let y = size.height * 0.96 + (cy - size.height * 0.96) * CGFloat(FoliaDeterministicRandom.easeOutCubic(u))
            let trail = CGRect(x: cx - 1.5, y: y, width: 3, height: 34)
            context.fill(
                Path(trail),
                with: .linearGradient(
                    Gradient(colors: [cMain.opacity(0.95), .clear]),
                    startPoint: CGPoint(x: cx, y: y),
                    endPoint: CGPoint(x: cx, y: y + 34)
                )
            )
            return
        }

        let u = min(1.0, age / 1.75)
        let expand = FoliaDeterministicRandom.easeOutCubic(min(1.0, u * 1.45))
        let droop = CGFloat(u * u) * baseR * 0.48
        let fade = max(0.0, 1.0 - pow(u, 1.6))

        context.drawLayer { layer in
            layer.blendMode = .plusLighter

            // Brief flash core
            if u < 0.25 {
                let flashA = (1.0 - u / 0.25) * 0.72
                let flashR = baseR * 0.38 * CGFloat(1.0 + u)
                layer.fill(
                    Path(ellipseIn: CGRect(x: cx - flashR, y: cy - flashR, width: flashR * 2, height: flashR * 2)),
                    with: .radialGradient(
                        Gradient(colors: [.white.opacity(flashA), cMain.opacity(flashA * 0.5), .clear]),
                        center: CGPoint(x: cx, y: cy),
                        startRadius: 2,
                        endRadius: flashR
                    )
                )
            }

            // Outer chrysanthemum burst ring
            let rays = 24
            for i in 0..<rays {
                let angle = Double(i) * (2.0 * .pi / Double(rays)) + FoliaDeterministicRandom.signed(s ^ UInt64(i)) * 0.08
                let dist = baseR * CGFloat(expand)
                let tipX = cx + cos(angle) * dist
                let tipY = cy + sin(angle) * dist + droop
                let prevDist = baseR * CGFloat(max(0, expand - 0.16))
                let tailX = cx + cos(angle) * prevDist
                let tailY = cy + sin(angle) * prevDist + droop * 0.65

                var streak = Path()
                streak.move(to: CGPoint(x: tailX, y: tailY))
                streak.addLine(to: CGPoint(x: tipX, y: tipY))
                layer.stroke(streak, with: .color(cMain.opacity(fade * 0.85)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))

                layer.fill(
                    Path(ellipseIn: CGRect(x: tipX - 2.2, y: tipY - 2.2, width: 4.4, height: 4.4)),
                    with: .color(.white.opacity(fade * 0.90))
                )
            }

            // Inner contrasting pistil ring
            let innerRays = 12
            for i in 0..<innerRays {
                let angle = Double(i) * (2.0 * .pi / Double(innerRays)) + 0.18
                let dist = baseR * 0.54 * CGFloat(expand)
                let px = cx + cos(angle) * dist
                let py = cy + sin(angle) * dist + droop * 0.45
                layer.fill(
                    Path(ellipseIn: CGRect(x: px - 2.5, y: py - 2.5, width: 5, height: 5)),
                    with: .color(cInner.opacity(fade * 0.92))
                )
            }
        }
    }

    private func drawCollageChrome(size: CGSize, time: TimeInterval, line: FoliaLine?, in context: inout GraphicsContext) {
        // Left-edge vertical cinema filmstrip
        let stripW: CGFloat = 24
        context.fill(Path(CGRect(x: 10, y: 0, width: stripW, height: size.height)), with: .color(.white.opacity(0.08)))
        var offset = CGFloat((time * 28.0).truncatingRemainder(dividingBy: 30.0))
        while offset < size.height {
            let hole = CGRect(x: 16, y: offset, width: 12, height: 10)
            context.fill(Path(roundedRect: hole, cornerRadius: 2), with: .color(.black.opacity(0.45)))
            offset += 30
        }

        // Diagonal pastel washi-tape accent ribbon in top-right
        var tapeCtx = context
        tapeCtx.translateBy(x: size.width - 78, y: 64)
        tapeCtx.rotate(by: .degrees(18))
        tapeCtx.fill(
            Path(CGRect(x: -64, y: -12, width: 128, height: 24)),
            with: .color(kawaiiPalette[0].opacity(0.42))
        )
        tapeCtx.stroke(
            Path(CGRect(x: -64, y: -12, width: 128, height: 24)),
            with: .color(.white.opacity(0.45)),
            style: StrokeStyle(lineWidth: 1, dash: [4, 4])
        )

        if let line {
            let badge = String(format: "#%02d HANABI", max(1, line.index + 1))
            let res = context.resolve(Text(verbatim: badge).font(.system(size: 10, weight: .black).monospacedDigit()).foregroundColor(Color(red: 0.169, green: 0.122, blue: 0.239)))
            let br = CGRect(x: size.width - 122, y: size.height - 48, width: 92, height: 22)
            context.fill(Path(roundedRect: br, cornerRadius: 11), with: .color(kawaiiPalette[1].opacity(0.90)))
            context.draw(res, at: CGPoint(x: br.midX, y: br.midY), anchor: .center)
        }
    }

    private func drawLyricBlocks(line: FoliaLine, size: CGSize, swingDeg: Double, fade: Double, in context: inout GraphicsContext) {
        let playTime = input.playbackTime
        let words = line.words.isEmpty ? [
            FoliaWord(id: line.id, index: 0, text: line.text, startTime: line.startTime, endTime: line.endTime, graphemes: line.graphemes, isCJK: FoliaLyricDocument.containsCJK(line.text))
        ] : line.words

        let fs = min(max(min(size.width, size.height) * 0.068, 22), 52) * CGFloat(input.fontScale)
        let maxRowW = size.width * 0.78
        let gap = fs * 0.30
        var rows: [[FoliaWord]] = [[]]
        var curW: CGFloat = 0
        for w in words {
            let ww = FoliaTextMetrics.estimatedWidth(of: w.text, fontSize: fs) + fs * 0.42
            let need = rows[rows.count - 1].isEmpty ? ww : gap + ww
            if !rows[rows.count - 1].isEmpty && curW + need > maxRowW {
                rows.append([w])
                curW = ww
            } else {
                rows[rows.count - 1].append(w)
                curW += need
            }
        }

        var container = context
        container.translateBy(x: size.width * 0.5, y: size.height * 0.54)
        container.rotate(by: .degrees(swingDeg))

        let plumInk = Color(red: 0.169, green: 0.122, blue: 0.239)
        let rowH = fs * 1.56
        var cy = -CGFloat(rows.count) * rowH * 0.5 + rowH * 0.5
        for row in rows {
            let widths = row.map { FoliaTextMetrics.estimatedWidth(of: $0.text, fontSize: fs) + fs * 0.42 }
            let span = widths.reduce(0, +) + gap * CGFloat(max(row.count - 1, 0))
            let fit = span > maxRowW ? maxRowW / span : 1.0
            let effFs = fs * fit
            var cx = -(span * fit) * 0.5
            for (i, w) in row.enumerated() {
                let bw = widths[i] * fit
                let bh = effFs * 1.32
                let isWaiting = playTime < w.startTime - line.wordLookahead
                let isActive = !isWaiting && playTime <= max(w.endTime, w.startTime + 0.16)
                let elapsed = max(0, playTime - (w.startTime - line.wordLookahead))
                let bounce = isWaiting ? 0.85 : (0.85 + CGFloat(FoliaDeterministicRandom.dampedSpring(elapsed: elapsed, stiffness: 250, damping: 16)) * 0.19)
                let color = kawaiiPalette[w.index % kawaiiPalette.count]

                var wCtx = container
                wCtx.opacity = (isWaiting ? 0.20 : 1.0) * fade
                wCtx.translateBy(x: cx + bw * 0.5, y: cy)
                wCtx.scaleBy(x: bounce, y: bounce)

                let rect = CGRect(x: -bw * 0.5, y: -bh * 0.5, width: bw, height: bh)
                if input.hanabiShowsCollage && !isWaiting {
                    wCtx.fill(Path(roundedRect: rect, cornerRadius: effFs * 0.24), with: .color(isActive ? color : .white.opacity(0.92)))
                    wCtx.stroke(Path(roundedRect: rect, cornerRadius: effFs * 0.24), with: .color(plumInk.opacity(0.35)), lineWidth: 1.2)
                }
                let textCol = (input.hanabiShowsCollage && !isWaiting) ? plumInk : .white
                let resolved = wCtx.resolve(Text(verbatim: w.text).font(FoliaTypography.font(size: effFs, weight: .black, serif: input.prefersSerif)).foregroundColor(textCol))
                wCtx.draw(resolved, at: .zero, anchor: .center)
                cx += bw + gap * fit
            }
            cy += rowH
        }
    }
}
