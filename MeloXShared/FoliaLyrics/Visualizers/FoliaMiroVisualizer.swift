import SwiftUI

/// 米偌 (Miro): Editorial fine-paper print mode with 36 flowing contour waves,
/// sweeping nocturnal spotlight gradient, tracked page chrome, and progressive ink reveal.
struct FoliaMiroVisualizer: View {
    let input: FoliaVisualizerInput

    var body: some View {
        Canvas { context, size in
            guard size.width > 10, size.height > 10 else { return }
            let t = input.reduceMotion ? 74.0 : input.visualTime
            let power = input.reduceMotion ? 0.0 : input.audio.power

            // 1. Nocturnal teal-indigo paper gradient tinted lightly toward song accent.
            let centerRGB = FoliaTypography.mixRGB(SIMD3(0.129, 0.282, 0.353), input.palette.accent, t: 0.22)
            let edgeRGB = FoliaTypography.mixRGB(SIMD3(0.027, 0.059, 0.125), input.palette.background, t: 0.30)
            let lightCenter = CGPoint(x: size.width * (0.5 + 0.275 * cos(0.4 * t)), y: size.height * 0.42)
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .radialGradient(
                    Gradient(colors: [Color(foliaRGB: centerRGB), Color(foliaRGB: edgeRGB)]),
                    center: lightCenter,
                    startRadius: 8,
                    endRadius: max(size.width, size.height) * 0.72
                )
            )

            // 2. 36 flowing silk contour lines batched into a single stroke pass.
            let w = Double(size.width)
            let h = Double(size.height)
            let step = max(10.0, w / 160.0)
            var contours = Path()
            for k in 0..<36 {
                let kd = Double(k)
                var first = true
                var x = -10.0
                while x <= w + 20.0 {
                    let y = h * 0.683
                        + h * 0.139 * sin(x / (w * 0.224) + t * 0.74 + kd * 0.032)
                        + h * 0.055 * sin(x / (w * 0.123) - t * 0.87 + kd * 0.045)
                        + kd * (h * 0.0044)
                        + power * (h * 0.044) * cos(x / (w * 0.125) + t)
                    if first {
                        contours.move(to: CGPoint(x: x, y: y))
                        first = false
                    } else {
                        contours.addLine(to: CGPoint(x: x, y: y))
                    }
                    x += step
                }
            }
            context.stroke(
                contours,
                with: .color(Color(red: 0.60, green: 0.90, blue: 1.0, opacity: 0.19)),
                lineWidth: 1.0
            )

            // 3. Editorial page frame chrome
            let inkColor = Color(red: 1.0, green: 0.976, blue: 0.922)
            let goldColor = Color(red: 1.0, green: 0.855, blue: 0.596)
            let margin = size.width * 0.054
            let small = min(size.width / 85, size.height / 46)

            let brandText = context.resolve(
                Text(verbatim: "FOLIA   /   MIRO")
                    .font(.system(size: max(small, 9), weight: .medium))
                    .foregroundColor(inkColor.opacity(0.88))
            )
            context.draw(brandText, at: CGPoint(x: margin, y: size.height * 0.076), anchor: .leading)

            if !input.document.songTitle.isEmpty {
                let titleText = context.resolve(
                    Text(verbatim: input.document.songTitle)
                        .font(.system(size: max(small, 9), weight: .medium))
                        .foregroundColor(inkColor.opacity(0.88))
                )
                context.draw(titleText, at: CGPoint(x: size.width - margin, y: size.height * 0.076), anchor: .trailing)
            }

            context.fill(
                Path(CGRect(x: margin, y: size.height * 0.122, width: max(1, size.width - margin * 2), height: 1)),
                with: .color(inkColor.opacity(0.20))
            )

            let activeLine = input.runtime.activeLine ?? input.runtime.recentCompletedLine
            let displayIdx = (activeLine?.index ?? 0) + 1
            let numText = context.resolve(
                Text(verbatim: String(format: "%02d", max(0, displayIdx)))
                    .font(.system(size: max(small * 1.3, 12), weight: .regular, design: .serif).italic())
                    .foregroundColor(inkColor.opacity(0.90))
            )
            context.draw(numText, at: CGPoint(x: margin, y: size.height * 0.92), anchor: .leading)

            context.fill(
                Path(CGRect(x: margin + small * 4, y: size.height * 0.92, width: small * 4, height: 1)),
                with: .color(inkColor.opacity(0.75))
            )

            if !input.document.artistName.isEmpty {
                let artistText = context.resolve(
                    Text(verbatim: input.document.artistName)
                        .font(.system(size: max(small * 1.15, 10), weight: .regular))
                        .foregroundColor(inkColor.opacity(0.85))
                )
                context.draw(artistText, at: CGPoint(x: margin + small * 10, y: size.height * 0.92), anchor: .leading)
            }

            // 4. Centered active lyric with gentle zoom and progressive left-to-right ink reveal.
            guard let line = activeLine, !line.text.isEmpty else { return }
            let elapsed = max(0, input.playbackTime - line.startTime)
            let zoom: CGFloat = input.reduceMotion ? 1.0 : CGFloat(0.94 + 0.10 * min(1.0, elapsed / line.duration))
            let hasSub = (line.translation ?? line.romanization)?.isEmpty == false
            let centerY = size.height * (hasSub ? 0.475 : 0.50)

            let rawUnitW = FoliaTextMetrics.estimatedWidth(of: line.text, fontSize: 100) / 100.0
            let maxFitPx = (size.width * 0.84) / max(1.0, rawUnitW)
            let fontPx = min(size.height * 0.22, size.height * 0.132 * CGFloat(input.fontScale), maxFitPx)
            let font = Font.system(size: max(fontPx, 18), weight: .regular, design: .serif)

            var lyCtx = context
            lyCtx.translateBy(x: size.width * 0.5, y: centerY)
            lyCtx.scaleBy(x: zoom, y: zoom)

            let totalW = FoliaTextMetrics.estimatedWidth(of: line.text, fontSize: fontPx)
            var cursorX = -totalW * 0.5

            for g in line.graphemes {
                let gw = FoliaTextMetrics.estimatedWidth(of: g.text, fontSize: fontPx)
                if input.playbackTime >= g.startTime {
                    let gDur = max(0.08, g.endTime - g.startTime)
                    let gp = FoliaDeterministicRandom.clamped((input.playbackTime - g.startTime) / min(gDur, 0.28), to: 0...1)
                    let eased = FoliaDeterministicRandom.easeOutCubic(gp)
                    let resolved = lyCtx.resolve(Text(verbatim: g.text).font(font).foregroundColor(inkColor))
                    var gCtx = lyCtx
                    gCtx.opacity = eased
                    if gp < 0.99 && !input.reduceMotion {
                        gCtx.clip(to: Path(CGRect(x: cursorX - 2, y: -fontPx * 0.8, width: (gw + 4) * CGFloat(eased), height: fontPx * 1.6)))
                    }
                    gCtx.draw(resolved, at: CGPoint(x: cursorX, y: 0), anchor: .leading)
                    if gp > 0.05 && gp < 0.95 && !input.reduceMotion {
                        let tipX = cursorX + gw * CGFloat(eased)
                        gCtx.fill(
                            Path(ellipseIn: CGRect(x: tipX - 3, y: -3, width: 6, height: 6)),
                            with: .color(goldColor.opacity(0.65 * (1.0 - gp)))
                        )
                    }
                }
                cursorX += gw
            }

            if let sub = line.translation ?? line.romanization, !sub.isEmpty {
                let subSize = min(size.height * 0.068, max(small * 1.85, 14) * CGFloat(input.fontScale))
                var subCtx = lyCtx
                subCtx.opacity = min(1.0, elapsed * 5.0)
                let resolvedSub = subCtx.resolve(
                    Text(verbatim: sub)
                        .font(.system(size: subSize, weight: .regular, design: .serif).italic())
                        .foregroundColor(goldColor)
                )
                subCtx.draw(resolvedSub, at: CGPoint(x: 0, y: max(fontPx * 0.86, size.height * 0.145)), anchor: .center)
            }
        }
    }
}
