import SwiftUI

/// 回环 (Claddagh): 3D tilted slender elliptical orbit ring with an audio-reactive
/// perpendicular luminous gradient axis line and depth-faded tangent-oriented graphemes.
struct FoliaCladdaghVisualizer: View {
    let input: FoliaVisualizerInput

    @State private var orbit = OrbitState()

    final class OrbitState {
        var lineOffset: Double = 0
        var velocity: Double = 0
        var lastVisualTime: Double?
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 10, size.height > 10, !input.document.lines.isEmpty else { return }

            let activeIdx = input.runtime.activeIndex ?? 0
            let targetOffset = Double(activeIdx) * .pi
            let dt: Double
            if let last = orbit.lastVisualTime {
                dt = max(0, min(input.visualTime - last, 0.12))
            } else {
                dt = 0
                orbit.lineOffset = targetOffset
            }
            orbit.lastVisualTime = input.visualTime

            if input.reduceMotion || dt == 0 {
                orbit.lineOffset = targetOffset
                orbit.velocity = 0
            } else {
                orbit.lineOffset = FoliaDeterministicRandom.smoothDamp(
                    current: orbit.lineOffset,
                    target: targetOffset,
                    velocity: &orbit.velocity,
                    smoothTime: 0.36,
                    deltaTime: dt
                )
            }

            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.46)
            let tiltRad = -input.claddaghEllipseTiltDegrees * .pi / 180.0
            let cosT = cos(tiltRad)
            let sinT = sin(tiltRad)

            let baseRx = min(size.width, size.height) * (size.width < 560 ? 0.50 : 0.46)
            let audioScale = 1.0 + input.audio.power * (input.intensity == .calm ? 0.06 : 0.16)
            let rx = baseRx * audioScale
            let ry = rx * 0.098

