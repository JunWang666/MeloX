import SwiftUI

/// 雾笺 (Nebbia): Frosted glass bus window revealing either a rainy neon night streetscape
/// or a glowing dream aquarium behind condensation, with finger-wiped illuminated lyrics.
struct FoliaNebbiaVisualizer: View {
    let input: FoliaVisualizerInput

    @State private var cache = SceneCache()

    private struct Building {
        let x: Double
        let width: Double
        let height: Double
        let layer: Int
        let neonHueIndex: Int
        let hasNeon: Bool
    }

    private struct Drop {
        let x: Double
        let y: Double
        let radius: CGFloat
        let speed: Double
        let isRunner: Bool
    }

    private struct Jellyfish {
        let x: Double
        let y: Double
        let scale: CGFloat
        let phase: Double
        let driftSpeed: Double
        let colorIndex: Int
    }

    private final class SceneCache {
        var seed: UInt64?
        var buildings: [Building] = []
        var drops: [Drop] = []
        var jellies: [Jellyfish] = []

        func ensureBuilt(for seed: UInt64) {
            guard self.seed != seed else { return }
            self.seed = seed

            buildings = (0..<24).map { i in
                let s = FoliaDeterministicRandom.combine(seed ^ 0xB13E_5201, UInt64(i &* 31337))
                return Building(
                    x: Double(i) / 12.0,
                    width: 0.065 + FoliaDeterministicRandom.unit(s ^ 0x1) * 0.065,
                    height: 0.22 + FoliaDeterministicRandom.unit(s ^ 0x2) * 0.34,
                    layer: i < 12 ? 0 : 1,
                    neonHueIndex: i % 3,
                    hasNeon: FoliaDeterministicRandom.unit(s ^ 0x3) > 0.45
                )
            }

            drops = (0..<32).map { i in
                let s = FoliaDeterministicRandom.combine(seed ^ 0x8F41_2219, UInt64(i &* 19937))
                let runner = i % 5 == 0
                return Drop(
                    x: FoliaDeterministicRandom.unit(s ^ 0x1),
                    y: FoliaDeterministicRandom.unit(s ^ 0x2),
                    radius: CGFloat(runner ? 4.2 : (1.8 + FoliaDeterministicRandom.unit(s ^ 0x3) * 3.0)),
                    speed: runner ? (0.018 + FoliaDeterministicRandom.unit(s ^ 0x4) * 0.022) : 0,
                    isRunner: runner
                )
            }

            jellies = (0..<5).map { i in
                let s = FoliaDeterministicRandom.combine(seed ^ 0x44C8_7A93, UInt64(i &* 7919))
                return Jellyfish(
                    x: 0.14 + Double(i) * 0.18 + FoliaDeterministicRandom.signed(s ^ 0x1) * 0.04,
                    y: 0.24 + FoliaDeterministicRandom.unit(s ^ 0x2) * 0.42,
                    scale: CGFloat(0.75 + FoliaDeterministicRandom.unit(s ^ 0x3) * 0.55),
                    phase: FoliaDeterministicRandom.unit(s ^ 0x4) * .pi * 2,
                    driftSpeed: 0.35 + FoliaDeterministicRandom.unit(s ^ 0x5) * 0.35,
                    colorIndex: i % 3
                )
            }
        }
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 10, size.height > 10 else { return }
            cache.ensureBuilt(for: input.document.seed)
            let t = input.reduceMotion ? 0.0 : input.visualTime

            // 1. Scene behind frosted window
            switch input.nebbiaScene {
            case .rainyCity:
                drawRainyCity(size: size, time: t, in: &context)
            case .aquarium:
                drawAquarium(size: size, time: t, in: &context)
            }

            // 2. Milky condensation fog veil
            let fogTint = FoliaTypography.mixRGB(SIMD3(0.76, 0.82, 0.88), input.palette.accent, t: 0.14)
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .color(Color(foliaRGB: fogTint, opacity: 0.28))
            )

