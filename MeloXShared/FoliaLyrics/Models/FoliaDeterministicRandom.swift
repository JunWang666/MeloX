import Foundation

nonisolated enum FoliaDeterministicRandom {
    static func hash(_ string: String) -> UInt64 {
        var value: UInt64 = 14_695_981_039_346_656_037
        for byte in string.utf8 {
            value ^= UInt64(byte)
            value &*= 1_099_511_628_211
        }
        return value
    }

    static func hash(_ values: Int...) -> UInt64 {
        var value: UInt64 = 14_695_981_039_346_656_037
        for item in values {
            var bits = UInt64(bitPattern: Int64(item))
            for _ in 0..<8 {
                value ^= bits & 0xFF
                value &*= 1_099_511_628_211
                bits >>= 8
            }
        }
        return value
    }

    static func combine(_ a: UInt64, _ b: UInt64) -> UInt64 {
        var x = a ^ (b &+ 0x9E37_79B9_7F4A_7C15 &+ (a << 6) &+ (a >> 2))
        x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
        x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
        return x ^ (x >> 31)
    }

    /// Returns a deterministic value in `[0, 1)`.
    static func unit(_ seed: UInt64) -> Double {
        var x = seed
        x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
        x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
        x = x ^ (x >> 31)
        return Double(x >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }

    /// Returns a deterministic value in `[-1, 1]`.
    static func signed(_ seed: UInt64) -> Double {
        unit(seed) * 2.0 - 1.0
    }

    /// Returns a deterministic value in `[min, max]`.
    static func range(_ seed: UInt64, min: Double, max: Double) -> Double {
        min + unit(seed) * (max - min)
    }

    /// Critically-damped spring step matching folia-major's Diorama `smoothDamp`.
    static func smoothDamp(
        current: Double,
        target: Double,
        velocity: inout Double,
        smoothTime: Double,
        deltaTime: Double
    ) -> Double {
        let dt = Swift.max(0.0, Swift.min(deltaTime, 0.25))
        guard dt > 0 else { return current }
        let t = Swift.max(0.0001, smoothTime)
        let omega = 2.0 / t
        let x = omega * dt
        let expFactor = 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
        let change = current - target
        let temp = (velocity + omega * change) * dt
        velocity = (velocity - omega * temp) * expFactor
        return target + (change + temp) * expFactor
    }

    static func clamped(_ value: Double, to range: ClosedRange<Double>) -> Double {
        Swift.min(Swift.max(value, range.lowerBound), range.upperBound)
    }

    static func easeOutCubic(_ t: Double) -> Double {
        let u = 1.0 - clamped(t, to: 0...1)
        return 1.0 - u * u * u
    }

    static func easeInOutCubic(_ t: Double) -> Double {
        let u = clamped(t, to: 0...1)
        return u < 0.5 ? 4.0 * u * u * u : 1.0 - pow(-2.0 * u + 2.0, 3.0) / 2.0
    }

    /// Analytic damped spring response from 0 to 1 with natural overshoot.
    static func dampedSpring(elapsed: Double, stiffness: Double = 220, damping: Double = 20) -> Double {
        guard elapsed > 0 else { return 0 }
        let omega0 = sqrt(stiffness)
        let zeta = damping / (2.0 * omega0)
        if zeta < 1.0 {
            let omegaD = omega0 * sqrt(1.0 - zeta * zeta)
            let decay = exp(-zeta * omega0 * elapsed)
            let cosPart = cos(omegaD * elapsed)
            let sinPart = (zeta * omega0 / omegaD) * sin(omegaD * elapsed)
            return 1.0 - decay * (cosPart + sinPart)
        } else {
            let decay = exp(-omega0 * elapsed)
            return 1.0 - decay * (1.0 + omega0 * elapsed)
        }
    }
}
