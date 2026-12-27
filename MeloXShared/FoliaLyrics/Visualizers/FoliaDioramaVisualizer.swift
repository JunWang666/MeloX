import simd
import SwiftUI

/// 镜台 (Diorama): Native 3D perspective camera flythrough along a winding forward
/// lyric corridor with seeded per-line geometric particle formations, SmoothDamp
/// camera rig, beat-reactive active-unit lift, and optional lower water-mirror
/// reflection plane with expanding concentric ripples.
struct FoliaDioramaVisualizer: View {
    let input: FoliaVisualizerInput

    @State private var rig = CameraRig()

    final class CameraRig {
        var pos = SIMD3<Double>(0, 0.5, -5.2)
        var vel = SIMD3<Double>(0, 0, 0)
        var look = SIMD3<Double>(0, 0, 0)
        var lookVel = SIMD3<Double>(0, 0, 0)
        var lastVisualTime: Double?
        var cachedSongID: Int?
        var cachedPath: [PathFrame] = []
    }

    nonisolated struct PathFrame: Sendable {
        let position: SIMD3<Double>
        let forward: SIMD3<Double>
        let right: SIMD3<Double>
        let up: SIMD3<Double>
        let offsetR: Double
        let offsetU: Double
        let roll: Double
    }

    nonisolated static let stepDistance = 8.0
    nonisolated static let heroDistance = 5.4

