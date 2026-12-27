import CoreGraphics
import Foundation
import SwiftUI

nonisolated struct FoliaThemePalette: Equatable, Sendable {
    let background: SIMD3<Double>
    let primaryText: SIMD3<Double>
    let secondaryText: SIMD3<Double>
    let accent: SIMD3<Double>
    let glow: SIMD3<Double>
    /// Always 6 colors for Latent / Fluid backdrops.
    let meshColors: [SIMD3<Double>]
    /// Always 3 harmonious vivid highlight colors for keyword / word-level accents.
    let keywordPalette: [SIMD3<Double>]

    static let fallback = FoliaThemePalette(
        background: SIMD3<Double>(0.042, 0.048, 0.078),
        primaryText: SIMD3<Double>(0.96, 0.965, 0.99),
        secondaryText: SIMD3<Double>(0.78, 0.81, 0.90),
        accent: SIMD3<Double>(0.54, 0.72, 1.0),
        glow: SIMD3<Double>(0.42, 0.62, 0.98),
        meshColors: [
            SIMD3<Double>(0.17, 0.34, 0.72),   // [0] Primary Bloom
            SIMD3<Double>(0.34, 0.22, 0.64),   // [1] Secondary Bloom
            SIMD3<Double>(0.24, 0.54, 0.78),   // [2] Airy Highlight Veil
            SIMD3<Double>(0.045, 0.062, 0.125), // [3] Deep Velvet Base 1
            SIMD3<Double>(0.085, 0.065, 0.165), // [4] Deep Velvet Base 2
            SIMD3<Double>(0.36, 0.52, 0.88),   // [5] Luminous Ribbon Accent
        ],
        keywordPalette: [
            SIMD3<Double>(0.56, 0.74, 1.0),
            SIMD3<Double>(0.76, 0.62, 1.0),
            SIMD3<Double>(0.48, 0.86, 0.94),
        ]
    )

    var backgroundColor: Color { Color(foliaRGB: background) }
    var primaryTextColor: Color { Color(foliaRGB: primaryText) }
    var secondaryTextColor: Color { Color(foliaRGB: secondaryText) }
    var accentColor: Color { Color(foliaRGB: accent) }
    var glowColor: Color { Color(foliaRGB: glow) }

    func keywordColor(at index: Int) -> Color {
        guard !keywordPalette.isEmpty else { return accentColor }
        return Color(foliaRGB: keywordPalette[abs(index) % keywordPalette.count])
    }

    func keywordRGB(at index: Int) -> SIMD3<Double> {
        guard !keywordPalette.isEmpty else { return accent }
        return keywordPalette[abs(index) % keywordPalette.count]
    }

    static func lerp(_ lhs: FoliaThemePalette, _ rhs: FoliaThemePalette, t: Double) -> FoliaThemePalette {
        let u = FoliaDeterministicRandom.clamped(t, to: 0...1)
        func mix(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> {
            a + (b - a) * u
        }
        let meshCount = 6
        let mesh = (0..<meshCount).map { i in
            let a = i < lhs.meshColors.count ? lhs.meshColors[i] : lhs.accent
            let b = i < rhs.meshColors.count ? rhs.meshColors[i] : rhs.accent
            return mix(a, b)
        }
        let keyCount = 3
        let keywords = (0..<keyCount).map { i in
            let a = i < lhs.keywordPalette.count ? lhs.keywordPalette[i] : lhs.accent
            let b = i < rhs.keywordPalette.count ? rhs.keywordPalette[i] : rhs.accent
            return mix(a, b)
        }
        return FoliaThemePalette(
            background: mix(lhs.background, rhs.background),
            primaryText: mix(lhs.primaryText, rhs.primaryText),
            secondaryText: mix(lhs.secondaryText, rhs.secondaryText),
            accent: mix(lhs.accent, rhs.accent),
            glow: mix(lhs.glow, rhs.glow),
            meshColors: mesh,
            keywordPalette: keywords
        )
    }

    static func extract(from assets: ArtworkDetailAssets) -> FoliaThemePalette {
        var candidates: [SIMD3<Double>] = []
        if let cgImage = assets.blurredBackdropImage {
            candidates.append(contentsOf: extractMedianCutColors(from: cgImage, count: 6))
        }
        candidates.append(contentsOf: assets.flowingLightPalette.displayColorsRGB)
        candidates.append(assets.palette.accentRGB)

        guard !candidates.isEmpty else { return .fallback }

        let oklchCandidates = candidates.map { FoliaOKLab.srgbToOklch($0) }

        func isMuddyZone(_ c: FoliaOKLCH) -> Bool {
            c.h >= 42.0 && c.h <= 118.0 && c.C < 0.11
        }

        func anchorScore(_ c: FoliaOKLCH) -> Double {
            let chromaFactor = 0.08 + 0.92 * smoothstep(0.025, 0.14, c.C)
            let lightnessFactor: Double
            if c.L < 0.18 {
                lightnessFactor = 0.25 + 0.75 * smoothstep(0.04, 0.18, c.L)
            } else if c.L > 0.84 {
                lightnessFactor = 0.35 + 0.65 * smoothstep(0.98, 0.84, c.L)
            } else {
                lightnessFactor = 1.0
            }
            let mudPenalty = isMuddyZone(c) ? 0.30 : 1.0
            return chromaFactor * lightnessFactor * mudPenalty
        }

        let anchor = oklchCandidates.max { anchorScore($0) < anchorScore($1) } ?? oklchCandidates[0]
        let bestCleanChroma = oklchCandidates
            .filter { !isMuddyZone($0) }
            .map(\.C)
            .max() ?? 0
        let maxOverallChroma = oklchCandidates.map(\.C).max() ?? 0

        let isNeutralEditorial = bestCleanChroma < 0.048
            && (maxOverallChroma < 0.068 || (anchor.h >= 42.0 && anchor.h <= 118.0 && anchor.C < 0.095))

        let background: SIMD3<Double>
        let meshColors: [SIMD3<Double>]
        let accent: SIMD3<Double>
        let glow: SIMD3<Double>
        let keywordPalette: [SIMD3<Double>]

        if isNeutralEditorial {
            let isCool = anchor.h >= 165.0 && anchor.h <= 320.0
            let h0: Double = isCool ? 246.0 : 248.0
            let h1: Double = isCool ? 224.0 : 230.0
            let h2: Double = isCool ? 268.0 : 46.0

            // Keep neutral darks ultra-clean so low-light HSV saturation stays crisp (never muddy brown).
            background = oklchRGB(L: 0.145, C: isCool ? 0.004 : 0.0025, h: h0)
            meshColors = [
                oklchRGB(L: 0.42, C: isCool ? 0.016 : 0.010, h: h0), // [0] Primary Bloom
                oklchRGB(L: 0.37, C: isCool ? 0.014 : 0.008, h: h1), // [1] Secondary Bloom
                oklchRGB(L: 0.54, C: isCool ? 0.014 : 0.008, h: h2), // [2] Airy Highlight Veil
                oklchRGB(L: 0.18, C: isCool ? 0.005 : 0.003, h: h0), // [3] Deep Velvet Base 1
                oklchRGB(L: 0.23, C: isCool ? 0.006 : 0.004, h: h1), // [4] Deep Velvet Base 2
                oklchRGB(L: 0.49, C: isCool ? 0.015 : 0.009, h: h0), // [5] Luminous Ribbon Accent
            ]
            accent = oklchRGB(L: 0.88, C: 0.020, h: h0)
            glow = oklchRGB(L: 0.82, C: 0.016, h: h0)
            keywordPalette = [
                accent,
                oklchRGB(L: 0.84, C: 0.018, h: h1),
                oklchRGB(L: 0.86, C: 0.014, h: h2),
            ]
        } else {
            let h0 = anchor.h
            let baseC = min(max(anchor.C, 0.075), 0.165)

            // Pick an analogous companion hue (22°...82°) so blending never creates muddy gray.
            let secondaryCandidate = oklchCandidates
                .filter { $0.C >= 0.05 }
                .filter {
                    let dist = circularHueDistance($0.h, h0)
                    return dist >= 22.0 && dist <= 82.0
                }
                .max { $0.C < $1.C }
            let h1 = secondaryCandidate?.h ?? wrap360(h0 + 30.0)
            let h2 = wrap360(h0 - 26.0)

            // Warm-gold protection: keep shadows ember-neutral and lift blooms to avoid olive-khaki.
            let isWarmYellow = h0 >= 55.0 && h0 <= 112.0
            let shadowH0 = isWarmYellow ? 36.0 : wrap360(h0 - 8.0)
            let shadowH1 = isWarmYellow ? 24.0 : wrap360(h1 + 10.0)

            background = oklchRGB(
                L: 0.11,
                C: min(baseC * 0.28, 0.028),
                h: shadowH0
            )
            meshColors = [
                oklchRGB(L: isWarmYellow ? 0.50 : 0.44, C: clamp(baseC * 1.08, 0.085, 0.155), h: h0),
                oklchRGB(L: isWarmYellow ? 0.44 : 0.39, C: clamp(baseC * 1.00, 0.075, 0.140), h: h1),
                oklchRGB(L: isWarmYellow ? 0.60 : 0.56, C: clamp(baseC * 0.90, 0.070, 0.130), h: h2),
                oklchRGB(L: 0.15, C: min(baseC * 0.38, 0.042), h: shadowH0),
                oklchRGB(L: 0.20, C: min(baseC * 0.46, 0.052), h: shadowH1),
                oklchRGB(L: isWarmYellow ? 0.56 : 0.50, C: clamp(baseC * 0.96, 0.080, 0.145), h: wrap360(h0 + 16.0)),
            ]
            accent = oklchRGB(L: 0.78, C: clamp(baseC * 1.15, 0.11, 0.175), h: h0)
            glow = oklchRGB(L: 0.72, C: clamp(baseC * 1.05, 0.10, 0.16), h: h0)
            keywordPalette = [
                oklchRGB(L: 0.80, C: clamp(baseC * 1.12, 0.105, 0.170), h: h0),
                oklchRGB(L: 0.80, C: clamp(baseC * 1.05, 0.095, 0.160), h: h1),
                oklchRGB(L: 0.80, C: clamp(baseC * 1.00, 0.090, 0.155), h: h2),
            ]
        }

        let primaryText = SIMD3<Double>(1, 1, 1) * 0.93 + accent * 0.07
        let secondaryText = SIMD3<Double>(0.86, 0.88, 0.94) * 0.78 + accent * 0.22

        return FoliaThemePalette(
            background: background,
            primaryText: primaryText,
            secondaryText: secondaryText,
            accent: accent,
            glow: glow,
            meshColors: meshColors,
            keywordPalette: keywordPalette
        )
    }

    private static func oklchRGB(L: Double, C: Double, h: Double) -> SIMD3<Double> {
        let fitted = FoliaOKLab.fitOklchToSrgb(FoliaOKLCH(L: L, C: C, h: wrap360(h)))
        return FoliaOKLab.oklabToSrgb(FoliaOKLab.oklchToOklab(fitted))
    }

    private static func clamp(_ value: Double, _ lo: Double, _ hi: Double) -> Double {
        min(max(value, lo), hi)
    }

    private static func wrap360(_ degrees: Double) -> Double {
        let r = degrees.truncatingRemainder(dividingBy: 360.0)
        return r < 0 ? r + 360.0 : r
    }

    private static func circularHueDistance(_ a: Double, _ b: Double) -> Double {
        let diff = abs(wrap360(a) - wrap360(b))
        return min(diff, 360.0 - diff)
    }

    private static func smoothstep(_ edge0: Double, _ edge1: Double, _ value: Double) -> Double {
        guard edge1 != edge0 else { return value >= edge1 ? 1.0 : 0.0 }
        let t = clamp((value - edge0) / (edge1 - edge0), 0.0, 1.0)
        return t * t * (3.0 - 2.0 * t)
    }

    // Weighted median-cut quantization modeled on folia-major's `colorPalette.ts`.
    private static func extractMedianCutColors(from image: CGImage, count: Int) -> [SIMD3<Double>] {
        let size = 36
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else {
            return []
        }
        context.interpolationQuality = .low
        context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))

        struct WeightedColor {
            var r: Double
            var g: Double
            var b: Double
            var weight: Double
        }

        var histogram: [Int: WeightedColor] = [:]
        var idx = 0
        while idx + 3 < pixels.count {
            let a = pixels[idx + 3]
            if a >= 128 {
                let r = Int(pixels[idx])
                let g = Int(pixels[idx + 1])
                let b = Int(pixels[idx + 2])
                let key = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4)
                if var entry = histogram[key] {
                    entry.r += Double(r)
                    entry.g += Double(g)
                    entry.b += Double(b)
                    entry.weight += 1
                    histogram[key] = entry
                } else {
                    histogram[key] = WeightedColor(r: Double(r), g: Double(g), b: Double(b), weight: 1)
                }
            }
            idx += 4
        }

        let colors = histogram.values.map { entry in
            WeightedColor(r: entry.r / entry.weight, g: entry.g / entry.weight, b: entry.b / entry.weight, weight: entry.weight)
        }
        guard !colors.isEmpty else { return [] }

        func range(of list: [WeightedColor], _ kp: KeyPath<WeightedColor, Double>) -> Double {
            guard let first = list.first else { return 0 }
            var lo = first[keyPath: kp]
            var hi = lo
            for item in list {
                let v = item[keyPath: kp]
                if v < lo { lo = v }
                if v > hi { hi = v }
            }
            return hi - lo
        }

        var buckets: [[WeightedColor]] = [colors]
        while buckets.count < min(count, colors.count) {
            var bestIdx = -1
            var bestScore = -1.0
            for (bIdx, bucket) in buckets.enumerated() where bucket.count >= 2 {
                let widest = max(range(of: bucket, \.r), max(range(of: bucket, \.g), range(of: bucket, \.b)))
                let weight = bucket.reduce(0.0) { $0 + $1.weight }
                let score = widest * sqrt(weight)
                if score > bestScore {
                    bestScore = score
                    bestIdx = bIdx
                }
            }
            guard bestIdx >= 0 else { break }
            let bucket = buckets[bestIdx]
            let rSpan = range(of: bucket, \.r)
            let gSpan = range(of: bucket, \.g)
            let bSpan = range(of: bucket, \.b)
            let channel: KeyPath<WeightedColor, Double> =
                rSpan >= gSpan && rSpan >= bSpan ? \.r : (gSpan >= bSpan ? \.g : \.b)
            let sorted = bucket.sorted { $0[keyPath: channel] < $1[keyPath: channel] }
            let totalWeight = sorted.reduce(0.0) { $0 + $1.weight }
            var acc = 0.0
            var splitIdx = 1
            for i in 0..<(sorted.count - 1) {
                acc += sorted[i].weight
                splitIdx = i + 1
                if acc >= totalWeight * 0.5 { break }
            }
            buckets.remove(at: bestIdx)
            buckets.insert(Array(sorted[..<splitIdx]), at: bestIdx)
            buckets.insert(Array(sorted[splitIdx...]), at: bestIdx + 1)
        }

        return buckets
            .map { bucket -> (SIMD3<Double>, Double) in
                let total = max(bucket.reduce(0.0) { $0 + $1.weight }, 1)
                let r = bucket.reduce(0.0) { $0 + $1.r * $1.weight } / (total * 255.0)
                let g = bucket.reduce(0.0) { $0 + $1.g * $1.weight } / (total * 255.0)
                let b = bucket.reduce(0.0) { $0 + $1.b * $1.weight } / (total * 255.0)
                return (SIMD3<Double>(r, g, b), total)
            }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }
}