            // Draw subtle elliptical orbit guide ring
            var ringCtx = context
            ringCtx.translateBy(x: center.x, y: center.y)
            ringCtx.rotate(by: .radians(tiltRad))
            ringCtx.stroke(
                Path(ellipseIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2)),
                with: .color(input.palette.secondaryTextColor.opacity(0.12 + input.audio.beatPulse * 0.08)),
                lineWidth: 1.0
            )

            // Audio-reactive perpendicular luminous gradient axis line
            let axisAngle = (90.0 - input.claddaghEllipseTiltDegrees) * .pi / 180.0
            let bassSqr = input.audio.bass * input.audio.bass
            let axisLen = min(size.width, size.height) * 0.34 * (1.0 + bassSqr * 0.65)
            let axisHalf = axisLen * 0.5
            let axisColor = input.palette.accentColor
            var axisCtx = context
            axisCtx.translateBy(x: center.x, y: center.y)
            axisCtx.rotate(by: .radians(axisAngle))
            let axisRect = CGRect(x: -axisHalf, y: -(1.2 + bassSqr * 1.4), width: axisLen, height: 2.4 + bassSqr * 2.8)
            let gradient = Gradient(colors: [
                .clear,
                input.palette.primaryTextColor.opacity(0.45 + input.audio.power * 0.4),
                axisColor.opacity(0.85 + input.audio.beatPulse * 0.15),
                input.palette.primaryTextColor.opacity(0.45 + input.audio.power * 0.4),
                .clear,
            ])
            if input.glowIntensity > 0.05 {
                let haloH = (2.4 + bassSqr * 2.8) * 3.2
                let haloRect = CGRect(x: -axisHalf, y: -haloH * 0.5, width: axisLen, height: haloH)
                let haloGradient = Gradient(colors: [
                    .clear,
                    axisColor.opacity(min(0.24 * input.glowIntensity, 0.36)),
                    axisColor.opacity(min(0.32 * input.glowIntensity, 0.44)),
                    axisColor.opacity(min(0.24 * input.glowIntensity, 0.36)),
                    .clear,
                ])
                axisCtx.fill(Path(haloRect), with: .linearGradient(haloGradient, startPoint: CGPoint(x: -axisHalf, y: 0), endPoint: CGPoint(x: axisHalf, y: 0)))
            }
            axisCtx.fill(Path(axisRect), with: .linearGradient(gradient, startPoint: CGPoint(x: -axisHalf, y: 0), endPoint: CGPoint(x: axisHalf, y: 0)))

            // Draw previous, active, and next lines projected onto the ellipse
            let baseFontSize = min(max(min(size.width, size.height) * 0.078, 28), 64) * CGFloat(input.fontScale)
            let startIdx = max(0, activeIdx - 1)
            let endIdx = min(input.document.lines.count - 1, activeIdx + 1)

            struct ProjectedGlyph {
                let text: String
                let x: CGFloat
                let y: CGFloat
                let angle: Double
                let depth: Double
                let scale: CGFloat
                let opacity: Double
                let isActiveLine: Bool
                let isLit: Bool
                let isSinging: Bool
                let fontSize: CGFloat
            }

            var projected: [ProjectedGlyph] = []

            for lineIdx in startIdx...endIdx {
                let line = input.document.lines[lineIdx]
                let graphemes = line.graphemes
                guard !graphemes.isEmpty else { continue }

                let lineProgress = FoliaDeterministicRandom.clamped((input.playbackTime - line.startTime) / max(line.duration, 0.2), to: 0...1)
                let angularWidth = min(.pi * 0.86, max(0.32, Double(graphemes.count) * (FoliaLyricDocument.containsCJK(line.text) ? 0.14 : 0.078)))
                let step = angularWidth / Double(max(graphemes.count, 1))
                let wordDrift = (lineIdx == activeIdx) ? (lineProgress - 0.5) * angularWidth * 0.42 : 0
                let isActiveLine = lineIdx == activeIdx

                for (gIdx, g) in graphemes.enumerated() where !g.isWhitespace {
                    let nominalAngle = (Double(gIdx) - Double(graphemes.count - 1) * 0.5) * step
                    let theta = Double(lineIdx) * .pi + nominalAngle
                    let psi = theta - orbit.lineOffset - wordDrift
                    let localCos = cos(psi)
                    let depth = (localCos + 1.0) * 0.5
                    let spacingFactor = 0.35 + 0.65 * pow(depth, 1.2)

                    let rawX = sin(psi) * rx * spacingFactor
                    var rawY = localCos * ry
                    if line.isChorus && isActiveLine {
                        let stagger = baseFontSize * CGFloat(0.08 + input.audio.power * 0.12)
                        rawY += (gIdx.isMultiple(of: 2) ? 1 : -1) * stagger
                    }

                    let x = center.x + rawX * cosT - rawY * sinT
                    let y = center.y + rawX * sinT + rawY * cosT

                    let tanX = cos(psi) * rx
                    let tanY = -sin(psi) * ry
                    let rTanX = tanX * cosT - tanY * sinT
                    let rTanY = tanX * sinT + tanY * cosT
                    var angle = atan2(rTanY, rTanX)
                    // Keep glyph readable (never upside-down)
                    if angle > .pi * 0.5 { angle -= .pi }
                    if angle < -.pi * 0.5 { angle += .pi }

                    let focus = max(0, 1.0 - abs(psi) / (.pi * 0.56))
                    let opacity = (isActiveLine ? 0.18 + focus * 0.82 : 0.08 + focus * 0.24) * (0.28 + 0.72 * depth)
                    let focusScale: Double = isActiveLine ? (0.85 + focus * 0.30) : 0.72
                    let scale = CGFloat(0.62 + 0.52 * depth * focusScale)
                    let isLit = input.playbackTime >= g.startTime - 0.04
                    let isSinging = input.playbackTime >= g.startTime - 0.04 && input.playbackTime <= max(g.endTime + 0.16, g.startTime + 0.18)

                    projected.append(
                        ProjectedGlyph(
                            text: g.text,
                            x: x,
                            y: y,
                            angle: angle,
                            depth: depth,
                            scale: scale,
                            opacity: opacity,
                            isActiveLine: isActiveLine,
                            isLit: isLit,
                            isSinging: isSinging,
                            fontSize: baseFontSize
                        )
                    )
                }
            }

            // Sort back-to-front by depth
            projected.sort { $0.depth < $1.depth }

            for item in projected {
                guard item.opacity > 0.02 else { continue }
                var gCtx = context
                gCtx.opacity = item.opacity
                gCtx.translateBy(x: item.x, y: item.y)
                gCtx.rotate(by: .radians(item.angle))
                gCtx.scaleBy(x: item.scale, y: item.scale)
                let color: Color = item.isSinging
                    ? input.palette.accentColor
                    : (item.isLit && item.isActiveLine ? input.palette.primaryTextColor : input.palette.secondaryTextColor)
                let font = FoliaTypography.font(size: item.fontSize, weight: item.isActiveLine ? .bold : .medium, serif: input.prefersSerif)
                let resolved = gCtx.resolve(Text(verbatim: item.text).font(font).foregroundColor(color))
                if item.isSinging && input.glowIntensity > 0.08 {
                    gCtx.drawLayer { layer in
                        layer.addFilter(.shadow(color: input.palette.glowColor.opacity(min(0.88 * input.glowIntensity, 0.95)), radius: item.fontSize * 0.28))
                        layer.draw(resolved, at: .zero, anchor: .center)
                    }
                }
                gCtx.draw(resolved, at: .zero, anchor: .center)
            }
        }
    }
}
