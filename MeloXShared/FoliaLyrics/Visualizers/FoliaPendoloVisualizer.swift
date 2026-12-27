import CoreGraphics
import SwiftUI

/// 时计 (Pendolo): Horological wireframe clockwork canvas (concentric rings, 60 ticks,
/// 36-tooth escapement gear, 6-spoke wheel, 48-ray guilloché, rim rivets, counter-rotating
/// sun pinion, 3 orbiting planetary gears with jewel bearings, oscillating spiral hairspring,
/// optional faint circular album cover) paired with a springy escapement-stepped circular
/// arc of up to 9 lyrics along the right semicircle.
struct FoliaPendoloVisualizer: View {
    let input: FoliaVisualizerInput

    @State private var clockState = ClockworkState()

    final class ClockworkState {
        var displayLineIndex: Double = 0
        var lineVelocity: Double = 0
        var lastVisualTime: Double?
        var cachedSize: CGSize = .zero
    }

    nonisolated struct ArcLineItem {
        let line: FoliaLine
        let index: Int
        let angleRad: Double
        let x: CGFloat
        let y: CGFloat
        let isActive: Bool
        let distance: Int
        let alpha: Double
        let scale: CGFloat
    }

    nonisolated static func computeArcLayout(
        lines: [FoliaLine],
        targetIndex: Double,
        centerX: CGFloat,
        centerY: CGFloat,
        baseRadius: CGFloat,
        arcAngleDeg: Double = 104
    ) -> [ArcLineItem] {
        guard !lines.isEmpty else { return [] }
        let totalArcRad = arcAngleDeg * .pi / 180.0
        let angleStep = totalArcRad / 8.0
        let activeInt = Int(targetIndex.rounded())
        let windowStart = max(0, activeInt - 5)
        let windowEnd = min(lines.count - 1, activeInt + 5)

        var items: [ArcLineItem] = []
        for i in windowStart...windowEnd {
            let diff = Double(i) - targetIndex
            let angleRad = diff * angleStep
            if abs(angleRad) >= .pi * 0.48 { continue }
            let x = centerX + baseRadius * CGFloat(cos(angleRad))
            let y = centerY + baseRadius * CGFloat(sin(angleRad))
            let absDist = abs(diff)
            let isActive = absDist < 0.45
            let alpha = max(0.10, pow(cos(angleRad * 0.78), 2.4) * max(0.25, 1.0 - absDist * 0.19))
            let scale = CGFloat(isActive ? 1.18 : max(0.68, 1.0 - absDist * 0.085))
            items.append(
                ArcLineItem(
                    line: lines[i],
                    index: i,
                    angleRad: angleRad,
                    x: x,
                    y: y,
                    isActive: isActive,
                    distance: Int(absDist.rounded()),
                    alpha: alpha,
                    scale: scale
                )
            )
        }
        return items
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 20, size.height > 20 else { return }
            clockState.cachedSize = size

            let isCompact = size.width < 560
            let centerX = isCompact ? -size.width * 0.16 : size.width * 0.06
            let centerY = size.height * (isCompact ? 0.46 : 0.49)
            let baseRadius = min(size.width, size.height) * (isCompact ? 0.42 : 0.44)

            let targetIndex = Double(input.runtime.activeIndex ?? 0)
            let dt: Double
            if let last = clockState.lastVisualTime {
                dt = max(0, min(input.visualTime - last, 0.12))
            } else {
                dt = 0
                clockState.displayLineIndex = targetIndex
            }
            clockState.lastVisualTime = input.visualTime

            if input.reduceMotion || dt == 0 {
                clockState.displayLineIndex = targetIndex
                clockState.lineVelocity = 0
            } else {
                clockState.displayLineIndex = FoliaDeterministicRandom.smoothDamp(
                    current: clockState.displayLineIndex,
                    target: targetIndex,
                    velocity: &clockState.lineVelocity,
                    smoothTime: 0.28,
                    deltaTime: dt
                )
            }

            let escapementAngle = -clockState.displayLineIndex * (.pi / 18.0)
            let phase = input.reduceMotion ? 0 : input.visualTime
            let bassOsc = input.reduceMotion ? 0 : sin(phase * 3.6) * (0.28 + input.audio.bass * 0.35 + input.audio.beatPulse * 0.22)

            drawClockwork(
                in: &context,
                centerX: centerX,
                centerY: centerY,
                baseRadius: baseRadius,
                escapementAngle: escapementAngle,
                phase: phase,
                bassOsc: bassOsc
            )

            // Draw lyric arc along right semicircle
            let arcRadius = baseRadius * (isCompact ? 1.18 : 1.16)
            let items = Self.computeArcLayout(
                lines: input.document.lines,
                targetIndex: clockState.displayLineIndex,
                centerX: centerX,
                centerY: centerY,
                baseRadius: arcRadius
            )

            let maxTextWidth = max(size.width - (centerX + arcRadius) - 36, size.width * 0.42)
            let baseFontSize = min(max(min(size.width, size.height) * (isCompact ? 0.044 : 0.039), 18), 34) * CGFloat(input.fontScale)

            for item in items {
                let fs = baseFontSize * item.scale
                let rawW = FoliaTextMetrics.estimatedWidth(of: item.line.text, fontSize: fs)
                let fitScale = rawW > maxTextWidth ? maxTextWidth / rawW : 1.0
                let effectiveFS = fs * fitScale

                var lineCtx = context
                lineCtx.opacity = item.alpha
                lineCtx.translateBy(x: item.x, y: item.y)
                lineCtx.rotate(by: .radians(item.angleRad * 0.65))

                if item.isActive {
                    // Indicator tick pointing at the focal lyric
                    var pointer = Path()
                    pointer.move(to: CGPoint(x: -18, y: 0))
                    pointer.addLine(to: CGPoint(x: -6, y: 0))
                    lineCtx.stroke(pointer, with: .color(input.palette.accentColor.opacity(0.92)), lineWidth: 2.0)

                    // Per-grapheme luminous sweep across active line
                    let font = FoliaTypography.font(size: effectiveFS, weight: .bold, serif: input.prefersSerif)
                    let widths = item.line.graphemes.map { FoliaTextMetrics.estimatedWidth(of: $0.text, fontSize: effectiveFS) }
                    var cursorX: CGFloat = 6
                    for (gIdx, g) in item.line.graphemes.enumerated() {
                        let gW = gIdx < widths.count ? widths[gIdx] : effectiveFS * 0.5
                        let sung = input.playbackTime >= g.startTime - 0.03
                        let singing = input.playbackTime >= g.startTime - 0.03 && input.playbackTime <= max(g.endTime + 0.14, g.startTime + 0.18)
                        let color: Color = singing ? input.palette.accentColor : (sung ? input.palette.primaryTextColor : input.palette.secondaryTextColor.opacity(0.45))
                        let resolved = lineCtx.resolve(Text(verbatim: g.text).font(font).foregroundColor(color))
                        if singing && input.glowIntensity > 0.08 {
                            lineCtx.drawLayer { layer in
                                layer.addFilter(.shadow(color: input.palette.glowColor.opacity(min(0.85 * input.glowIntensity, 0.92)), radius: effectiveFS * 0.25))
                                layer.draw(resolved, at: CGPoint(x: cursorX, y: 0), anchor: .leading)
                            }
                        }
                        lineCtx.draw(resolved, at: CGPoint(x: cursorX, y: 0), anchor: .leading)
                        cursorX += gW
                    }

                    if let trans = item.line.translation, !trans.isEmpty {
                        let tFont = FoliaTypography.font(size: effectiveFS * 0.48, weight: .medium, serif: input.prefersSerif)
                        let tResolved = lineCtx.resolve(Text(verbatim: trans).font(tFont).foregroundColor(input.palette.secondaryTextColor.opacity(0.72)))
                        lineCtx.draw(tResolved, at: CGPoint(x: 6, y: effectiveFS * 0.92), anchor: .leading)
                    }
                } else {
                    let font = FoliaTypography.font(size: effectiveFS, weight: .medium, serif: input.prefersSerif)
                    let resolved = lineCtx.resolve(Text(verbatim: item.line.text).font(font).foregroundColor(input.palette.primaryTextColor))
                    lineCtx.draw(resolved, at: CGPoint(x: 6, y: 0), anchor: .leading)
                }
            }
        }
    }

    private func drawClockwork(
        in context: inout GraphicsContext,
        centerX: CGFloat,
        centerY: CGFloat,
        baseRadius: CGFloat,
        escapementAngle: Double,
        phase: Double,
        bassOsc: Double
    ) {
        let primary = input.palette.primaryTextColor
        let accent = input.palette.accentColor

        // Subtle dark watch face radial backdrop
        let gradR = baseRadius * 1.48
        context.fill(
            Path(ellipseIn: CGRect(x: centerX - gradR, y: centerY - gradR, width: gradR * 2, height: gradR * 2)),
            with: .radialGradient(
                Gradient(colors: [input.palette.backgroundColor.opacity(0.72), input.palette.backgroundColor.opacity(0.32), .clear]),
                center: CGPoint(x: centerX, y: centerY),
                startRadius: 0,
                endRadius: gradR
            )
        )

        // Optional faint circular cover inside the dial
        if input.pendoloShowsCoverInDial, let cover = input.coverImage {
            let coverR = baseRadius * 0.78
            var coverCtx = context
            let clipRect = CGRect(x: centerX - coverR, y: centerY - coverR, width: coverR * 2, height: coverR * 2)
            coverCtx.clip(to: Path(ellipseIn: clipRect))
            coverCtx.opacity = 0.24
            coverCtx.draw(Image(decorative: cover, scale: 1.0), in: clipRect)
        }

        guard input.pendoloShowsClockworkDecor else { return }

        // 1. Concentric technical guide rings (2 batched paths)
        var mainRings = Path()
        var bevelRings = Path()
        for mult in [0.30, 0.60, 0.85, 0.88, 0.92, 1.15, 1.40] {
            let r = baseRadius * mult
            let rect = CGRect(x: centerX - r, y: centerY - r, width: r * 2, height: r * 2)
            if mult == 0.88 || mult == 0.92 {
                bevelRings.addEllipse(in: rect)
            } else {
                mainRings.addEllipse(in: rect)
            }
        }
        context.stroke(mainRings, with: .color(primary.opacity(0.16)), lineWidth: 1.0)
        context.stroke(bevelRings, with: .color(primary.opacity(0.14)), lineWidth: 0.7)

        // 2. 60 radial ticks around outer dial ring (2 batched paths)
        let tickR = baseRadius * 1.15
        var majorTicks = Path()
        var minorTicks = Path()
        for i in 0..<60 {
            let a = (Double(i) * 2.0 * .pi) / 60.0 + escapementAngle * 0.2
            let isMajor = i % 5 == 0
            let len: CGFloat = isMajor ? 12 : 6
            let ca = cos(a)
            let sa = sin(a)
            let p0 = CGPoint(x: centerX + tickR * ca, y: centerY + tickR * sa)
            let p1 = CGPoint(x: centerX + (tickR + len) * ca, y: centerY + (tickR + len) * sa)
            if isMajor {
                majorTicks.move(to: p0)
                majorTicks.addLine(to: p1)
            } else {
                minorTicks.move(to: p0)
                minorTicks.addLine(to: p1)
            }
        }
        context.stroke(majorTicks, with: .color(accent.opacity(0.42)), lineWidth: 1.5)
        context.stroke(minorTicks, with: .color(primary.opacity(0.18)), lineWidth: 0.9)

        // 3. Main 36-tooth trapezoidal escapement gear
        drawGear(in: &context, cx: centerX, cy: centerY, radius: baseRadius + 6, teeth: 36, toothDepth: 10, rotation: escapementAngle, stroke: accent.opacity(0.45), lineWidth: 1.8)

        // 4. Inner 6-spoke wheel with weight-reduction holes
        drawSpokedWheel(in: &context, cx: centerX, cy: centerY, hubR: baseRadius * 0.20, rimR: baseRadius * 0.85, spokes: 6, rotation: escapementAngle, stroke: primary.opacity(0.28), lineWidth: 1.4)

        // 5. 48-ray guilloché radial engraving (2 batched paths)
        let gInner = baseRadius * 0.62
        let gOuter = baseRadius * 0.83
        var evenRays = Path()
        var oddRays = Path()
        for i in 0..<48 {
            let a = (Double(i) * 2.0 * .pi) / 48.0 + escapementAngle
            let ca = cos(a)
            let sa = sin(a)
            let startR = i.isMultiple(of: 2) ? gInner : gInner + (gOuter - gInner) * 0.30
            let p0 = CGPoint(x: centerX + startR * ca, y: centerY + startR * sa)
            let p1 = CGPoint(x: centerX + gOuter * ca, y: centerY + gOuter * sa)
            if i.isMultiple(of: 2) {
                evenRays.move(to: p0)
                evenRays.addLine(to: p1)
            } else {
                oddRays.move(to: p0)
                oddRays.addLine(to: p1)
            }
        }
        context.stroke(evenRays, with: .color(primary.opacity(0.11)), lineWidth: 0.7)
        context.stroke(oddRays, with: .color(primary.opacity(0.06)), lineWidth: 0.7)

        // 6. 12 rim rivets (1 batched path)
        let rivetR = baseRadius * 0.96
        var rivets = Path()
        for i in 0..<12 {
            let a = (Double(i) * 2.0 * .pi) / 12.0 + escapementAngle
            let rx = centerX + rivetR * cos(a)
            let ry = centerY + rivetR * sin(a)
            rivets.addEllipse(in: CGRect(x: rx - 2.3, y: ry - 2.3, width: 4.6, height: 4.6))
        }
        context.stroke(rivets, with: .color(primary.opacity(0.32)), lineWidth: 0.8)

        // 7. Counter-rotating 12-tooth sun pinion + center jewel bearing
        drawGear(in: &context, cx: centerX, cy: centerY, radius: baseRadius * 0.22, teeth: 12, toothDepth: 6, rotation: -escapementAngle * 2.5, stroke: accent.opacity(0.62), lineWidth: 1.8)
        drawJewel(in: &context, cx: centerX, cy: centerY, outerR: 5.5, innerR: 2.8, outerColor: accent.opacity(0.85), innerColor: .white.opacity(0.65))

        // 8. Three orbiting planetary gears
        let orbitR = baseRadius * 0.52
        let planetR = baseRadius * 0.17
        for p in 0..<3 {
            let angle = escapementAngle * 0.4 + Double(p) * (2.0 * .pi / 3.0)
            let px = centerX + orbitR * cos(angle)
            let py = centerY + orbitR * sin(angle)
            drawGear(in: &context, cx: px, cy: py, radius: planetR, teeth: 14, toothDepth: 4.5, rotation: -escapementAngle * 3.0 + Double(p) * 0.5, stroke: primary.opacity(0.28), lineWidth: 1.3)
            drawJewel(in: &context, cx: px, cy: py, outerR: 3.8, innerR: 1.9, outerColor: accent.opacity(0.75), innerColor: primary.opacity(0.5))
        }

        // 9. Upper balance wheel with oscillating spiral hairspring
        let balCx = centerX + baseRadius * 0.44
        let balCy = centerY - baseRadius * 0.66
        let balR = baseRadius * 0.22
        drawGear(in: &context, cx: balCx, cy: balCy, radius: balR, teeth: 20, toothDepth: 5.5, rotation: phase * 0.12 + bassOsc * 0.4, stroke: accent.opacity(0.55), lineWidth: 1.5)
        drawHairspring(in: &context, cx: balCx, cy: balCy, startR: balR * 0.16, endR: balR * 0.72, coils: 4, oscillation: bassOsc * 1.15, stroke: accent.opacity(0.68), lineWidth: 1.0)
        drawJewel(in: &context, cx: balCx, cy: balCy, outerR: 3.6, innerR: 1.7, outerColor: accent.opacity(0.9), innerColor: .white.opacity(0.7))
    }

    private func drawGear(
        in context: inout GraphicsContext,
        cx: CGFloat,
        cy: CGFloat,
        radius: CGFloat,
        teeth: Int,
        toothDepth: CGFloat,
        rotation: Double,
        stroke: Color,
        lineWidth: CGFloat
    ) {
        var ctx = context
        ctx.translateBy(x: cx, y: cy)
        ctx.rotate(by: .radians(rotation))

        let innerR = radius - toothDepth
        let step = (2.0 * .pi) / Double(teeth)
        var path = Path()
        for i in 0..<teeth {
            let b = Double(i) * step
            let p0 = CGPoint(x: innerR * cos(b - step * 0.22), y: innerR * sin(b - step * 0.22))
            let p1 = CGPoint(x: radius * cos(b - step * 0.12), y: radius * sin(b - step * 0.12))
            let p2 = CGPoint(x: radius * cos(b + step * 0.12), y: radius * sin(b + step * 0.12))
            let p3 = CGPoint(x: innerR * cos(b + step * 0.22), y: innerR * sin(b + step * 0.22))
            if i == 0 { path.move(to: p0) } else { path.addLine(to: p0) }
            path.addLine(to: p1)
            path.addLine(to: p2)
            path.addLine(to: p3)
        }
        path.closeSubpath()
        ctx.stroke(path, with: .color(stroke), lineWidth: lineWidth)
    }

    private func drawSpokedWheel(
        in context: inout GraphicsContext,
        cx: CGFloat,
        cy: CGFloat,
        hubR: CGFloat,
        rimR: CGFloat,
        spokes: Int,
        rotation: Double,
        stroke: Color,
        lineWidth: CGFloat
    ) {
        var ctx = context
        ctx.translateBy(x: cx, y: cy)
        ctx.rotate(by: .radians(rotation))

        var wheelPath = Path()
        wheelPath.addEllipse(in: CGRect(x: -hubR, y: -hubR, width: hubR * 2, height: hubR * 2))
        wheelPath.addEllipse(in: CGRect(x: -rimR, y: -rimR, width: rimR * 2, height: rimR * 2))

        var holesPath = Path()
        let step = (2.0 * .pi) / Double(spokes)
        let midR = (hubR + rimR) * 0.5
        let holeR = (rimR - hubR) * 0.20
        for i in 0..<spokes {
            let a = Double(i) * step
            wheelPath.move(to: CGPoint(x: hubR * cos(a), y: hubR * sin(a)))
            wheelPath.addLine(to: CGPoint(x: rimR * cos(a), y: rimR * sin(a)))

            let ha = a + step * 0.5
            let hx = midR * cos(ha)
            let hy = midR * sin(ha)
            holesPath.addEllipse(in: CGRect(x: hx - holeR, y: hy - holeR, width: holeR * 2, height: holeR * 2))
        }
        ctx.stroke(wheelPath, with: .color(stroke), lineWidth: lineWidth)
        ctx.stroke(holesPath, with: .color(stroke.opacity(0.65)), lineWidth: 1.0)
    }

    private func drawHairspring(
        in context: inout GraphicsContext,
        cx: CGFloat,
        cy: CGFloat,
        startR: CGFloat,
        endR: CGFloat,
        coils: Int,
        oscillation: Double,
        stroke: Color,
        lineWidth: CGFloat
    ) {
        var ctx = context
        ctx.translateBy(x: cx, y: cy)
        ctx.rotate(by: .radians(oscillation))

        let steps = coils * 18
        let totalAngle = Double(coils) * 2.0 * .pi
        var path = Path()
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let a = t * totalAngle
            let r = startR + (endR - startR) * CGFloat(pow(t, 0.9))
            let pt = CGPoint(x: r * cos(a), y: r * sin(a))
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        ctx.stroke(path, with: .color(stroke), lineWidth: lineWidth)
    }

    private func drawJewel(
        in context: inout GraphicsContext,
        cx: CGFloat,
        cy: CGFloat,
        outerR: CGFloat,
        innerR: CGFloat,
        outerColor: Color,
        innerColor: Color
    ) {
        context.stroke(Path(ellipseIn: CGRect(x: cx - outerR, y: cy - outerR, width: outerR * 2, height: outerR * 2)), with: .color(outerColor), lineWidth: 1.2)
        context.stroke(Path(ellipseIn: CGRect(x: cx - innerR, y: cy - innerR, width: innerR * 2, height: innerR * 2)), with: .color(innerColor), lineWidth: 0.9)
    }
}
