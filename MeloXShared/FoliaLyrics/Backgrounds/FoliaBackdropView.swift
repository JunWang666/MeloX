import CoreGraphics
import SwiftUI

struct FoliaBackdropView: View {
    @Environment(\.displayScale) private var displayScale

    let style: FoliaBackgroundStyle
    let palette: FoliaThemePalette
    let coverImage: CGImage?
    let visualTime: TimeInterval
    let audio: FoliaAudioEnergy
    let showsGeometricParticles: Bool
    let songSeed: UInt64
    let reduceMotion: Bool
    var isReducedQuality = false
    var monetBackgroundFullOverlay = false
    var nomandEffect: FoliaNomandEffect = .flutedGlass
    var usesSoftwareRendering = false

    private var shaderMaxPixelEdge: CGFloat {
        isReducedQuality ? 240 : 360
    }

    private var nomandMaxPixelEdge: CGFloat {
        isReducedQuality ? 280 : 440
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                palette.backgroundColor

                baseLayer(in: size)
                    .transition(.opacity)

                if showsGeometricParticles && style == .fluidGeometric {
                    FoliaGeometricParticlesCanvas(
                        palette: palette,
                        visualTime: visualTime,
                        audio: audio,
                        songSeed: songSeed,
                        reduceMotion: reduceMotion
                    )
                    .allowsHitTesting(false)
                }

                // Light atmospheric edge veil keeps HUD and subtitles readable without muddying colors.
                if style != .pureDark && style != .sora {
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.14), location: 0),
                            .init(color: .clear, location: 0.20),
                            .init(color: .clear, location: 0.76),
                            .init(color: .black.opacity(0.24), location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.65), value: style)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func baseLayer(in size: CGSize) -> some View {
        switch style {
        case .latent:
            if usesSoftwareRendering {
                softwareMeshBackdropLayer(in: size, orbIntensity: 0.44)
            } else {
                latentShaderLayer(in: size)
            }
        case .fluidGeometric:
            if usesSoftwareRendering {
                softwareMeshBackdropLayer(in: size, orbIntensity: 0.56)
            } else {
                fluidShaderLayer(in: size)
            }
        case .softArtwork:
            if let coverImage {
                if usesSoftwareRendering {
                    softwareSoftArtworkLayer(image: coverImage, in: size)
                } else {
                    softArtworkLayer(image: coverImage, in: size)
                }
            } else if usesSoftwareRendering {
                softwareMeshBackdropLayer(in: size, orbIntensity: 0.44)
            } else {
                latentShaderLayer(in: size)
            }
        case .pureDark:
            pureDarkLayer(in: size)
        case .monet:
            monetBackdropLayer(in: size)
        case .nomand:
            if usesSoftwareRendering {
                softwareMeshBackdropLayer(in: size, orbIntensity: 0.48)
            } else {
                nomandBackdropLayer(in: size)
            }
        case .sora:
            FoliaSoraStarfieldCanvas(
                palette: palette,
                visualTime: visualTime,
                songSeed: songSeed,
                reduceMotion: reduceMotion
            )
        }
    }

    private func softwareMeshBackdropLayer(in size: CGSize, orbIntensity: Double) -> some View {
        let colors = palette.meshColors
        let t = reduceMotion ? 0 : visualTime
        let beat = reduceMotion ? 0 : audio.beatPulse
        let power = reduceMotion ? 0 : audio.power

        return Canvas { context, canvasSize in
            let w = Double(canvasSize.width)
            let h = Double(canvasSize.height)
            let maxDim = max(w, h, 1)

            context.fill(
                Path(CGRect(origin: .zero, size: canvasSize)),
                with: .color(palette.backgroundColor)
            )

            let orbCount = min(max(colors.count, 3), 4)
            for idx in 0..<orbCount {
                let rgb = idx < colors.count ? colors[idx] : palette.accent
                let seedPhase = Double(songSeed &+ UInt64(idx) &* 0x9E3779B9)
                    .truncatingRemainder(dividingBy: 6.283185307179586)
                let speed = 0.14 + Double(idx % 3) * 0.055
                let baseX = 0.22 + Double(idx % 3) * 0.28
                let baseY = idx < 3 ? 0.30 : 0.72
                let cx = (baseX + sin(t * speed + seedPhase) * 0.16) * w
                let cy = (baseY + cos(t * speed * 0.85 + seedPhase * 1.3) * 0.14) * h
                let radius = maxDim * (0.44 + Double(idx % 2) * 0.14 + beat * 0.05 + power * 0.04)
                let opacity = min(orbIntensity + beat * 0.08 + power * 0.05, 0.72)

                context.fill(
                    Path(ellipseIn: CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)),
                    with: .radialGradient(
                        Gradient(colors: [
                            Color(foliaRGB: rgb).opacity(opacity),
                            Color(foliaRGB: rgb).opacity(opacity * 0.28),
                            .clear,
                        ]),
                        center: CGPoint(x: cx, y: cy),
                        startRadius: 0,
                        endRadius: radius
                    )
                )
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func softwareSoftArtworkLayer(image: CGImage, in size: CGSize) -> some View {
        let driftX = reduceMotion ? 0 : sin(visualTime * 0.12) * 10
        let driftY = reduceMotion ? 0 : cos(visualTime * 0.09) * 8
        let zoom = 1.22 + (reduceMotion ? 0 : audio.beatPulse * 0.025 + sin(visualTime * 0.15) * 0.015)

        return ZStack {
            Image(decorative: image, scale: 1.0)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .scaleEffect(zoom)
                .offset(x: driftX, y: driftY)
                .saturation(1.22)
                .clipped()

            palette.backgroundColor.opacity(0.42)

            RadialGradient(
                colors: [
                    palette.accentColor.opacity(0.08 + (reduceMotion ? 0 : audio.beatPulse * 0.04)),
                    Color.black.opacity(0.28),
                ],
                center: .center,
                startRadius: min(size.width, size.height) * 0.16,
                endRadius: max(size.width, size.height) * 0.78
            )
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private func shaderSurfaceSize(for size: CGSize, maxEdge: CGFloat? = nil) -> CGSize {
        guard size.width > 0, size.height > 0 else { return CGSize(width: 1, height: 1) }
        let scale = max(displayScale, 1)
        let longest = max(size.width * scale, size.height * scale, 1)
        let limit = maxEdge ?? shaderMaxPixelEdge
        guard longest > limit else { return size }
        let factor = limit / longest
        return CGSize(
            width: max((size.width * factor).rounded(.up), 1),
            height: max((size.height * factor).rounded(.up), 1)
        )
    }

    private func latentShaderLayer(in size: CGSize) -> some View {
        let surface = shaderSurfaceSize(for: size)
        let m = palette.meshColors
        func arg(_ idx: Int) -> Shader.Argument {
            let rgb = idx < m.count ? m[idx] : palette.accent
            return .float4(Float(rgb.x), Float(rgb.y), Float(rgb.z), 1)
        }
        let shader = ShaderLibrary.foliaLatentBackdrop(
            .float2(surface),
            .float(Float(visualTime.truncatingRemainder(dividingBy: 3600))),
            .float(Float(audio.power)),
            .float(Float(audio.beatPulse)),
            arg(0), arg(1), arg(2), arg(3), arg(4), arg(5)
        )
        return Rectangle()
            .fill(palette.backgroundColor)
            .frame(width: surface.width, height: surface.height)
            .colorEffect(shader)
            .drawingGroup(opaque: true)
            .scaleEffect(
                x: (size.width / max(surface.width, 1)) * 1.02,
                y: (size.height / max(surface.height, 1)) * 1.02
            )
            .frame(width: size.width, height: size.height)
            .clipped()
    }

    private func fluidShaderLayer(in size: CGSize) -> some View {
        let surface = shaderSurfaceSize(for: size)
        let m = palette.meshColors
        func arg(_ idx: Int) -> Shader.Argument {
            let rgb = idx < m.count ? m[idx] : palette.accent
            return .float4(Float(rgb.x), Float(rgb.y), Float(rgb.z), 1)
        }
        let bg = palette.background
        let shader = ShaderLibrary.foliaFluidBackdrop(
            .float2(surface),
            .float(Float(visualTime.truncatingRemainder(dividingBy: 3600))),
            .float(Float(audio.power)),
            .float4(Float(bg.x), Float(bg.y), Float(bg.z), 1),
            arg(0), arg(1), arg(2), arg(5)
        )
        return Rectangle()
            .fill(palette.backgroundColor)
            .frame(width: surface.width, height: surface.height)
            .colorEffect(shader)
            .drawingGroup(opaque: true)
            .scaleEffect(
                x: (size.width / max(surface.width, 1)) * 1.02,
                y: (size.height / max(surface.height, 1)) * 1.02
            )
            .frame(width: size.width, height: size.height)
            .clipped()
    }

    private func softArtworkLayer(image: CGImage, in size: CGSize) -> some View {
        let surface = shaderSurfaceSize(for: size)
        let driftX = reduceMotion ? 0 : sin(visualTime * 0.12) * 14
        let driftY = reduceMotion ? 0 : cos(visualTime * 0.09) * 11
        let zoom = 1.24 + (reduceMotion ? 0 : audio.beatPulse * 0.03 + sin(visualTime * 0.15) * 0.02)

        return ZStack {
            ZStack {
                Image(decorative: image, scale: 1.0)
                    .resizable()
                    .scaledToFill()
                    .frame(width: surface.width, height: surface.height)
                    .clipped()

                Image(decorative: image, scale: 1.0)
                    .resizable()
                    .scaledToFill()
                    .frame(width: surface.width, height: surface.height)
                    .clipped()
                    .scaleEffect(1.18)
                    .offset(
                        x: reduceMotion ? 0 : -sin(visualTime * 0.08) * surface.width * 0.06,
                        y: reduceMotion ? 0 : -cos(visualTime * 0.07) * surface.height * 0.05
                    )
                    .opacity(0.28)
            }
            .frame(width: surface.width, height: surface.height)
            .clipped()
            .blur(radius: 4, opaque: true)
            .saturation(1.26 + audio.high * 0.12)
            .contrast(1.06)
            .drawingGroup(opaque: true)
            .scaleEffect(
                x: (size.width / max(surface.width, 1)) * zoom,
                y: (size.height / max(surface.height, 1)) * zoom
            )
            .offset(x: driftX, y: driftY)
            .frame(width: size.width, height: size.height)
            .clipped()

            palette.backgroundColor.opacity(0.36)

            RadialGradient(
                colors: [
                    palette.accentColor.opacity(0.08 + audio.beatPulse * 0.04),
                    Color.black.opacity(0.24),
                ],
                center: .center,
                startRadius: min(size.width, size.height) * 0.16,
                endRadius: max(size.width, size.height) * 0.78
            )
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private func pureDarkLayer(in size: CGSize) -> some View {
        let breath = reduceMotion ? 0.5 : (sin(visualTime * 0.52) * 0.5 + 0.5)
        let maxR = max(size.width, size.height) * 0.64
        return ZStack {
            Color(foliaRGB: palette.background * 0.38)
            RadialGradient(
                colors: [
                    palette.accentColor.opacity(0.075 + breath * 0.04 + audio.beatPulse * 0.05),
                    palette.glowColor.opacity(0.025 + audio.power * 0.02),
                    .clear,
                ],
                center: UnitPoint(x: 0.5, y: 0.48),
                startRadius: 0,
                endRadius: maxR
            )
            .blendMode(.plusLighter)
        }
    }

    private func monetBackdropLayer(in size: CGSize) -> some View {
        let driftX = reduceMotion ? 0 : sin(visualTime * 0.09) * 16
        let driftY = reduceMotion ? 0 : cos(visualTime * 0.07) * 10
        let zoom = 1.14 + (reduceMotion ? 0 : sin(visualTime * 0.11) * 0.03)
        let fallbackGradient = LinearGradient(
            colors: [
                palette.accentColor.opacity(0.24),
                palette.backgroundColor.opacity(0.96),
                palette.meshColors.first.map { Color(foliaRGB: $0).opacity(0.22) } ?? palette.glowColor.opacity(0.20),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        let readabilityGradient = LinearGradient(
            stops: [
                .init(color: palette.backgroundColor.opacity(0.18), location: 0.0),
                .init(color: palette.backgroundColor.opacity(0.32), location: 0.34),
                .init(color: palette.backgroundColor.opacity(0.66), location: 0.70),
                .init(color: palette.backgroundColor.opacity(0.84), location: 1.0),
            ],
            startPoint: .leading,
            endPoint: .trailing
        )

        return ZStack(alignment: .leading) {
            fallbackGradient

            if let coverImage {
                if monetBackgroundFullOverlay {
                    Image(decorative: coverImage, scale: 1.0)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .scaleEffect(zoom)
                        .offset(x: driftX, y: driftY)
                        .saturation(1.18 + audio.high * 0.08)
                        .clipped()
                } else {
                    let paneWidth = size.width * 0.64
                    Image(decorative: coverImage, scale: 1.0)
                        .resizable()
                        .scaledToFill()
                        .frame(width: paneWidth, height: size.height)
                        .scaleEffect(zoom)
                        .offset(x: driftX, y: driftY)
                        .saturation(1.16)
                        .opacity(0.46)
                        .clipped()
                        .mask {
                            LinearGradient(
                                stops: [
                                    .init(color: .white, location: 0.0),
                                    .init(color: .white.opacity(0.94), location: 0.48),
                                    .init(color: .white.opacity(0.46), location: 0.74),
                                    .init(color: .clear, location: 1.0),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        }

                    RadialGradient(
                        colors: [palette.accentColor.opacity(0.20), .clear],
                        center: UnitPoint(x: 0.18, y: 0.34),
                        startRadius: 0,
                        endRadius: max(size.width, size.height) * 0.42
                    )
                }
            }

            readabilityGradient
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private func nomandBackdropLayer(in size: CGSize) -> some View {
        let surface = shaderSurfaceSize(for: size, maxEdge: nomandMaxPixelEdge)
        let bg = palette.background
        let accent = palette.accent
        let primary = palette.primaryText
        let shader = ShaderLibrary.foliaNomandLayer(
            .float2(surface),
            .float(Float(visualTime.truncatingRemainder(dividingBy: 3600))),
            .float(nomandEffect.shaderIndex),
            .float(Float(audio.power)),
            .float4(Float(bg.x), Float(bg.y), Float(bg.z), 1),
            .float4(Float(accent.x), Float(accent.y), Float(accent.z), 1),
            .float4(Float(primary.x), Float(primary.y), Float(primary.z), 1)
        )

        return ZStack {
            Group {
                if let coverImage {
                    Image(decorative: coverImage, scale: 1.0)
                        .resizable()
                        .scaledToFill()
                        .frame(width: surface.width, height: surface.height)
                        .clipped()
                } else {
                    LinearGradient(
                        colors: [
                            Color(foliaRGB: palette.meshColors.first ?? palette.accent),
                            palette.backgroundColor,
                            Color(foliaRGB: palette.meshColors.count > 1 ? palette.meshColors[1] : palette.glow),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(width: surface.width, height: surface.height)
                }
            }
            .layerEffect(shader, maxSampleOffset: CGSize(width: 48, height: 48))
            .drawingGroup(opaque: true)
            .scaleEffect(
                x: (size.width / max(surface.width, 1)) * 1.02,
                y: (size.height / max(surface.height, 1)) * 1.02
            )
            .frame(width: size.width, height: size.height)
            .clipped()

            palette.backgroundColor.opacity(0.32)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }
}

/// Folia "Sora" (空) starfield backdrop: 150 slow-drifting twinkling stars over deep void.
private struct FoliaSoraStarfieldCanvas: View {
    let palette: FoliaThemePalette
    let visualTime: TimeInterval
    let songSeed: UInt64
    let reduceMotion: Bool

    @State private var cache = StarCache()

    private struct Star {
        let xPhase: Double
        let yBase: Double
        let speed: Double
        let sizeFactor: Double
        let twinkleFreq: Double
        let twinklePhase: Double
        let isAccent: Bool
    }

    private final class StarCache {
        var seed: UInt64?
        var stars: [Star] = []

        func ensureBuilt(for seed: UInt64) {
            guard self.seed != seed else { return }
            self.seed = seed
            stars = (0..<150).map { i in
                let s = FoliaDeterministicRandom.combine(seed ^ 0x517C_C1B7, UInt64(i &* 2654435761))
                let sizeRand = FoliaDeterministicRandom.unit(s ^ 0x22)
                return Star(
                    xPhase: FoliaDeterministicRandom.unit(s ^ 0x11),
                    yBase: 0.05 + FoliaDeterministicRandom.unit(s ^ 0x33) * 0.90,
                    speed: 0.008 + FoliaDeterministicRandom.unit(s ^ 0x44) * 0.024,
                    sizeFactor: 0.0014 + 0.0052 * pow(sizeRand, 3.6),
                    twinkleFreq: 1.0 + FoliaDeterministicRandom.unit(s ^ 0x55) * 2.5,
                    twinklePhase: FoliaDeterministicRandom.unit(s ^ 0x66) * .pi * 2,
                    isAccent: FoliaDeterministicRandom.unit(s ^ 0x77) > 0.90
                )
            }
        }
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 1, size.height > 1 else { return }
            cache.ensureBuilt(for: songSeed)

            let voidColor = Color(foliaRGB: SIMD3<Double>(0.008, 0.012, 0.024))
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(voidColor))

            let t = reduceMotion ? 0.0 : visualTime
            let margin = size.width * 0.05
            let spanW = size.width + margin * 2.0
            let baseColor = palette.primaryTextColor
            let accentColor = palette.accentColor

            for star in cache.stars {
                var fx = (star.xPhase + t * star.speed).truncatingRemainder(dividingBy: 1.0)
                if fx < 0 { fx += 1.0 }
                let x = fx * spanW - margin
                let wave = sin(t * 0.3 + star.yBase * 6.2831853) * (size.height * 0.01)
                let y = star.yBase * size.height + wave
                let radius = max(1.0, star.sizeFactor * size.height * 0.85)
                let blink = 0.30 + 0.70 * (sin(t * star.twinkleFreq + star.twinklePhase) * 0.5 + 0.5)
                let color = (star.isAccent ? accentColor : baseColor).opacity(blink * 0.88)

                let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: rect), with: .color(color))
            }
        }
    }
}

/// Deterministic floating geometric shapes and fine bokeh particles inspired by
/// folia-major's `GeometricBackground.tsx`, with cached particle descriptors and
/// batched bokeh paths to avoid per-frame hashing and draw-call overhead.
private struct FoliaGeometricParticlesCanvas: View {
    let palette: FoliaThemePalette
    let visualTime: TimeInterval
    let audio: FoliaAudioEnergy
    let songSeed: UInt64
    let reduceMotion: Bool

    @State private var cache = ParticleCache()

    private struct ShapeParticle {
        let kind: Int
        let baseX: Double
        let baseY: Double
        let speed: Double
        let phase: Double
        let baseSizeFactor: Double
        let baseRotation: Double
        let rotDirection: Double
        let baseAlpha: Double
        let filled: Bool
        let usesAccent: Bool
    }

    private struct MoteParticle {
        let baseX: Double
        let baseY: Double
        let speed: Double
        let phase: Double
        let twinkleFreq: Double
        let baseRadius: Double
        let usesAccent: Bool
    }

    private final class ParticleCache {
        var seed: UInt64?
        var shapes: [ShapeParticle] = []
        var motes: [MoteParticle] = []

        func ensureBuilt(for seed: UInt64) {
            guard self.seed != seed else { return }
            self.seed = seed

            shapes = (0..<14).map { i in
                let s = FoliaDeterministicRandom.combine(seed, UInt64(i &* 2654435761))
                let kind = i % 4
                return ShapeParticle(
                    kind: kind,
                    baseX: FoliaDeterministicRandom.unit(s ^ 0x11),
                    baseY: FoliaDeterministicRandom.unit(s ^ 0x22),
                    speed: 0.025 + FoliaDeterministicRandom.unit(s ^ 0x33) * 0.04,
                    phase: FoliaDeterministicRandom.unit(s ^ 0x44) * .pi * 2,
                    baseSizeFactor: 0.018 + FoliaDeterministicRandom.unit(s ^ 0x55) * 0.042,
                    baseRotation: FoliaDeterministicRandom.signed(s ^ 0x66) * .pi,
                    rotDirection: kind.isMultiple(of: 2) ? 0.08 : -0.07,
                    baseAlpha: 0.045 + FoliaDeterministicRandom.unit(s ^ 0x77) * 0.065,
                    filled: FoliaDeterministicRandom.unit(s ^ 0x88) > 0.68,
                    usesAccent: i % 3 == 0
                )
            }

            motes = (0..<20).map { i in
                let s = FoliaDeterministicRandom.combine(seed ^ 0x9E37_79B9, UInt64(i &* 1103515245))
                return MoteParticle(
                    baseX: FoliaDeterministicRandom.unit(s ^ 0xA1),
                    baseY: FoliaDeterministicRandom.unit(s ^ 0xB2),
                    speed: 0.008 + FoliaDeterministicRandom.unit(s ^ 0xC3) * 0.014,
                    phase: FoliaDeterministicRandom.unit(s ^ 0xD4) * .pi * 2,
                    twinkleFreq: 0.9 + FoliaDeterministicRandom.unit(s ^ 0xE5) * 1.4,
                    baseRadius: 1.1 + FoliaDeterministicRandom.unit(s ^ 0xF6) * 2.4,
                    usesAccent: i % 4 == 0
                )
            }
        }
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 1, size.height > 1 else { return }
            cache.ensureBuilt(for: songSeed)

            let t = reduceMotion ? 0.0 : visualTime
            let minSide = min(size.width, size.height)
            let crispWhite = Color.white
            let accent = palette.accentColor

            for p in cache.shapes {
                let driftX = sin(t * p.speed * 2.1 + p.phase) * 0.045
                let driftY = cos(t * p.speed * 1.7 + p.phase * 1.3) * 0.055
                let x = (p.baseX + driftX) * size.width
                let y = (p.baseY + driftY) * size.height

                let bandBoost: Double = switch p.kind {
                case 0: audio.bass
                case 1: audio.mid
                case 2: audio.power
                default: audio.high
                }
                let scaledSize = p.baseSizeFactor * minSide * (0.94 + bandBoost * 0.24)
                let rot = p.baseRotation + t * p.rotDirection
                let alpha = (p.baseAlpha + bandBoost * 0.03) * (p.usesAccent ? 1.0 : 0.72)
                let color = (p.usesAccent ? accent : crispWhite).opacity(alpha)

                var shapeCtx = context
                shapeCtx.translateBy(x: x, y: y)
                shapeCtx.rotate(by: .radians(rot))

                let path: Path = switch p.kind {
                case 0:
                    Path(ellipseIn: CGRect(x: -scaledSize * 0.5, y: -scaledSize * 0.5, width: scaledSize, height: scaledSize))
                case 1:
                    Path(CGRect(x: -scaledSize * 0.5, y: -scaledSize * 0.5, width: scaledSize, height: scaledSize))
                case 2:
                    trianglePath(radius: scaledSize * 0.56)
                default:
                    crossPath(radius: scaledSize * 0.45)
                }

                if p.filled && p.kind != 3 {
                    shapeCtx.fill(path, with: .color(color))
                } else {
                    shapeCtx.stroke(path, with: .color(color), lineWidth: p.kind == 3 ? 1.4 : 1.0)
                }
            }

            // Batch bokeh motes into just 2 fill calls (accent + white).
            var accentMotes = Path()
            var whiteMotes = Path()
            let radiusBoost = audio.high * 0.7
            let alphaBoost = 0.85 + audio.power * 0.35

            for m in cache.motes {
                let px = (m.baseX + sin(t * 0.18 + m.phase) * 0.02) * size.width
                var py = (m.baseY - t * m.speed).truncatingRemainder(dividingBy: 1.0)
                if py < 0 { py += 1.0 }
                py *= size.height

                let radius = m.baseRadius + radiusBoost
                let rect = CGRect(x: px - radius, y: py - radius, width: radius * 2, height: radius * 2)
                if m.usesAccent {
                    accentMotes.addEllipse(in: rect)
                } else {
                    whiteMotes.addEllipse(in: rect)
                }
            }

            let shimmer = 0.18 * (0.75 + sin(t * 1.2) * 0.25) * alphaBoost
            if !accentMotes.isEmpty {
                context.fill(accentMotes, with: .color(accent.opacity(shimmer)))
            }
            if !whiteMotes.isEmpty {
                context.fill(whiteMotes, with: .color(Color.white.opacity(shimmer * 0.9)))
            }
        }
    }

    private func trianglePath(radius: CGFloat) -> Path {
        var path = Path()
        for k in 0..<3 {
            let angle = Double(k) * (2 * .pi / 3) - .pi / 2
            let point = CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
            if k == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }

    private func crossPath(radius: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: -radius, y: 0))
        path.addLine(to: CGPoint(x: radius, y: 0))
        path.move(to: CGPoint(x: 0, y: -radius))
        path.addLine(to: CGPoint(x: 0, y: radius))
        return path
    }
}