nonisolated struct FoliaOKLCH: Sendable {
    var L: Double
    var C: Double
    var h: Double
}

private nonisolated enum FoliaOKLab {
    struct Lab: Sendable {
        var L: Double
        var a: Double
        var b: Double
    }

    private static let gamutEpsilon = 1e-4

    private static func toLinear(_ value: Double) -> Double {
        let clamped = min(max(value, 0.0), 1.0)
        return clamped <= 0.04045 ? clamped / 12.92 : pow((clamped + 0.055) / 1.055, 2.4)
    }

    private static func fromLinear(_ value: Double) -> Double {
        let clamped = min(max(value, 0.0), 1.0)
        return clamped <= 0.0031308 ? clamped * 12.92 : 1.055 * pow(clamped, 1.0 / 2.4) - 0.055
    }

    private static func linearFromOklab(_ lab: Lab) -> (Double, Double, Double) {
        let l_ = lab.L + 0.3963377774 * lab.a + 0.2158037573 * lab.b
        let m_ = lab.L - 0.1055613458 * lab.a - 0.0638541728 * lab.b
        let s_ = lab.L - 0.0894841775 * lab.a - 1.2914855480 * lab.b
        let l = l_ * l_ * l_
        let m = m_ * m_ * m_
        let s = s_ * s_ * s_
        return (
            4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
        )
    }

    static func srgbToOklab(_ rgb: SIMD3<Double>) -> Lab {
        let red = toLinear(rgb.x)
        let green = toLinear(rgb.y)
        let blue = toLinear(rgb.z)
        let l = cbrt(0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue)
        let m = cbrt(0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue)
        let s = cbrt(0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue)
        return Lab(
            L: 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            a: 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            b: 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        )
    }

    static func oklabToSrgb(_ lab: Lab) -> SIMD3<Double> {
        let (r, g, b) = linearFromOklab(lab)
        return SIMD3<Double>(fromLinear(r), fromLinear(g), fromLinear(b))
    }

    static func oklabToOklch(_ lab: Lab) -> FoliaOKLCH {
        var hue = atan2(lab.b, lab.a) * 180.0 / .pi
        if hue < 0 { hue += 360.0 }
        return FoliaOKLCH(L: lab.L, C: hypot(lab.a, lab.b), h: hue)
    }

    static func oklchToOklab(_ lch: FoliaOKLCH) -> Lab {
        let rad = lch.h * .pi / 180.0
        return Lab(L: lch.L, a: lch.C * cos(rad), b: lch.C * sin(rad))
    }

    static func srgbToOklch(_ rgb: SIMD3<Double>) -> FoliaOKLCH {
        oklabToOklch(srgbToOklab(rgb))
    }

    private static func isInGamut(_ lab: Lab) -> Bool {
        let (r, g, b) = linearFromOklab(lab)
        return r >= -gamutEpsilon && r <= 1.0 + gamutEpsilon
            && g >= -gamutEpsilon && g <= 1.0 + gamutEpsilon
            && b >= -gamutEpsilon && b <= 1.0 + gamutEpsilon
    }

    static func fitOklchToSrgb(_ color: FoliaOKLCH) -> FoliaOKLCH {
        let L = min(max(color.L, 0.0), 1.0)
        let target = FoliaOKLCH(L: L, C: max(color.C, 0.0), h: color.h)
        if isInGamut(oklchToOklab(target)) { return target }

        var low = 0.0
        var high = target.C
        for _ in 0..<16 {
            let mid = (low + high) * 0.5
            if isInGamut(oklchToOklab(FoliaOKLCH(L: L, C: mid, h: color.h))) {
                low = mid
            } else {
                high = mid
            }
        }
        return FoliaOKLCH(L: L, C: low, h: color.h)
    }
}