            // 3. Soft sweeping spotlight tracking active lyric position
            let activeLine = input.runtime.activeLine ?? input.runtime.recentCompletedLine
            let activeProgress = activeLine.map { FoliaDeterministicRandom.clamped((input.playbackTime - $0.startTime) / $0.duration, to: 0...1) } ?? 0.5
            let spotX = size.width * CGFloat(0.24 + activeProgress * 0.52)
            let spotY = size.height * 0.46
            context.drawLayer { layer in
                layer.blendMode = .plusLighter
                layer.fill(
                    Path(ellipseIn: CGRect(x: spotX - 240, y: spotY - 190, width: 480, height: 380)),
                    with: .radialGradient(
                        Gradient(colors: [input.palette.accentColor.opacity(0.20 + input.audio.beatPulse * 0.08), .clear]),
                        center: CGPoint(x: spotX, y: spotY),
                        startRadius: 10,
                        endRadius: 240
                    )
                )
            }

            // 4. Condensation water droplets & slow vertical runners
            drawDroplets(size: size, time: t, in: &context)

            // 5. Finger-written wiped-clear lyrics on fogged glass
            if let line = activeLine, !line.text.isEmpty {
                drawFingerWrittenLyric(line: line, size: size, in: &context)
            }
        }
    }

    private func drawRainyCity(size: CGSize, time: TimeInterval, in context: inout GraphicsContext) {
        let horizonY = size.height * 0.72
        let skyTop = FoliaTypography.mixRGB(SIMD3(0.03, 0.045, 0.095), input.palette.background, t: 0.35)
        let skyBot = FoliaTypography.mixRGB(SIMD3(0.11, 0.14, 0.26), input.palette.accent, t: 0.25)

        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(
                Gradient(colors: [Color(foliaRGB: skyTop), Color(foliaRGB: skyBot), Color(red: 0.04, green: 0.05, blue: 0.08)]),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: size.height)
            )
        )

        // Parallax scrolling skyline silhouettes + glowing neon bokeh bars
        for pass in 0...1 {
            let speed = pass == 0 ? 0.012 : 0.032
            let color = pass == 0 ? Color(red: 0.055, green: 0.07, blue: 0.12) : Color(red: 0.025, green: 0.035, blue: 0.06)
            for b in cache.buildings where b.layer == pass {
                var bx = (b.x - time * speed).truncatingRemainder(dividingBy: 1.2)
                if bx < -0.15 { bx += 1.2 }
                let bw = b.width * size.width
                let bh = b.height * size.height * (pass == 0 ? 0.75 : 1.0)
                let rect = CGRect(x: bx * size.width, y: horizonY - bh, width: bw, height: bh + 2)
                context.fill(Path(rect), with: .color(color))

                if b.hasNeon {
                    let neonColor = Color(foliaRGB: input.palette.keywordRGB(at: b.neonHueIndex))
                    let nx = rect.minX + bw * 0.22
                    let ny = rect.minY + bh * 0.18
                    let nh = bh * 0.28
                    context.fill(Path(CGRect(x: nx, y: ny, width: 4, height: nh)), with: .color(neonColor.opacity(0.65)))
                    // Wet road vertical smeared reflection
                    let reflRect = CGRect(x: nx - 12, y: horizonY, width: 28, height: size.height * 0.28)
                    context.fill(
                        Path(reflRect),
                        with: .linearGradient(
                            Gradient(colors: [neonColor.opacity(0.32), .clear]),
                            startPoint: CGPoint(x: nx, y: horizonY),
                            endPoint: CGPoint(x: nx, y: size.height)
                        )
                    )
                }
            }
        }

        // Passing soft warm car headlights
        var carX = (time * 0.11).truncatingRemainder(dividingBy: 1.4) - 0.2
        carX *= size.width
        let carY = horizonY + size.height * 0.08
        for offset in [-26.0, 26.0] {
            let hx = carX + offset
            context.fill(
                Path(ellipseIn: CGRect(x: hx - 22, y: carY - 12, width: 44, height: 24)),
                with: .radialGradient(
                    Gradient(colors: [Color(red: 1.0, green: 0.90, blue: 0.68, opacity: 0.52), .clear]),
                    center: CGPoint(x: hx, y: carY),
                    startRadius: 2,
                    endRadius: 22
                )
            )
        }

        // Diagonal rain streaks
        var rain = Path()
        for i in 0..<36 {
            let rx = CGFloat((Double(i) * 0.037 + time * 0.18).truncatingRemainder(dividingBy: 1.0)) * size.width
            let ry = CGFloat((Double(i) * 0.071 + time * 0.95).truncatingRemainder(dividingBy: 1.0)) * size.height
            rain.move(to: CGPoint(x: rx, y: ry))
            rain.addLine(to: CGPoint(x: rx - 8, y: ry + 26))
        }
        context.stroke(rain, with: .color(.white.opacity(0.16)), lineWidth: 1.0)
    }

    private func drawAquarium(size: CGSize, time: TimeInterval, in context: inout GraphicsContext) {
        let topRGB = FoliaTypography.mixRGB(SIMD3(0.05, 0.24, 0.34), input.palette.accent, t: 0.28)
        let botRGB = FoliaTypography.mixRGB(SIMD3(0.015, 0.05, 0.11), input.palette.background, t: 0.35)
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(
                Gradient(colors: [Color(foliaRGB: topRGB), Color(foliaRGB: botRGB)]),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: size.height)
            )
        )

        // Shimmering water surface caustic light shafts
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for i in 0..<5 {
                let bx = size.width * CGFloat(0.12 + Double(i) * 0.19) + CGFloat(sin(time * 0.5 + Double(i)) * 28)
                var ray = Path()
                ray.move(to: CGPoint(x: bx - 18, y: -10))
                ray.addLine(to: CGPoint(x: bx + 18, y: -10))
                ray.addLine(to: CGPoint(x: bx + 92, y: size.height * 0.85))
                ray.addLine(to: CGPoint(x: bx - 36, y: size.height * 0.85))
                ray.closeSubpath()
                layer.fill(
                    ray,
                    with: .linearGradient(
                        Gradient(colors: [Color(red: 0.52, green: 0.92, blue: 1.0, opacity: 0.14), .clear]),
                        startPoint: CGPoint(x: bx, y: 0),
                        endPoint: CGPoint(x: bx, y: size.height * 0.85)
                    )
                )
            }
        }

        // Swaying kelp silhouettes along bottom
        var kelp = Path()
        for i in 0..<9 {
            let kx = size.width * CGFloat(0.05 + Double(i) * 0.115)
            let kh = size.height * CGFloat(0.18 + Double((i * 37) % 14) * 0.012)
            let sway = CGFloat(sin(time * 1.15 + Double(i) * 0.9) * (16 + input.audio.beatPulse * 14))
            kelp.move(to: CGPoint(x: kx, y: size.height))
            kelp.addQuadCurve(
                to: CGPoint(x: kx + sway, y: size.height - kh),
                control: CGPoint(x: kx - sway * 0.4, y: size.height - kh * 0.5)
            )
        }
        context.stroke(kelp, with: .color(Color(red: 0.04, green: 0.16, blue: 0.22, opacity: 0.85)), style: StrokeStyle(lineWidth: 10, lineCap: .round))

        // Translucent pulsing jellyfish
        let pulse = input.audio.beatPulse
        for j in cache.jellies {
            let jx = j.x * size.width + sin(time * j.driftSpeed + j.phase) * 26
            let jy = j.y * size.height + cos(time * j.driftSpeed * 0.8 + j.phase) * 18
            let contract = 1.0 + sin(time * 2.2 + j.phase) * 0.10 + pulse * 0.12
            let rx = 24 * j.scale * CGFloat(contract)
            let ry = 18 * j.scale / CGFloat(contract)
            let jColor = Color(foliaRGB: input.palette.keywordRGB(at: j.colorIndex))

            var bell = Path()
            bell.addArc(center: CGPoint(x: jx, y: jy), radius: rx, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            bell.addQuadCurve(to: CGPoint(x: jx - rx, y: jy), control: CGPoint(x: jx, y: jy + ry * 0.35))
            context.fill(bell, with: .color(jColor.opacity(0.32)))
            context.stroke(bell, with: .color(jColor.opacity(0.68)), lineWidth: 1.2)

            var tents = Path()
            for k in -2...2 {
                let tx = jx + CGFloat(k) * rx * 0.34
                let sway = CGFloat(sin(time * 2.0 + j.phase + Double(k)) * 10)
                tents.move(to: CGPoint(x: tx, y: jy))
                tents.addQuadCurve(to: CGPoint(x: tx + sway, y: jy + rx * 1.9), control: CGPoint(x: tx - sway * 0.5, y: jy + rx * 0.9))
            }
            context.stroke(tents, with: .color(jColor.opacity(0.34)), lineWidth: 1.0)
        }

        // Rising bubbles
        var bubbles = Path()
        for i in 0..<26 {
            let bx = CGFloat((Double(i) * 0.041 + sin(time * 0.6 + Double(i)) * 0.015).truncatingRemainder(dividingBy: 1.0)) * size.width
            var by = (Double(i) * 0.089 - time * (0.04 + Double(i % 4) * 0.018)).truncatingRemainder(dividingBy: 1.0)
            if by < 0 { by += 1 }
            let r = CGFloat(1.8 + Double(i % 5) * 1.3)
            bubbles.addEllipse(in: CGRect(x: bx - r, y: by * size.height - r, width: r * 2, height: r * 2))
        }
        context.stroke(bubbles, with: .color(.white.opacity(0.36)), lineWidth: 0.9)
    }

    private func drawDroplets(size: CGSize, time: TimeInterval, in context: inout GraphicsContext) {
        for d in cache.drops {
            var dy = d.y + (d.isRunner ? time * d.speed : 0)
            dy = dy.truncatingRemainder(dividingBy: 1.0)
            let cx = d.x * size.width
            let cy = dy * size.height
            let r = d.radius
            if d.isRunner {
                let trail = CGRect(x: cx - r * 0.35, y: max(0, cy - r * 14), width: r * 0.7, height: r * 14)
                context.fill(
                    Path(trail),
                    with: .linearGradient(
                        Gradient(colors: [.clear, .white.opacity(0.18)]),
                        startPoint: CGPoint(x: cx, y: trail.minY),
                        endPoint: CGPoint(x: cx, y: trail.maxY)
                    )
                )
            }
            let rect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
            context.fill(Path(ellipseIn: rect), with: .color(Color.black.opacity(0.22)))
            context.fill(Path(ellipseIn: CGRect(x: cx - r * 0.45, y: cy - r * 0.55, width: r * 0.65, height: r * 0.55)), with: .color(.white.opacity(0.62)))
        }
    }

    private func drawFingerWrittenLyric(line: FoliaLine, size: CGSize, in context: inout GraphicsContext) {
        let playTime = input.playbackTime
        let exitElapsed = max(0, playTime - line.endTime)
        let lineFade = exitElapsed > 0 ? max(0, 1.0 - exitElapsed / 1.15) : 1.0
        guard lineFade > 0.01 else { return }

        let rawUnitW = FoliaTextMetrics.estimatedWidth(of: line.text, fontSize: 100) / 100.0
        let maxFit = (size.width * 0.80) / max(1.0, rawUnitW)
        let fs = min(max(min(size.width, size.height) * 0.088, 28), 64, maxFit) * CGFloat(input.fontScale)
        let font = FoliaTypography.font(size: fs, weight: .semibold, serif: input.prefersSerif)
        let totalW = FoliaTextMetrics.estimatedWidth(of: line.text, fontSize: fs)
        var cursorX = size.width * 0.5 - totalW * 0.5
        let cy = size.height * 0.46

        for g in line.graphemes {
            let gw = FoliaTextMetrics.estimatedWidth(of: g.text, fontSize: fs)
            let p = FoliaDeterministicRandom.clamped((playTime - (g.startTime - 0.08)) / max(0.14, g.endTime - g.startTime), to: 0...1)
            if p > 0.01 {
                let eased = FoliaDeterministicRandom.easeOutCubic(p)
                let gx = cursorX + gw * 0.5
                var gCtx = context
                gCtx.opacity = eased * lineFade
                // Damp clear-glass glow halo around wiped stroke
                let haloR = fs * 0.72
                gCtx.fill(
                    Path(ellipseIn: CGRect(x: gx - haloR, y: cy - haloR, width: haloR * 2, height: haloR * 2)),
                    with: .radialGradient(
                        Gradient(colors: [Color.white.opacity(0.16), .clear]),
                        center: CGPoint(x: gx, y: cy),
                        startRadius: 2,
                        endRadius: haloR
                    )
                )
                let resolved = gCtx.resolve(Text(verbatim: g.text).font(font).foregroundColor(.white))
                if input.glowIntensity > 0.08 {
                    gCtx.drawLayer { layer in
                        layer.addFilter(.shadow(color: input.palette.accentColor.opacity(0.60 * input.glowIntensity), radius: fs * 0.16))
                        layer.draw(resolved, at: CGPoint(x: cursorX, y: cy), anchor: .leading)
                    }
                }
                gCtx.draw(resolved, at: CGPoint(x: cursorX, y: cy), anchor: .leading)
            }
            cursorX += gw
        }
    }
}
