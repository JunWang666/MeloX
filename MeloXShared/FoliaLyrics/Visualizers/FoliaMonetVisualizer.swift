import SwiftUI

/// 莫奈 (Monet): Editorial poster layout with a scrolling 5-line lyric rail on one side,
/// crisp album artwork portrait on the other, subtle floating motifs, and a bottom spectrum rail.
struct FoliaMonetVisualizer: View {
    let input: FoliaVisualizerInput

    @State private var decorCache = DecorCache()

    private struct DecorParticle {
        let x: Double
        let y: Double
        let size: CGFloat
        let baseRotation: Double
        let speed: Double
        let phase: Double
        let opacity: Double
        let reverse: Bool
        let kind: Int
    }

    private final class DecorCache {
        var seed: UInt64?
        var particles: [DecorParticle] = []

        func ensureBuilt(for seed: UInt64) {
            guard self.seed != seed else { return }
            self.seed = seed
            particles = (0..<10).compactMap { i in
                let s = FoliaDeterministicRandom.combine(seed ^ 0xA24B_1E7D, UInt64(i &* 37 + 11))
                guard FoliaDeterministicRandom.unit(s ^ 0x01) > 0.18 else { return nil }
                return DecorParticle(
                    x: 0.08 + FoliaDeterministicRandom.unit(s ^ 0x02) * 0.84,
                    y: 0.06 + FoliaDeterministicRandom.unit(s ^ 0x03) * 0.86,
                    size: CGFloat(30 + FoliaDeterministicRandom.unit(s ^ 0x04) * 32),
                    baseRotation: FoliaDeterministicRandom.unit(s ^ 0x05) * .pi * 2,
                    speed: 0.09 + FoliaDeterministicRandom.unit(s ^ 0x06) * 0.12,
                    phase: FoliaDeterministicRandom.unit(s ^ 0x07) * .pi * 2,
                    opacity: 0.055 + FoliaDeterministicRandom.unit(s ^ 0x08) * 0.085,
                    reverse: i.isMultiple(of: 2),
                    kind: i % 4
                )
            }
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let showPortrait = size.width >= 540
            let mirrored = input.monetMirrorsLayout
            let isChaotic = input.intensity == .chaotic && !input.reduceMotion
            let fontScale = CGFloat(input.fontScale)
            let activeIndex = input.runtime.activeIndex ?? input.runtime.recentCompletedLine?.index ?? 0
            let floatY = isChaotic ? sin(input.visualTime * 0.72) * 14 : 0
            let floatX = isChaotic ? cos(input.visualTime * 0.56) * 7 : 0
            let floatRot = isChaotic ? sin(input.visualTime * 0.48) * 1.1 : 0

            ZStack {
                floatingDecorCanvas
                    .allowsHitTesting(false)

                HStack(spacing: showPortrait ? 32 : 0) {
                    if mirrored && showPortrait {
                        portraitColumn(size: size, floatX: -floatX, floatY: floatY, floatRot: -floatRot)
                    }

                    textColumn(
                        size: size,
                        activeIndex: activeIndex,
                        mirrored: mirrored,
                        fontScale: fontScale
                    )
                    .frame(maxWidth: .infinity, alignment: mirrored ? .trailing : .leading)

                    if !mirrored && showPortrait {
                        portraitColumn(size: size, floatX: floatX, floatY: floatY, floatRot: floatRot)
                    }
                }
                .padding(.horizontal, max(24, min(size.width * 0.055, 68)))
                .padding(.top, 56)
                .padding(.bottom, 58)
                .frame(maxWidth: 1460)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Bottom audio spectrum overlay (mirrored side matches text column)
                VStack {
                    Spacer(minLength: 0)
                    HStack {
                        if mirrored { Spacer(minLength: 0) }
                        spectrumCanvas
                            .frame(width: min(440, size.width * 0.54), height: 40)
                        if !mirrored { Spacer(minLength: 0) }
                    }
                    .padding(.horizontal, max(20, min(size.width * 0.045, 56)))
                    .padding(.bottom, 6)
                }
                .allowsHitTesting(false)
            }
            .frame(width: size.width, height: size.height)
        }
    }