nonisolated struct FoliaHSV: Sendable {
    var hue: Double
    var saturation: Double
    var value: Double

    init(hue: Double, saturation: Double, value: Double) {
        self.hue = hue
        self.saturation = saturation
        self.value = value
    }

    init(rgb: SIMD3<Double>) {
        let r = FoliaDeterministicRandom.clamped(rgb.x, to: 0...1)
        let g = FoliaDeterministicRandom.clamped(rgb.y, to: 0...1)
        let b = FoliaDeterministicRandom.clamped(rgb.z, to: 0...1)
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        let delta = maxC - minC

        value = maxC
        saturation = maxC > 0.0001 ? delta / maxC : 0
        if delta < 0.0001 {
            hue = 0
        } else if maxC == r {
            hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6) / 6
        } else if maxC == g {
            hue = ((b - r) / delta + 2) / 6
        } else {
            hue = ((r - g) / delta + 4) / 6
        }
        if hue < 0 { hue += 1 }
    }

    var rgb: SIMD3<Double> {
        let h = (hue.truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1) * 6
        let c = value * saturation
        let x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1))
        let m = value - c
        let (r, g, b): (Double, Double, Double) = switch Int(h) {
        case 0: (c, x, 0)
        case 1: (x, c, 0)
        case 2: (0, c, x)
        case 3: (0, x, c)
        case 4: (x, 0, c)
        default: (c, 0, x)
        }
        return SIMD3<Double>(r + m, g + m, b + m)
    }
}

extension Color {
    nonisolated init(foliaRGB rgb: SIMD3<Double>, opacity: Double = 1.0) {
        self.init(
            red: FoliaDeterministicRandom.clamped(rgb.x, to: 0...1),
            green: FoliaDeterministicRandom.clamped(rgb.y, to: 0...1),
            blue: FoliaDeterministicRandom.clamped(rgb.z, to: 0...1),
            opacity: opacity
        )
    }
}

enum FoliaTypography {
    static func font(
        size: CGFloat,
        weight: Font.Weight = .bold,
        serif: Bool = false,
        italic: Bool = false
    ) -> Font {
        var font = Font.system(size: max(size, 6), weight: weight, design: serif ? .serif : .default)
        if italic {
            font = font.italic()
        }
        return font
    }

    static func mixRGB(_ lhs: SIMD3<Double>, _ rhs: SIMD3<Double>, t: Double) -> SIMD3<Double> {
        let u = FoliaDeterministicRandom.clamped(t, to: 0...1)
        return lhs + (rhs - lhs) * u
    }
}