    nonisolated static func buildPath(count: Int, seed: UInt64) -> [PathFrame] {
        var frames: [PathFrame] = []
        frames.reserveCapacity(max(count, 1))
        var pos = SIMD3<Double>(0, 0, 0)
        var yaw = 0.0
        var pitch = 0.0

        for i in 0..<max(count, 1) {
            let s = FoliaDeterministicRandom.combine(seed, UInt64(i &* 1973))
            if i > 0 {
                let dYaw = FoliaDeterministicRandom.signed(s ^ 0x11) * 0.28
                let dPitch = FoliaDeterministicRandom.signed(s ^ 0x22) * 0.14
                yaw = FoliaDeterministicRandom.clamped(yaw * 0.72 + dYaw, to: -0.46...0.46)
                pitch = FoliaDeterministicRandom.clamped(pitch * 0.70 + dPitch, to: -0.22...0.22)
                let fwd = simd_normalize(SIMD3<Double>(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)))
                pos += fwd * stepDistance
            }

            let fwd = simd_normalize(SIMD3<Double>(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)))
            let worldUp = SIMD3<Double>(0, 1, 0)
            let right = simd_normalize(simd_cross(worldUp, fwd))
            let up = simd_normalize(simd_cross(fwd, right))
            let offsetR = FoliaDeterministicRandom.signed(s ^ 0x33) * 1.15
            let offsetU = FoliaDeterministicRandom.signed(s ^ 0x44) * 0.65
            let roll = FoliaDeterministicRandom.signed(s ^ 0x55) * 0.09
            frames.append(PathFrame(position: pos, forward: fwd, right: right, up: up, offsetR: offsetR, offsetU: offsetU, roll: roll))
        }
        return frames
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 20, size.height > 20, !input.document.lines.isEmpty else { return }

            let lines = input.document.lines
            if rig.cachedSongID != input.document.songID || rig.cachedPath.count != lines.count {
                rig.cachedSongID = input.document.songID
                rig.cachedPath = Self.buildPath(count: lines.count, seed: input.document.seed)
                rig.lastVisualTime = nil
            }
            let path = rig.cachedPath
            guard !path.isEmpty else { return }

            let activeIdx = min(max(input.runtime.activeIndex ?? 0, 0), lines.count - 1)
            let activeFrame = path[activeIdx]
            let activeWorldPos = activeFrame.position + activeFrame.right * activeFrame.offsetR + activeFrame.up * activeFrame.offsetU

            // Cinematic shot offset blended per line
            let shotSeed = FoliaDeterministicRandom.combine(input.document.seed, UInt64(activeIdx &* 3571))
            let shotKind = activeIdx % 6
            let breathT = input.reduceMotion ? 0 : input.visualTime
            let excursion = input.intensity.cameraExcursionScale
            let swayR = sin(breathT * 0.42 + Double(shotKind)) * 0.45 * excursion
                + FoliaDeterministicRandom.signed(shotSeed ^ 0xAA) * (shotKind == 2 ? 1.2 : 0.4) * excursion
            let swayU = cos(breathT * 0.35 + Double(shotKind)) * 0.25 * excursion
                + (shotKind == 4 ? 0.65 : 0.42)
            let dist = Self.heroDistance + (shotKind == 1 ? -0.9 : (shotKind == 3 ? 1.3 : 0.0)) + sin(breathT * 0.28) * 0.32

            let targetPos = activeWorldPos - activeFrame.forward * dist + activeFrame.right * swayR + activeFrame.up * swayU
            let targetLook = activeWorldPos

            let dt: Double
            if let last = rig.lastVisualTime {
                dt = max(0, min(input.visualTime - last, 0.12))
            } else {
                dt = 0
            }
            rig.lastVisualTime = input.visualTime

            if input.reduceMotion || dt == 0 || simd_distance(rig.pos, targetPos) > 26.0 {
                rig.pos = targetPos
                rig.look = targetLook
                rig.vel = .zero
                rig.lookVel = .zero
            } else {
                let smooth = 0.46 / max(excursion, 0.6)
                rig.pos.x = FoliaDeterministicRandom.smoothDamp(current: rig.pos.x, target: targetPos.x, velocity: &rig.vel.x, smoothTime: smooth, deltaTime: dt)
                rig.pos.y = FoliaDeterministicRandom.smoothDamp(current: rig.pos.y, target: targetPos.y, velocity: &rig.vel.y, smoothTime: smooth, deltaTime: dt)
                rig.pos.z = FoliaDeterministicRandom.smoothDamp(current: rig.pos.z, target: targetPos.z, velocity: &rig.vel.z, smoothTime: smooth, deltaTime: dt)
                rig.look.x = FoliaDeterministicRandom.smoothDamp(current: rig.look.x, target: targetLook.x, velocity: &rig.lookVel.x, smoothTime: smooth * 0.85, deltaTime: dt)
                rig.look.y = FoliaDeterministicRandom.smoothDamp(current: rig.look.y, target: targetLook.y, velocity: &rig.lookVel.y, smoothTime: smooth * 0.85, deltaTime: dt)
                rig.look.z = FoliaDeterministicRandom.smoothDamp(current: rig.look.z, target: targetLook.z, velocity: &rig.lookVel.z, smoothTime: smooth * 0.85, deltaTime: dt)
            }

            let camFwd = simd_normalize(rig.look - rig.pos)
            let camRight = simd_normalize(simd_cross(SIMD3<Double>(0, 1, 0), camFwd))
            let camUp = simd_normalize(simd_cross(camFwd, camRight))
            let focal = Double(min(size.width, size.height)) * 0.92
            let centerX = Double(size.width) * 0.5
            let horizonY = Double(size.height) * (input.dioramaShowsWaterReflection ? 0.48 : 0.50)

            func project(_ world: SIMD3<Double>) -> (point: CGPoint, depth: Double, scale: Double)? {
                let rel = world - rig.pos
                let z = simd_dot(rel, camFwd)
                guard z > 0.6 && z < 36.0 else { return nil }
                let x = simd_dot(rel, camRight)
                let y = simd_dot(rel, camUp)
                let scale = focal / z
                return (CGPoint(x: centerX + x * scale, y: horizonY - y * scale), z, scale)
            }

            func hazeAlpha(depth: Double) -> Double {
                let fadeIn = FoliaDeterministicRandom.clamped((29.0 - depth) / 9.0, to: 0...1)
                let dissolve = FoliaDeterministicRandom.clamped((depth - 1.1) / 2.2, to: 0...1)
                return fadeIn * dissolve
            }

            // 1. Optional subtle water-mirror horizon sheen & concentric beat ripples
            if input.dioramaShowsWaterReflection {
                let waterRect = CGRect(x: 0, y: horizonY + 34, width: size.width, height: size.height - (horizonY + 34))
                context.fill(
                    Path(waterRect),
                    with: .linearGradient(
                        Gradient(colors: [
                            input.palette.accentColor.opacity(0.06 + input.audio.beatPulse * 0.04),
                            input.palette.backgroundColor.opacity(0.32),
                            .clear,
                        ]),
                        startPoint: CGPoint(x: centerX, y: waterRect.minY),
                        endPoint: CGPoint(x: centerX, y: waterRect.maxY)
                    )
                )

                var horizonLine = Path()
                horizonLine.move(to: CGPoint(x: 0, y: horizonY + 34))
                horizonLine.addLine(to: CGPoint(x: size.width, y: horizonY + 34))
                context.stroke(horizonLine, with: .color(input.palette.accentColor.opacity(0.16)), lineWidth: 0.8)

                // Expanding concentric water ripples synchronized to beat / playback cadence
                let rippleCenterY = horizonY + min(size.height * 0.22, 130)
                let rippleCount = 3
                for r in 0..<rippleCount {
                    let phase = (input.visualTime * 0.58 + Double(r) / Double(rippleCount)).truncatingRemainder(dividingBy: 1.0)
                    let rx = CGFloat(45.0 + phase * Double(min(size.width, 520) * 0.62))
                    let ry = rx * 0.16
                    let rAlpha = (1.0 - phase) * (0.14 + input.audio.beatPulse * 0.20)
                    let rRect = CGRect(x: centerX - Double(rx), y: rippleCenterY - Double(ry), width: Double(rx) * 2, height: Double(ry) * 2)
                    context.stroke(Path(ellipseIn: rRect), with: .color(input.palette.accentColor.opacity(rAlpha)), lineWidth: 1.1)
                }
            }

            let windowStart = max(0, activeIdx - 2)
            let windowEnd = min(lines.count - 1, activeIdx + 4)

            // 2. 3D geometric particle formations along the corridor (batched into 2 paths)
            if input.dioramaShowsParticleField {
                var accentParticles = Path()
                var primaryParticles = Path()
                for i in (windowStart...windowEnd).reversed() {
                    let f = path[i]
                    let origin = f.position + f.right * f.offsetR + f.up * f.offsetU
                    let ringFormation = i.isMultiple(of: 2)
                    let count = 12
                    let ringR = 2.65 + sin(breathT * 0.5 + Double(i)) * 0.18
                    for k in 0..<count {
                        let s = FoliaDeterministicRandom.combine(lines[i].seed, UInt64(k &* 431))
                        let worldPt: SIMD3<Double>
                        if ringFormation {
                            let angle = Double(k) * (2.0 * .pi / Double(count)) + breathT * 0.14
                            worldPt = origin + f.forward * 1.4 + f.right * (cos(angle) * ringR) + f.up * (sin(angle) * ringR * 0.72)
                        } else {
                            let side: Double = k.isMultiple(of: 2) ? -1 : 1
                            let h = (Double(k / 2) - 3.0) * 0.62
                            worldPt = origin + f.forward * (1.2 + FoliaDeterministicRandom.unit(s) * 2.2)
                                + f.right * (side * (2.2 + FoliaDeterministicRandom.unit(s ^ 0x7) * 0.9))
                                + f.up * h
                        }
                        guard let p = project(worldPt) else { continue }
                        let radius = CGFloat(max(1.2, min(5.2, p.scale * 0.022))) * CGFloat(1.0 + input.audio.beatPulse * 0.25)
                        let rect = CGRect(x: p.point.x - radius, y: p.point.y - radius, width: radius * 2, height: radius * 2)
                        if k % 3 == 0 {
                            accentParticles.addEllipse(in: rect)
                        } else {
                            primaryParticles.addEllipse(in: rect)
                        }
                    }
                }
                let particleAlpha = 0.28 + input.audio.high * 0.24
                if !accentParticles.isEmpty {
                    context.fill(accentParticles, with: .color(input.palette.accentColor.opacity(particleAlpha)))
                }
                if !primaryParticles.isEmpty {
                    context.fill(primaryParticles, with: .color(input.palette.primaryTextColor.opacity(particleAlpha * 0.85)))
                }
            }

            // 3. Staged 3D lyric planes sorted back-to-front
            for i in (windowStart...windowEnd).reversed() {
                let line = lines[i]
                let f = path[i]
                let worldPos = f.position + f.right * f.offsetR + f.up * f.offsetU
                guard let p = project(worldPos) else { continue }

                let isActive = i == activeIdx
                let haze = hazeAlpha(depth: p.depth)
                let alpha = haze * (isActive ? 1.0 : 0.42)
                guard alpha > 0.02 else { continue }

                let baseFontPx = CGFloat(max(10, min(92, p.scale * 0.36))) * CGFloat(input.fontScale)
                let maxPlaneW = size.width * 0.84
                let rawW = FoliaTextMetrics.estimatedWidth(of: line.text, fontSize: baseFontPx)
                let fit = rawW > maxPlaneW ? maxPlaneW / rawW : 1.0
                let effectiveFS = baseFontPx * fit
                let hopY = (isActive && !input.reduceMotion) ? CGFloat(input.audio.beatPulse * 7.0) : 0

                var planeCtx = context
                planeCtx.opacity = alpha
                planeCtx.translateBy(x: p.point.x, y: p.point.y - hopY)
                planeCtx.rotate(by: .radians(f.roll))

                let font = FoliaTypography.font(size: effectiveFS, weight: isActive ? .bold : .medium, serif: input.prefersSerif)

                if isActive {
                    // Draw subtle mirror reflection beneath horizon
                    if input.dioramaShowsWaterReflection {
                        let refOffsetY = CGFloat(horizonY + 34 - p.point.y) * 2.0 + effectiveFS * 0.65
                        var refCtx = context
                        refCtx.opacity = 0.18 * haze
                        refCtx.translateBy(x: p.point.x, y: p.point.y + refOffsetY)
                        refCtx.scaleBy(x: 1.0, y: -0.58)
                        let refResolved = refCtx.resolve(Text(verbatim: line.text).font(font).foregroundColor(input.palette.accentColor))
                        refCtx.draw(refResolved, at: .zero, anchor: .center)
                    }

                    // Per-grapheme highlight sweep on the active 3D plane
                    let widths = line.graphemes.map { FoliaTextMetrics.estimatedWidth(of: $0.text, fontSize: effectiveFS) }
                    let totalW = widths.reduce(0, +)
                    var cursorX = -totalW * 0.5
                    for (gIdx, g) in line.graphemes.enumerated() {
                        let gW = gIdx < widths.count ? widths[gIdx] : effectiveFS * 0.5
                        let midX = cursorX + gW * 0.5
                        cursorX += gW
                        let sung = input.playbackTime >= g.startTime - 0.04
                        let singing = input.playbackTime >= g.startTime - 0.04 && input.playbackTime <= max(g.endTime + 0.14, g.startTime + 0.18)
                        let color: Color = singing ? input.palette.accentColor : (sung ? input.palette.primaryTextColor : input.palette.secondaryTextColor.opacity(0.45))
                        let resolved = planeCtx.resolve(Text(verbatim: g.text).font(font).foregroundColor(color))
                        let gLift: CGFloat = (singing && !input.reduceMotion) ? CGFloat(effectiveFS * 0.14 + input.audio.beatPulse * 6.0) : 0
                        if singing && input.glowIntensity > 0.08 {
                            planeCtx.drawLayer { layer in
                                layer.addFilter(.shadow(color: input.palette.glowColor.opacity(min(0.88 * input.glowIntensity, 0.95)), radius: effectiveFS * 0.25))
                                layer.draw(resolved, at: CGPoint(x: midX, y: -gLift), anchor: .center)
                            }
                        }
                        planeCtx.draw(resolved, at: CGPoint(x: midX, y: -gLift), anchor: .center)
                    }
                } else {
                    let resolved = planeCtx.resolve(Text(verbatim: line.text).font(font).foregroundColor(input.palette.primaryTextColor))
                    planeCtx.draw(resolved, at: .zero, anchor: .center)
                }
            }
        }
    }
}