    private func textColumn(
        size: CGSize,
        activeIndex: Int,
        mirrored: Bool,
        fontScale: CGFloat
    ) -> some View {
        let titleSize = min(max(size.width * 0.032, 22), 40)
        let artistSize = min(max(size.width * 0.017, 14), 22)
        let activeLyricSize = min(max(size.width * 0.024, 20), 34) * fontScale
        let inactiveLyricSize = min(max(size.width * 0.016, 15), 22) * fontScale
        let translationSize = min(max(size.width * 0.0125, 12.5), 17) * fontScale
        let align: HorizontalAlignment = mirrored ? .trailing : .leading
        let textAlign: TextAlignment = mirrored ? .trailing : .leading

        return VStack(alignment: align, spacing: 0) {
            // Artist + vertical hairline rule
            VStack(alignment: align, spacing: 8) {
                Text(verbatim: input.document.artistName.isEmpty ? "Monet" : input.document.artistName)
                    .font(FoliaTypography.font(size: artistSize, weight: .regular, serif: input.prefersSerif, italic: true))
                    .foregroundStyle(input.palette.primaryTextColor.opacity(0.92))
                    .lineLimit(1)

                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [input.palette.primaryTextColor.opacity(0.68), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 1, height: 40)
            }
            .padding(.bottom, 10)

            // Song title
            Text(verbatim: input.document.songTitle.isEmpty ? "Monet" : input.document.songTitle)
                .font(FoliaTypography.font(size: titleSize, weight: .semibold, serif: input.prefersSerif))
                .foregroundStyle(input.palette.primaryTextColor)
                .multilineTextAlignment(textAlign)
                .lineLimit(2)
                .shadow(color: input.palette.backgroundColor.opacity(0.35), radius: 14, y: 8)
                .padding(.bottom, 22)

            // 5-line scrolling lyric rail (-2 ... +2)
            VStack(alignment: align, spacing: 14) {
                ForEach(-2...2, id: \.self) { offset in
                    let idx = activeIndex + offset
                    if idx >= 0 && idx < input.document.lines.count {
                        let line = input.document.lines[idx]
                        let isActive = offset == 0
                        let distance = abs(offset)
                        let opacity = isActive ? 1.0 : (distance == 1 ? 0.42 : 0.18)

                        lyricRailRow(
                            line: line,
                            isActive: isActive,
                            activeSize: activeLyricSize,
                            inactiveSize: inactiveLyricSize,
                            translationSize: translationSize,
                            align: align,
                            textAlign: textAlign,
                            opacity: opacity
                        )
                        .allowsHitTesting(true)
                        .onTapGesture {
                            input.onSeek(line.startTime)
                        }
                    } else {
                        Color.clear.frame(height: inactiveLyricSize * 1.25)
                    }
                }
            }
        }
    }

