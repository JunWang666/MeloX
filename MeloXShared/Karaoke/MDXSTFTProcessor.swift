import Accelerate
import CoreML
import Foundation
import os

nonisolated enum MDXSTFTError: Error {
    case unableToCreateDFT
    case invalidTensorShape
}

/// Exact Accelerate/vDSP implementation of the UVR MDX-Net STFT/iSTFT convention:
/// `n_fft = 7680`, `hop_length = 1024`, `dim_f = 3072`, periodic Hann window,
/// `center = True` (reflect pad `n_fft / 2`), `normalized = False`, stereo
/// tensor layout `[1, 4, dim_f, dim_t]` (`[L_re, L_im, R_re, R_im]`).
nonisolated final class MDXSTFTProcessor {
    static let sampleRate: Double = 44_100
    static let nFFT = 7_680
    static let halfN = nFFT / 2 // 3840
    static let hopLength = 1_024
    static let dimF = 3_072
    static let defaultDimT = 128
    static let defaultCompensate: Float = 1.009

    let dimT: Int
    let compensate: Float
    let chunkSamples: Int

    private let forwardSetup: vDSP_DFT_Setup
    private let inverseSetup: vDSP_DFT_Setup
    private let window: [Float]
    private let invScaledWindow: [Float]
    private let invWindowSumCompensate: [Float]
    private let paddedLength: Int

    // Scratch buffers (single-threaded per processor instance).
    private var paddedLeft: [Float]
    private var paddedRight: [Float]
    private var windowed: [Float]
    private var inReal: [Float]
    private var inImag: [Float]
    private var outReal: [Float]
    private var outImag: [Float]
    private var olaBuffer: [Float]
    private var stftTransposed: [Float]
    private var istftFloat32: [Float]
    private var istftTransposed: [Float]

    init(dimT: Int = MDXSTFTProcessor.defaultDimT, compensate: Float = MDXSTFTProcessor.defaultCompensate) throws {
        guard let forwardSetup = vDSP_DFT_zrop_CreateSetup(nil, vDSP_Length(Self.nFFT), .FORWARD),
              let inverseSetup = vDSP_DFT_zrop_CreateSetup(nil, vDSP_Length(Self.nFFT), .INVERSE) else {
            throw MDXSTFTError.unableToCreateDFT
        }
        self.dimT = dimT
        self.compensate = compensate
        self.chunkSamples = (dimT - 1) * Self.hopLength
        self.paddedLength = chunkSamples + Self.nFFT
        self.forwardSetup = forwardSetup
        self.inverseSetup = inverseSetup

        var hann = [Float](repeating: 0, count: Self.nFFT)
        var hannSq = [Float](repeating: 0, count: Self.nFFT)
        var invScaled = [Float](repeating: 0, count: Self.nFFT)
        let twoPiOverN = 2.0 * Float.pi / Float(Self.nFFT)
        let invScale = 1.0 / Float(Self.nFFT)
        for n in 0..<Self.nFFT {
            let w = 0.5 * (1.0 - cos(twoPiOverN * Float(n)))
            hann[n] = w
            hannSq[n] = w * w
            invScaled[n] = w * invScale
        }
        self.window = hann
        self.invScaledWindow = invScaled

        // Precompute overlap-add window normalization once.
        var windowSum = [Float](repeating: 0, count: paddedLength)
        windowSum.withUnsafeMutableBufferPointer { sumBuf in
            hannSq.withUnsafeBufferPointer { sqBuf in
                let sumPtr = sumBuf.baseAddress!
                let sqPtr = sqBuf.baseAddress!
                for frame in 0..<dimT {
                    let offset = frame * Self.hopLength
                    vDSP_vadd(sumPtr + offset, 1, sqPtr, 1, sumPtr + offset, 1, vDSP_Length(Self.nFFT))
                }
            }
        }
        var invWinSum = [Float](repeating: 0, count: chunkSamples)
        let pad = Self.halfN
        for i in 0..<chunkSamples {
            invWinSum[i] = compensate / max(windowSum[pad + i], 1e-8)
        }
        self.invWindowSumCompensate = invWinSum

        paddedLeft = [Float](repeating: 0, count: paddedLength)
        paddedRight = [Float](repeating: 0, count: paddedLength)
        windowed = [Float](repeating: 0, count: Self.nFFT)
        inReal = [Float](repeating: 0, count: Self.halfN)
        inImag = [Float](repeating: 0, count: Self.halfN)
        outReal = [Float](repeating: 0, count: Self.halfN)
        outImag = [Float](repeating: 0, count: Self.halfN)
        olaBuffer = [Float](repeating: 0, count: paddedLength)

        let planeCount = Self.dimF * dimT
        stftTransposed = [Float](repeating: 0, count: 4 * planeCount)
        istftFloat32 = [Float](repeating: 0, count: 4 * planeCount)
        istftTransposed = [Float](repeating: 0, count: 4 * planeCount)
    }

    deinit {
        vDSP_DFT_DestroySetup(forwardSetup)
        vDSP_DFT_DestroySetup(inverseSetup)
    }

    func makeSpectrogramArray() throws -> MLMultiArray {
        try MLMultiArray(
            shape: [1, 4, NSNumber(value: Self.dimF), NSNumber(value: dimT)],
            dataType: .float32
        )
    }

    /// Computes `[1, 4, dimF, dimT]` forward STFT into `target`.
    func stft(left: [Float], right: [Float], into target: MLMultiArray) throws {
        let shape = target.shape.map(\.intValue)
        guard shape == [1, 4, Self.dimF, dimT], target.dataType == .float32 else {
            throw MDXSTFTError.invalidTensorShape
        }
        Self.reflectPad(left, length: chunkSamples, pad: Self.halfN, into: &paddedLeft)
        Self.reflectPad(right, length: chunkSamples, pad: Self.halfN, into: &paddedRight)

        let strides = target.strides.map(\.intValue)
        let chStride = strides[1]
        let fStride = strides[2]
        let tStride = strides[3]
        let base = target.dataPointer.assumingMemoryBound(to: Float.self)
        let planeSize = dimT * Self.dimF
        let dimF = Self.dimF
        let dimT = self.dimT
        let hopLength = Self.hopLength

        paddedLeft.withUnsafeBufferPointer { leftBuf in
            paddedRight.withUnsafeBufferPointer { rightBuf in
                stftTransposed.withUnsafeMutableBufferPointer { transBuf in
                    let leftPtr = leftBuf.baseAddress!
                    let rightPtr = rightBuf.baseAddress!
                    let ch0 = transBuf.baseAddress!
                    let ch1 = ch0 + planeSize
                    let ch2 = ch1 + planeSize
                    let ch3 = ch2 + planeSize

                    for frame in 0..<dimT {
                        let offset = frame * hopLength
                        let frameOffset = frame * dimF
                        forwardFrame(
                            sourcePtr: leftPtr,
                            offset: offset,
                            realDest: ch0 + frameOffset,
                            imagDest: ch1 + frameOffset
                        )
                        forwardFrame(
                            sourcePtr: rightPtr,
                            offset: offset,
                            realDest: ch2 + frameOffset,
                            imagDest: ch3 + frameOffset
                        )
                    }

                    if tStride == 1 && fStride == dimT {
                        for ch in 0..<4 {
                            vDSP_mtrans(
                                ch0 + ch * planeSize, 1,
                                base + ch * chStride, 1,
                                vDSP_Length(dimF),
                                vDSP_Length(dimT)
                            )
                        }
                    } else if tStride == 1 {
                        istftFloat32.withUnsafeMutableBufferPointer { packedBuf in
                            let packedPtr = packedBuf.baseAddress!
                            for ch in 0..<4 {
                                let src = ch0 + ch * planeSize
                                let dst = base + ch * chStride
                                vDSP_mtrans(src, 1, packedPtr, 1, vDSP_Length(dimF), vDSP_Length(dimT))
                                for f in 0..<dimF {
                                    memcpy(dst + f * fStride, packedPtr + f * dimT, dimT * MemoryLayout<Float>.stride)
                                }
                            }
                        }
                    } else {
                        for ch in 0..<4 {
                            let src = ch0 + ch * planeSize
                            let dst = base + ch * chStride
                            for frame in 0..<dimT {
                                let srcRow = src + frame * dimF
                                let tOff = frame * tStride
                                for f in 0..<dimF {
                                    dst[f * fStride + tOff] = srcRow[f]
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// Computes inverse STFT from `[1, 4, dimF, dimT]` (Float32 or Float16 MLMultiArray).
    func istft(spectrogram: MLMultiArray) throws -> (left: [Float], right: [Float]) {
        let shape = spectrogram.shape.map(\.intValue)
        guard shape == [1, 4, Self.dimF, dimT] else {
            throw MDXSTFTError.invalidTensorShape
        }
        let strides = spectrogram.strides.map(\.intValue)
        let chStride = strides[1]
        let fStride = strides[2]
        let tStride = strides[3]
        let dimF = Self.dimF
        let dimT = self.dimT
        let planeSize = dimF * dimT

        // Convert & transpose all 4 planes into contiguous [4, dimT, dimF].
        switch spectrogram.dataType {
        case .float32:
            let base = spectrogram.dataPointer.assumingMemoryBound(to: Float.self)
            istftTransposed.withUnsafeMutableBufferPointer { transBuf in
                let transPtr = transBuf.baseAddress!
                if tStride == 1 && fStride == dimT {
                    for ch in 0..<4 {
                        vDSP_mtrans(
                            base + ch * chStride, 1,
                            transPtr + ch * planeSize, 1,
                            vDSP_Length(dimT),
                            vDSP_Length(dimF)
                        )
                    }
                } else if tStride == 1 {
                    istftFloat32.withUnsafeMutableBufferPointer { packedBuf in
                        let packedPtr = packedBuf.baseAddress!
                        for ch in 0..<4 {
                            let src = base + ch * chStride
                            for f in 0..<dimF {
                                memcpy(packedPtr + f * dimT, src + f * fStride, dimT * MemoryLayout<Float>.stride)
                            }
                            vDSP_mtrans(
                                packedPtr, 1,
                                transPtr + ch * planeSize, 1,
                                vDSP_Length(dimT),
                                vDSP_Length(dimF)
                            )
                        }
                    }
                } else {
                    for ch in 0..<4 {
                        let src = base + ch * chStride
                        let dst = transPtr + ch * planeSize
                        for frame in 0..<dimT {
                            let dstRow = dst + frame * dimF
                            let tOff = frame * tStride
                            for f in 0..<dimF {
                                dstRow[f] = src[f * fStride + tOff]
                            }
                        }
                    }
                }
            }

        case .float16:
            let base = spectrogram.dataPointer.assumingMemoryBound(to: Float16.self)
            istftTransposed.withUnsafeMutableBufferPointer { transBuf in
                let transPtr = transBuf.baseAddress!
                if tStride == 1 {
                    istftFloat32.withUnsafeMutableBufferPointer { packedBuf in
                        let packedPtr = packedBuf.baseAddress!
                        for ch in 0..<4 {
                            var srcBuf = vImage_Buffer(
                                data: UnsafeMutableRawPointer(mutating: base + ch * chStride),
                                height: vImagePixelCount(dimF),
                                width: vImagePixelCount(dimT),
                                rowBytes: fStride * MemoryLayout<Float16>.stride
                            )
                            var dstBuf = vImage_Buffer(
                                data: UnsafeMutableRawPointer(packedPtr),
                                height: vImagePixelCount(dimF),
                                width: vImagePixelCount(dimT),
                                rowBytes: dimT * MemoryLayout<Float>.stride
                            )
                            vImageConvert_Planar16FtoPlanarF(&srcBuf, &dstBuf, vImage_Flags(kvImageNoFlags))
                            vDSP_mtrans(
                                packedPtr, 1,
                                transPtr + ch * planeSize, 1,
                                vDSP_Length(dimT),
                                vDSP_Length(dimF)
                            )
                        }
                    }
                } else {
                    for ch in 0..<4 {
                        let src = base + ch * chStride
                        let dst = transPtr + ch * planeSize
                        for frame in 0..<dimT {
                            let dstRow = dst + frame * dimF
                            let tOff = frame * tStride
                            for f in 0..<dimF {
                                dstRow[f] = Float(src[f * fStride + tOff])
                            }
                        }
                    }
                }
            }

        default:
            throw MDXSTFTError.invalidTensorShape
        }

        var left = [Float](repeating: 0, count: chunkSamples)
        var right = [Float](repeating: 0, count: chunkSamples)
        istftTransposed.withUnsafeBufferPointer { transBuf in
            let ch0 = transBuf.baseAddress!
            let ch1 = ch0 + planeSize
            let ch2 = ch1 + planeSize
            let ch3 = ch2 + planeSize
            inverseChannel(realPlane: ch0, imagPlane: ch1, into: &left)
            inverseChannel(realPlane: ch2, imagPlane: ch3, into: &right)
        }
        return (left, right)
    }

    // MARK: - Vectorized Zero-Phase Polyphase Lanczos Resampler

    private static let lanczosA = 6
    private static let lanczosLUTSize = 4_096

    private struct PolyphaseLanczosPlan: @unchecked Sendable {
        let up: Int       // L
        let down: Int     // M
        let support: Int
        let tapCount: Int // 2 * support
        let baseShifts: [Int]
        let kernels: [Float] // up * tapCount
    }

    private struct ResamplerCacheKey: Hashable {
        let up: Int
        let down: Int
    }

    private static var cacheLock = os_unfair_lock_s()
    private static var planCache: [ResamplerCacheKey: PolyphaseLanczosPlan] = [:]
    private static let lanczosLUT: [Float] = {
        let a = Double(lanczosA)
        var table = [Float](repeating: 0, count: lanczosLUTSize + 1)
        for i in 0...lanczosLUTSize {
            let x = (Double(i) / Double(lanczosLUTSize)) * a
            table[i] = Float(lanczosKernel(x, a: a))
        }
        return table
    }()

    /// Zero-phase Lanczos (a = 6) stereo resampler for streams whose native sample
    /// rate is not 44.1 kHz (e.g., 48 kHz or 96 kHz). Keeps mix and vocal stems
    /// strictly phase-locked with 0.000-sample group delay.
    static func resampleZeroPhase(
        left: [Float],
        right: [Float],
        fromRate: Double,
        toRate: Double,
        targetFrames: Int
    ) -> (left: [Float], right: [Float]) {
        guard targetFrames > 0 else { return ([], []) }
        let srcCount = min(left.count, right.count)
        guard abs(fromRate - toRate) > 1.0 else {
            var outL = [Float](repeating: 0, count: targetFrames)
            var outR = [Float](repeating: 0, count: targetFrames)
            let count = min(targetFrames, srcCount)
            if count > 0 {
                let bytes = count * MemoryLayout<Float>.stride
                left.withUnsafeBufferPointer { srcL in
                    outL.withUnsafeMutableBufferPointer { dstL in
                        _ = memcpy(dstL.baseAddress!, srcL.baseAddress!, bytes)
                    }
                }
                right.withUnsafeBufferPointer { srcR in
                    outR.withUnsafeMutableBufferPointer { dstR in
                        _ = memcpy(dstR.baseAddress!, srcR.baseAddress!, bytes)
                    }
                }
            }
            return (outL, outR)
        }

        guard srcCount > 0 else {
            return ([Float](repeating: 0, count: targetFrames), [Float](repeating: 0, count: targetFrames))
        }

        // Fast exact polyphase path for standard audio sample-rate ratios (e.g. 48k <-> 44.1k, 96k <-> 44.1k).
        let intFrom = max(1, Int(fromRate.rounded()))
        let intTo = max(1, Int(toRate.rounded()))
        let divisor = gcd(intFrom, intTo)
        let down = intFrom / divisor // M
        let up = intTo / divisor     // L

        if abs(Double(down) / Double(up) - fromRate / toRate) < 1e-9 && up <= 640 {
            let plan = polyphasePlan(up: up, down: down)
            let outL = resampleChannelPolyphase(left, srcCount: srcCount, targetFrames: targetFrames, plan: plan)
            let outR = resampleChannelPolyphase(right, srcCount: srcCount, targetFrames: targetFrames, plan: plan)
            return (outL, outR)
        }

        // Non-rational fallback using precomputed Lanczos LUT (zero runtime sin() calls).
        return resampleStereoLUT(left: left, right: right, srcCount: srcCount, fromRate: fromRate, toRate: toRate, targetFrames: targetFrames)
    }

    private static func polyphasePlan(up: Int, down: Int) -> PolyphaseLanczosPlan {
        let key = ResamplerCacheKey(up: up, down: down)
        os_unfair_lock_lock(&cacheLock)
        if let cached = planCache[key] {
            os_unfair_lock_unlock(&cacheLock)
            return cached
        }
        os_unfair_lock_unlock(&cacheLock)

        let a = Double(lanczosA)
        let cutoff = min(1.0, Double(up) / Double(down))
        let support = Int(ceil(a / cutoff))
        let tapCount = 2 * support
        var baseShifts = [Int](repeating: 0, count: up)
        var kernels = [Float](repeating: 0, count: up * tapCount)

        for ph in 0..<up {
            let baseShift = (ph * down) / up
            let frac = Double(ph * down - baseShift * up) / Double(up)
            baseShifts[ph] = baseShift

            var norm: Double = 0
            var weights = [Double](repeating: 0, count: tapCount)
            for m in 0..<tapCount {
                let x = (frac + Double(support - 1 - m)) * cutoff
                let w = lanczosKernel(x, a: a)
                weights[m] = w
                norm += w
            }
            let invNorm = abs(norm) > 1e-12 ? (1.0 / norm) : 0.0
            let rowStart = ph * tapCount
            for m in 0..<tapCount {
                kernels[rowStart + m] = Float(weights[m] * invNorm)
            }
        }

        let plan = PolyphaseLanczosPlan(
            up: up,
            down: down,
            support: support,
            tapCount: tapCount,
            baseShifts: baseShifts,
            kernels: kernels
        )
        os_unfair_lock_lock(&cacheLock)
        planCache[key] = plan
        os_unfair_lock_unlock(&cacheLock)
        return plan
    }

    private static func resampleChannelPolyphase(
        _ source: [Float],
        srcCount: Int,
        targetFrames: Int,
        plan: PolyphaseLanczosPlan
    ) -> [Float] {
        let up = plan.up
        let down = plan.down
        let support = plan.support
        let tapCount = plan.tapCount
        let padLeft = support - 1
        let maxCenterIdx = ((targetFrames - 1) * down) / up
        let paddedLen = max(padLeft + srcCount + support + 4, padLeft + maxCenterIdx + tapCount + 4)

        var padded = [Float](repeating: 0, count: paddedLen)
        source.withUnsafeBufferPointer { srcBuf in
            padded.withUnsafeMutableBufferPointer { padBuf in
                _ = memcpy(padBuf.baseAddress! + padLeft, srcBuf.baseAddress!, srcCount * MemoryLayout<Float>.stride)
            }
        }

        var output = [Float](repeating: 0, count: targetFrames)
        let maxPhaseCount = (targetFrames - 1) / up + 1
        var tempOut = [Float](repeating: 0, count: maxPhaseCount)
        var zero: Float = 0

        padded.withUnsafeBufferPointer { padBuf in
            plan.kernels.withUnsafeBufferPointer { kerBuf in
                tempOut.withUnsafeMutableBufferPointer { tmpBuf in
                    output.withUnsafeMutableBufferPointer { outBuf in
                        let padPtr = padBuf.baseAddress!
                        let kerPtr = kerBuf.baseAddress!
                        let tmpPtr = tmpBuf.baseAddress!
                        let outPtr = outBuf.baseAddress!

                        let phaseLimit = min(up, targetFrames)
                        for ph in 0..<phaseLimit {
                            let count = (targetFrames - 1 - ph) / up + 1
                            let shift = plan.baseShifts[ph]
                            vDSP_desamp(
                                padPtr + shift,
                                vDSP_Stride(down),
                                kerPtr + ph * tapCount,
                                tmpPtr,
                                vDSP_Length(count),
                                vDSP_Length(tapCount)
                            )
                            vDSP_vsadd(
                                tmpPtr, 1,
                                &zero,
                                outPtr + ph,
                                vDSP_Stride(up),
                                vDSP_Length(count)
                            )
                        }
                    }
                }
            }
        }

        // Exact normalization at start/end boundaries where the kernel overhangs [0, srcCount).
        let cutoff = min(1.0, Double(up) / Double(down))
        let ratio = Double(down) / Double(up)
        let a = Double(lanczosA)
        let edgeCount = min(targetFrames, Int(ceil(Double(support) / ratio)) + 2)

        source.withUnsafeBufferPointer { srcBuf in
            output.withUnsafeMutableBufferPointer { outBuf in
                let srcPtr = srcBuf.baseAddress!
                let outPtr = outBuf.baseAddress!

                func exactSample(at i: Int) -> Float {
                    let center = Double(i) * ratio
                    let centerIdx = Int(floor(center))
                    let start = max(0, centerIdx - support + 1)
                    let end = min(srcCount - 1, centerIdx + support)
                    if start > end { return 0 }
                    var sum: Double = 0
                    var norm: Double = 0
                    for j in start...end {
                        let x = (center - Double(j)) * cutoff
                        let w = lanczosKernel(x, a: a)
                        sum += Double(srcPtr[j]) * w
                        norm += w
                    }
                    return abs(norm) > 1e-12 ? Float(sum / norm) : 0
                }

                for i in 0..<edgeCount {
                    outPtr[i] = exactSample(at: i)
                }
                let tailStart = max(edgeCount, targetFrames - edgeCount)
                for i in tailStart..<targetFrames {
                    outPtr[i] = exactSample(at: i)
                }
            }
        }

        return output
    }

    private static func resampleStereoLUT(
        left: [Float],
        right: [Float],
        srcCount: Int,
        fromRate: Double,
        toRate: Double,
        targetFrames: Int
    ) -> (left: [Float], right: [Float]) {
        let ratio = fromRate / toRate
        let a = Double(lanczosA)
        let cutoff = min(1.0, toRate / fromRate)
        let support = Int(ceil(a / cutoff))
        let lutScale = Double(lanczosLUTSize) / a
        var outL = [Float](repeating: 0, count: targetFrames)
        var outR = [Float](repeating: 0, count: targetFrames)

        left.withUnsafeBufferPointer { srcLBuf in
            right.withUnsafeBufferPointer { srcRBuf in
                lanczosLUT.withUnsafeBufferPointer { lutBuf in
                    outL.withUnsafeMutableBufferPointer { dstLBuf in
                        outR.withUnsafeMutableBufferPointer { dstRBuf in
                            let srcL = srcLBuf.baseAddress!
                            let srcR = srcRBuf.baseAddress!
                            let lut = lutBuf.baseAddress!
                            let dstL = dstLBuf.baseAddress!
                            let dstR = dstRBuf.baseAddress!

                            for i in 0..<targetFrames {
                                let center = Double(i) * ratio
                                let centerIdx = Int(floor(center))
                                let start = max(0, centerIdx - support + 1)
                                let end = min(srcCount - 1, centerIdx + support)
                                if start > end { continue }

                                var sumL: Float = 0
                                var sumR: Float = 0
                                var norm: Float = 0
                                for j in start...end {
                                    let ax = abs((center - Double(j)) * cutoff)
                                    if ax >= a { continue }
                                    let pos = ax * lutScale
                                    let idx = Int(pos)
                                    let frac = Float(pos - Double(idx))
                                    let w = lut[idx] + (lut[idx + 1] - lut[idx]) * frac
                                    sumL += srcL[j] * w
                                    sumR += srcR[j] * w
                                    norm += w
                                }
                                if abs(norm) > 1e-9 {
                                    let inv = 1.0 / norm
                                    dstL[i] = sumL * inv
                                    dstR[i] = sumR * inv
                                }
                            }
                        }
                    }
                }
            }
        }
        return (outL, outR)
    }

    @inline(__always)
    private static func lanczosKernel(_ x: Double, a: Double) -> Double {
        let ax = abs(x)
        if ax < 1e-12 { return 1.0 }
        if ax >= a { return 0.0 }
        let pix = Double.pi * x
        let sinc = sin(pix) / pix
        let lanczos = sin(pix / a) / (pix / a)
        return sinc * lanczos
    }

    private static func gcd(_ a: Int, _ b: Int) -> Int {
        var x = abs(a)
        var y = abs(b)
        while y != 0 {
            let t = x % y
            x = y
            y = t
        }
        return max(1, x)
    }

    // MARK: - Vectorized STFT/iSTFT Primitives

    private func forwardFrame(
        sourcePtr: UnsafePointer<Float>,
        offset: Int,
        realDest: UnsafeMutablePointer<Float>,
        imagDest: UnsafeMutablePointer<Float>
    ) {
        let halfN = vDSP_Length(Self.halfN)
        let nFFT = vDSP_Length(Self.nFFT)
        let dimF = vDSP_Length(Self.dimF)

        window.withUnsafeBufferPointer { winBuf in
            windowed.withUnsafeMutableBufferPointer { windowedBuf in
                inReal.withUnsafeMutableBufferPointer { inR in
                    inImag.withUnsafeMutableBufferPointer { inI in
                        outReal.withUnsafeMutableBufferPointer { outR in
                            outImag.withUnsafeMutableBufferPointer { outI in
                                let winPtr = winBuf.baseAddress!
                                let windowedPtr = windowedBuf.baseAddress!
                                vDSP_vmul(sourcePtr + offset, 1, winPtr, 1, windowedPtr, 1, nFFT)

                                windowedPtr.withMemoryRebound(to: DSPComplex.self, capacity: Self.halfN) { complexPtr in
                                    var inSplit = DSPSplitComplex(realp: inR.baseAddress!, imagp: inI.baseAddress!)
                                    vDSP_ctoz(complexPtr, 2, &inSplit, 1, halfN)
                                }

                                vDSP_DFT_Execute(forwardSetup, inR.baseAddress!, inI.baseAddress!, outR.baseAddress!, outI.baseAddress!)

                                // vDSP_DFT_zrop scales forward output by 2x and packs Nyquist Re into imag[0].
                                var half: Float = 0.5
                                vDSP_vsmul(outR.baseAddress!, 1, &half, realDest, 1, dimF)
                                vDSP_vsmul(outI.baseAddress!, 1, &half, imagDest, 1, dimF)
                                imagDest[0] = 0.0
                            }
                        }
                    }
                }
            }
        }
    }

    private func inverseChannel(
        realPlane: UnsafePointer<Float>,
        imagPlane: UnsafePointer<Float>,
        into destination: inout [Float]
    ) {
        let nFFT = vDSP_Length(Self.nFFT)
        let halfN = vDSP_Length(Self.halfN)
        let dimF = Self.dimF
        let copyBytes = dimF * MemoryLayout<Float>.stride
        let tailCount = vDSP_Length(Self.halfN - dimF)
        let hopLength = Self.hopLength
        let dimT = self.dimT
        let chunkSamples = self.chunkSamples
        let pad = Self.halfN

        olaBuffer.withUnsafeMutableBufferPointer { olaBuf in
            inReal.withUnsafeMutableBufferPointer { inR in
                inImag.withUnsafeMutableBufferPointer { inI in
                    outReal.withUnsafeMutableBufferPointer { outR in
                        outImag.withUnsafeMutableBufferPointer { outI in
                            windowed.withUnsafeMutableBufferPointer { windowedBuf in
                                invScaledWindow.withUnsafeBufferPointer { invWinBuf in
                                    invWindowSumCompensate.withUnsafeBufferPointer { invSumBuf in
                                        destination.withUnsafeMutableBufferPointer { dstBuf in
                                            let olaPtr = olaBuf.baseAddress!
                                            let inRPtr = inR.baseAddress!
                                            let inIPtr = inI.baseAddress!
                                            let outRPtr = outR.baseAddress!
                                            let outIPtr = outI.baseAddress!
                                            let windowedPtr = windowedBuf.baseAddress!
                                            let invWinPtr = invWinBuf.baseAddress!
                                            let invSumPtr = invSumBuf.baseAddress!
                                            let dstPtr = dstBuf.baseAddress!

                                            vDSP_vclr(olaPtr, 1, vDSP_Length(paddedLength))
                                            if tailCount > 0 {
                                                vDSP_vclr(inRPtr + dimF, 1, tailCount)
                                                vDSP_vclr(inIPtr + dimF, 1, tailCount)
                                            }

                                            for frame in 0..<dimT {
                                                let planeOffset = frame * dimF
                                                memcpy(inRPtr, realPlane + planeOffset, copyBytes)
                                                memcpy(inIPtr, imagPlane + planeOffset, copyBytes)
                                                inIPtr[0] = 0.0

                                                vDSP_DFT_Execute(inverseSetup, inRPtr, inIPtr, outRPtr, outIPtr)

                                                windowedPtr.withMemoryRebound(to: DSPComplex.self, capacity: Self.halfN) { complexPtr in
                                                    var outSplit = DSPSplitComplex(realp: outRPtr, imagp: outIPtr)
                                                    vDSP_ztoc(&outSplit, 1, complexPtr, 2, halfN)
                                                }

                                                let offset = frame * hopLength
                                                vDSP_vma(
                                                    windowedPtr, 1,
                                                    invWinPtr, 1,
                                                    olaPtr + offset, 1,
                                                    olaPtr + offset, 1,
                                                    nFFT
                                                )
                                            }

                                            vDSP_vmul(
                                                olaPtr + pad, 1,
                                                invSumPtr, 1,
                                                dstPtr, 1,
                                                vDSP_Length(chunkSamples)
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private static func reflectPad(_ input: [Float], length: Int, pad: Int, into output: inout [Float]) {
        let count = min(input.count, length)
        output.withUnsafeMutableBufferPointer { outBuf in
            let outPtr = outBuf.baseAddress!
            guard count > 0 else {
                vDSP_vclr(outPtr, 1, vDSP_Length(length + 2 * pad))
                return
            }

            input.withUnsafeBufferPointer { inBuf in
                let inPtr = inBuf.baseAddress!
                if count == length && length > pad {
                    let padBytes = pad * MemoryLayout<Float>.stride
                    // Center
                    memcpy(outPtr + pad, inPtr, length * MemoryLayout<Float>.stride)
                    // Left reflect pad: [input[pad], ..., input[1]]
                    memcpy(outPtr, inPtr + 1, padBytes)
                    vDSP_vrvrs(outPtr, 1, vDSP_Length(pad))
                    // Right reflect pad: [input[length - 2], ..., input[length - 1 - pad]]
                    let rightOut = outPtr + pad + length
                    memcpy(rightOut, inPtr + (length - 1 - pad), padBytes)
                    vDSP_vrvrs(rightOut, 1, vDSP_Length(pad))
                } else {
                    for i in 0..<pad {
                        let idx = min(max(pad - i, 0), count - 1)
                        outPtr[i] = inPtr[idx]
                    }
                    memcpy(outPtr + pad, inPtr, count * MemoryLayout<Float>.stride)
                    if count < length {
                        vDSP_vclr(outPtr + pad + count, 1, vDSP_Length(length - count))
                    }
                    let rightBase = pad + length
                    for i in 0..<pad {
                        let idx = max(0, min(length - 2 - i, count - 1))
                        outPtr[rightBase + i] = inPtr[idx]
                    }
                }
            }
        }
    }
}