    private func lyricRailRow(
        line: FoliaLine,
        isActive: Bool,
        activeSize: CGFloat,
        inactiveSize: CGFloat,
        translationSize: CGFloat,
        align: HorizontalAlignment,
        textAlign: TextAlignment,
        opacity: Double
    ) -> some View {
        let progress = isActive
            ? FoliaDeterministicRandom.clamped((input.playbackTime - line.startTime) / line.duration, to: 0...1)
            : 0.0
        let font = FoliaTypography.font(
            size: isActive ? activeSize : inactiveSize,
            weight: isActive ? .bold : .medium,
            serif: input.prefersSerif
        )

        return VStack(alignment: align, spacing: 4) {
            if isActive && !line.text.isEmpty {
                ZStack(alignment: align == .trailing ? .trailing : .leading) {
                    Text(verbatim: line.text)
                        .font(font)
                        .foregroundStyle(input.palette.primaryTextColor.opacity(0.46))
                        .multilineTextAlignment(textAlign)

                    Text(verbatim: line.text)
                        .font(font)
                        .foregroundStyle(input.palette.primaryTextColor)
                        .multilineTextAlignment(textAlign)
                        .shadow(color: input.palette.accentColor.opacity(0.42 * input.glowIntensity), radius: 12)
                        .mask(alignment: align == .trailing ? .trailing : .leading) {
                            GeometryReader { geo in
                                Rectangle()
                                    .frame(width: geo.size.width * CGFloat(max(0.02, progress)))
                            }
                        }
                }
            } else {
                Text(verbatim: line.text)
                    .font(font)
                    .foregroundStyle(input.palette.primaryTextColor.opacity(opacity))
                    .multilineTextAlignment(textAlign)
                    .lineLimit(1)
            }

            if isActive, let sub = line.translation ?? line.romanization, !sub.isEmpty {
                Text(verbatim: sub)
                    .font(FoliaTypography.font(size: translationSize, weight: .regular, serif: input.prefersSerif, italic: true))
                    .foregroundStyle(input.palette.secondaryTextColor.opacity(0.78))
                    .multilineTextAlignment(textAlign)
                    .lineLimit(2)
            }
        }
        .scaleEffect(isActive ? 1.0 : 0.96, anchor: align == .trailing ? .trailing : .leading)
        .animation(input.reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.84), value: isActive)
    }

    private func portraitColumn(
        size: CGSize,
        floatX: Double,
        floatY: Double,
        floatRot: Double
    ) -> some View {
        let maxW = min(max(size.width * 0.27, 210), 370)
        let isSquare = input.monetUsesSquarePortrait
        let frameWidth = isSquare ? maxW * 1.12 : maxW
        let frameHeight = isSquare ? frameWidth : maxW / 0.74

        return Group {
            if isSquare {
                FoliaCrispArtworkView(
                    artworkURL: input.artworkURL,
                    accentColor: input.palette.accentColor,
                    cornerRadius: 28
                )
                .frame(width: frameWidth, height: frameHeight)
                .shadow(color: input.palette.backgroundColor.opacity(0.45), radius: 36, y: 20)
                .shadow(color: input.palette.accentColor.opacity(0.24), radius: 22, y: 12)
            } else {
                FoliaCrispArtworkView(
                    artworkURL: input.artworkURL,
                    accentColor: input.palette.accentColor,
                    cornerRadius: 26
                )
                .frame(width: frameWidth, height: frameHeight)
                .padding(6)
                .background(
                    RoundedRectangle(cornerRadius: 32, style: .continuous)
                        .fill(input.palette.backgroundColor.opacity(0.18))
                        .overlay {
                            RoundedRectangle(cornerRadius: 32, style: .continuous)
                                .stroke(input.palette.primaryTextColor.opacity(0.14), lineWidth: 1)
                        }
                )
                .shadow(color: input.palette.backgroundColor.opacity(0.38), radius: 32, y: 18)
            }
        }
        .offset(x: floatX, y: floatY)
        .rotationEffect(.degrees(floatRot))
    }

    private var floatingDecorCanvas: some View {
        Canvas { context, size in
            guard size.width > 10, size.height > 10 else { return }
            decorCache.ensureBuilt(for: input.document.seed)
            let t = input.reduceMotion ? 0.0 : input.visualTime
            let color = input.palette.secondaryTextColor

            for p in decorCache.particles {
                let dir: Double = p.reverse ? 1.0 : -1.0
                let dx = sin(t * p.speed + p.phase) * 24 * dir
                let dy = cos(t * p.speed * 0.8 + p.phase * 1.3) * 32 * -dir
                let x = p.x * size.width + dx
                let y = p.y * size.height + dy
                let rot = p.baseRotation + sin(t * p.speed * 0.7 + p.phase) * 0.9 * dir
                let alpha = p.opacity * (0.75 + sin(t * p.speed * 1.4 + p.phase) * 0.25)

                var ctx = context
                ctx.translateBy(x: x, y: y)
                ctx.rotate(by: .radians(rot))
                let r = p.size * 0.45
                var path = Path()
                switch p.kind {
                case 0:
                    // 4-point sparkle star
                    path.move(to: CGPoint(x: 0, y: -r))
                    path.addQuadCurve(to: CGPoint(x: r, y: 0), control: .zero)
                    path.addQuadCurve(to: CGPoint(x: 0, y: r), control: .zero)
                    path.addQuadCurve(to: CGPoint(x: -r, y: 0), control: .zero)
                    path.addQuadCurve(to: CGPoint(x: 0, y: -r), control: .zero)
                case 1:
                    // Delicate leaf / petal outline
                    path.move(to: CGPoint(x: 0, y: -r))
                    path.addCurve(to: CGPoint(x: 0, y: r), control1: CGPoint(x: r * 0.9, y: -r * 0.3), control2: CGPoint(x: r * 0.7, y: r * 0.6))
                    path.addCurve(to: CGPoint(x: 0, y: -r), control1: CGPoint(x: -r * 0.7, y: r * 0.6), control2: CGPoint(x: -r * 0.9, y: -r * 0.3))
                case 2:
                    // Minimal orbital ring
                    path.addEllipse(in: CGRect(x: -r * 0.85, y: -r * 0.85, width: r * 1.7, height: r * 1.7))
                default:
                    // Hairline cross-diamond
                    path.move(to: CGPoint(x: -r, y: 0))
                    path.addLine(to: CGPoint(x: r, y: 0))
                    path.move(to: CGPoint(x: 0, y: -r))
                    path.addLine(to: CGPoint(x: 0, y: r))
                }
                ctx.stroke(path, with: .color(color.opacity(alpha)), lineWidth: 1.0)
            }
        }
    }

    private var spectrumCanvas: some View {
        Canvas { context, size in
            guard size.width > 10, size.height > 4 else { return }
            let barCount = 72
            let t = input.reduceMotion ? 0.0 : input.visualTime
            let audio = input.audio
            let primary = input.palette.primaryTextColor

            func sample(_ u: Double) -> Double {
                let envelope = sin(u * .pi)
                let band: Double
                if u < 0.33 {
                    band = audio.bass * (1.0 - u) + audio.mid * u
                } else if u < 0.66 {
                    band = audio.mid
                } else {
                    band = audio.mid * (1.0 - u) + audio.high * u
                }
                let ripple = sin(u * 24.0 + t * 4.2) * 0.14 + cos(u * 50.0 - t * 2.9) * 0.08
                let raw = input.isPlaying ? (0.08 + band * 0.78 + abs(ripple) * 0.24) : (0.12 + abs(sin(u * 18.0)) * 0.28)
                return min(max(raw * envelope, 0.02), 1.0)
            }

            if input.monetUsesLineSpectrum {
                var points: [CGPoint] = []
                points.reserveCapacity(barCount)
                for i in 0..<barCount {
                    let u = Double(i) / Double(barCount - 1)
                    let x = u * size.width
                    let y = size.height - sample(u) * size.height * 0.88
                    points.append(CGPoint(x: x, y: y))
                }
                var linePath = Path()
                linePath.move(to: points[0])
                for i in 0..<(points.count - 1) {
                    let mid = CGPoint(x: (points[i].x + points[i + 1].x) * 0.5, y: (points[i].y + points[i + 1].y) * 0.5)
                    linePath.addQuadCurve(to: mid, control: points[i])
                }
                linePath.addLine(to: points[points.count - 1])

                var fillPath = linePath
                fillPath.addLine(to: CGPoint(x: size.width, y: size.height))
                fillPath.addLine(to: CGPoint(x: 0, y: size.height))
                fillPath.closeSubpath()

                context.fill(
                    fillPath,
                    with: .linearGradient(
                        Gradient(colors: [primary.opacity(0.26), .clear]),
                        startPoint: CGPoint(x: 0, y: 0),
                        endPoint: CGPoint(x: 0, y: size.height)
                    )
                )
                context.stroke(linePath, with: .color(primary.opacity(0.92)), lineWidth: 1.8)
            } else {
                let gap = size.width / CGFloat(barCount)
                let barW = max(1.4, gap * 0.36)
                var bars = Path()
                for i in 0..<barCount {
                    let u = Double(i) / Double(barCount - 1)
                    let h = max(1.5, CGFloat(sample(u)) * size.height * 0.86)
                    let x = CGFloat(i) * gap + gap * 0.14
                    bars.addRoundedRect(in: CGRect(x: x, y: size.height - h, width: barW, height: h), cornerSize: CGSize(width: barW * 0.5, height: barW * 0.5))
                }
                context.fill(bars, with: .color(primary.opacity(0.88)))
            }
        }
    }
}
