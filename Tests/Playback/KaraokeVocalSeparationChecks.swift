import Accelerate
import AudioStreaming
import AVFoundation
import CoreML
import Foundation

private struct ReferencePoint: Decodable {
    let channel: Int
    let freq: Int
    let frame: Int
    let value: Float
}

private func rmsError(_ a: [Float], _ b: [Float]) -> Double {
    let count = min(a.count, b.count)
    guard count > 0 else { return 0 }
    var sum: Double = 0
    for i in 0..<count {
        let d = Double(a[i] - b[i])
        sum += d * d
    }
    return sqrt(sum / Double(count))
}

private func loadStereoInterleaved(from url: URL, sampleRate: Double) throws -> (frames: [Float], frameCount: Int) {
    let asset = AVURLAsset(url: url)
    let semaphore = DispatchSemaphore(value: 0)
    var trackResult: AVAssetTrack?
    Task {
        trackResult = try? await asset.loadTracks(withMediaType: .audio).first
        semaphore.signal()
    }
    semaphore.wait()
    guard let track = trackResult else {
        fatalError("No audio track found in \(url.path)")
    }

    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(
        track: track,
        outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
    )
    reader.add(output)
    precondition(reader.startReading(), "Failed to start AVAssetReader for \(url.path)")

    var samples: [Float] = []
    while reader.status == .reading {
        guard let sb = output.copyNextSampleBuffer() else { break }
        defer { CMSampleBufferInvalidate(sb) }
        guard let bb = CMSampleBufferGetDataBuffer(sb) else { continue }
        var lenAtOffset = 0
        var totalLen = 0
        var ptr: UnsafeMutablePointer<Int8>?
        let status = CMBlockBufferGetDataPointer(bb, atOffset: 0, lengthAtOffsetOut: &lenAtOffset, totalLengthOut: &totalLen, dataPointerOut: &ptr)
        guard status == kCMBlockBufferNoErr, let ptr else { continue }
        let byteCount = min(lenAtOffset, totalLen)
        let floatCount = byteCount / MemoryLayout<Float>.stride
        let typed = ptr.withMemoryRebound(to: Float.self, capacity: floatCount) { $0 }
        samples.append(contentsOf: UnsafeBufferPointer(start: typed, count: floatCount))
    }
    return (samples, samples.count / 2)
}

private func waitFor(_ description: String, timeout: TimeInterval = 5.0, _ condition: () -> Bool) {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() && Date() < deadline {
        Thread.sleep(forTimeInterval: 0.01)
    }
    precondition(condition(), "Timed out waiting for: \(description)")
}

@main
struct KaraokeVocalSeparationChecks {
    static func main() async throws {
        // 1. Check vectorized MDXSTFTProcessor round-trip & Debug (-Onone) speed.
        let dimT = MDXSTFTProcessor.defaultDimT
        let stft = try MDXSTFTProcessor(dimT: dimT, compensate: 1.0)
        let tensor = try stft.makeSpectrogramArray()
        let n = stft.chunkSamples

        var left = [Float](repeating: 0, count: n)
        var right = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let t = Double(i) / MDXSTFTProcessor.sampleRate
            left[i] = Float(0.4 * sin(2 * .pi * 440 * t) + 0.25 * sin(2 * .pi * 1200 * t) + 0.15 * sin(2 * .pi * 90 * t))
            right[i] = Float(0.35 * sin(2 * .pi * 440 * t + 0.4) + 0.2 * sin(2 * .pi * 1500 * t) + 0.15 * sin(2 * .pi * 90 * t))
        }

        // Warm once
        try stft.stft(left: left, right: right, into: tensor)
        let _ = try stft.istft(spectrogram: tensor)

        let tSTFT0 = CFAbsoluteTimeGetCurrent()
        try stft.stft(left: left, right: right, into: tensor)
        let stftMS = (CFAbsoluteTimeGetCurrent() - tSTFT0) * 1000.0

        let tISTFT0 = CFAbsoluteTimeGetCurrent()
        let (recL, recR) = try stft.istft(spectrogram: tensor)
        let istftMS = (CFAbsoluteTimeGetCurrent() - tISTFT0) * 1000.0

        let errL = rmsError(left, recL)
        let errR = rmsError(right, recR)
        print(String(format: "STFT round-trip RMS: L=%.6e R=%.6e | Debug timing: stft=%.2f ms, istft=%.2f ms (total=%.2f ms)", errL, errR, stftMS, istftMS, stftMS + istftMS))
        precondition(errL < 1e-4 && errR < 1e-4, "STFT round-trip RMS error too high: L=\(errL), R=\(errR)")

        // 2. Check Float16 padded-stride iSTFT parity (matches Core ML ANE outputs).
        let paddedTStride = 1
        let paddedFStride = dimT + 16
        let f16Tensor = MLMultiArray(
            shape: [1, 4, MDXSTFTProcessor.dimF, dimT],
            dataType: .float16,
            strides: [4 * MDXSTFTProcessor.dimF * paddedFStride, MDXSTFTProcessor.dimF * paddedFStride, paddedFStride, paddedTStride]
        )
        let srcPtr = tensor.dataPointer.assumingMemoryBound(to: Float.self)
        let dstPtr = f16Tensor.dataPointer.assumingMemoryBound(to: Float16.self)
        for ch in 0..<4 {
            for f in 0..<MDXSTFTProcessor.dimF {
                for t in 0..<dimT {
                    dstPtr[ch * MDXSTFTProcessor.dimF * paddedFStride + f * paddedFStride + t] =
                        Float16(srcPtr[ch * MDXSTFTProcessor.dimF * dimT + f * dimT + t])
                }
            }
        }
        let (recF16L, recF16R) = try stft.istft(spectrogram: f16Tensor)
        let f16ErrL = rmsError(left, recF16L)
        let f16ErrR = rmsError(right, recF16R)
        print(String(format: "Float16 padded-stride iSTFT round-trip RMS: L=%.6e R=%.6e", f16ErrL, f16ErrR))
        precondition(f16ErrL < 2e-3 && f16ErrR < 2e-3, "Float16 iSTFT error too high: L=\(f16ErrL), R=\(f16ErrR)")

        // 3. Check zero-phase polyphase 48 kHz -> 44.1 kHz -> 48 kHz resampling + Debug speed.
        let sr48 = 48_000.0
        let count48 = 141_549 // ~2.95s chunk at 48 kHz
        var sig48L = [Float](repeating: 0, count: count48)
        var sig48R = [Float](repeating: 0, count: count48)
        for i in 0..<count48 {
            let t = Double(i) / sr48
            sig48L[i] = Float(0.5 * sin(2 * .pi * 523.25 * t) * exp(-pow((t - 1.2) / 0.25, 2)))
            sig48R[i] = sig48L[i]
        }
        // Warm plan cache
        let _ = MDXSTFTProcessor.resampleZeroPhase(left: sig48L, right: sig48R, fromRate: sr48, toRate: 44_100, targetFrames: n)
        let _ = MDXSTFTProcessor.resampleZeroPhase(left: left, right: right, fromRate: 44_100, toRate: sr48, targetFrames: count48)

        let tDown0 = CFAbsoluteTimeGetCurrent()
        let down = MDXSTFTProcessor.resampleZeroPhase(left: sig48L, right: sig48R, fromRate: sr48, toRate: 44_100, targetFrames: n)
        let downMS = (CFAbsoluteTimeGetCurrent() - tDown0) * 1000.0

        let tUp0 = CFAbsoluteTimeGetCurrent()
        let up = MDXSTFTProcessor.resampleZeroPhase(left: down.left, right: down.right, fromRate: 44_100, toRate: sr48, targetFrames: count48)
        let upMS = (CFAbsoluteTimeGetCurrent() - tUp0) * 1000.0

        var bestLag = 0
        var bestCorr = -Double.infinity
        for lag in -10...10 {
            var corr = 0.0
            for i in 200..<(count48 - 200) {
                corr += Double(sig48L[i]) * Double(up.left[i + lag])
            }
            if corr > bestCorr {
                bestCorr = corr
                bestLag = lag
            }
        }
        let resampleRMS = rmsError(Array(sig48L[200..<(count48 - 200)]), Array(up.left[200..<(count48 - 200)]))
        print(String(format: "Zero-phase polyphase 48k<->44.1k: bestLag=%d RMS=%.6e | Debug timing: down=%.2f ms, up=%.2f ms", bestLag, resampleRMS, downMS, upMS))
        precondition(bestLag == 0, "Expected 0-sample lag, got \(bestLag)")
        precondition(resampleRMS < 1e-3, "Resample RMS error too high: \(resampleRMS)")

        // 4. End-to-end FullTrackVocalSeparator + CoreMLVocalAttenuator on real audio.flac.
        let modelPath = ProcessInfo.processInfo.environment["MELOX_VOCAL_MODEL_PATH"]
            ?? "/tmp/melox-mdx/MDXVocalSeparator.mlmodelc"
        let modelURL = URL(fileURLWithPath: modelPath)
        guard FileManager.default.fileExists(atPath: modelURL.path) else {
            print("NOTE: \(modelURL.path) not present; skipped CoreML & FullTrack checks.")
            print("ALL DSP CHECKS PASSED!")
            return
        }

        VocalSeparatorModelStore.shared.setModelURL(modelURL)
        let audioURL = URL(fileURLWithPath: "/Users/gouzuang/Code/MeloX/vendor/AudioStreaming/Tests/AudioStreamingTests/Fixtures/audio.flac")
        let tempCache = FileManager.default.temporaryDirectory.appending(path: "melox-karaoke-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempCache) }

        let separator = FullTrackVocalSeparator(cacheDirectory: tempCache, modelStore: .shared)
        let source = KaraokeAudioSource(url: audioURL, formatHint: "flac", cacheKey: "fixture-audio-flac")

        // Warm CoreML model first
        try VocalSeparatorModelStore.shared.preload()

        final class ProgressLog: @unchecked Sendable {
            private let lock = NSLock()
            private var items: [Double] = []
            func append(_ value: Double) { lock.withLock { items.append(value) } }
            var values: [Double] { lock.withLock { items } }
        }
        let progressLog = ProgressLog()

        let tSep0 = CFAbsoluteTimeGetCurrent()
        let stem = try await separator.separate(source: source, targetSampleRate: 44_100) { p in
            progressLog.append(p)
        }
        let progressValues = progressLog.values
        let sepMS = (CFAbsoluteTimeGetCurrent() - tSep0) * 1000.0
        print(String(format: "FullTrackVocalSeparator (cold): %.1f ms, frames=%lld, progressCount=%d, final=%.2f", sepMS, stem.frameCount, progressValues.count, progressValues.last ?? -1))
        precondition(stem.frameCount > 44_100, "Stem frame count too small")
        precondition((progressValues.last ?? 0) >= 0.999, "Final progress must reach 1.0")
        for i in 1..<progressValues.count {
            precondition(progressValues[i] + 1e-9 >= progressValues[i - 1], "Progress must be monotonic")
        }

        // Verify instant cache hit
        let tCache0 = CFAbsoluteTimeGetCurrent()
        let cachedStem = try await separator.separate(source: source, targetSampleRate: 44_100) { _ in }
        let cacheMS = (CFAbsoluteTimeGetCurrent() - tCache0) * 1000.0
        print(String(format: "FullTrackVocalSeparator (cache hit): %.2f ms", cacheMS))
        precondition(cachedStem.frameCount == stem.frameCount, "Cache hit frameCount mismatch")
        precondition(cacheMS < 50.0, "Cache hit should be fast, got \(cacheMS) ms")

        // Load ground-truth interleaved PCM from audio.flac
        let (pcm, pcmFrames) = try loadStereoInterleaved(from: audioURL, sampleRate: 44_100)
        print("Loaded audio.flac PCM frames: \(pcmFrames) (stem frames: \(stem.frameCount))")

        // 5a. Offset 0 exact alignment & audio quality checks
        let attenuator = CoreMLVocalAttenuator(modelStore: .shared)
        attenuator.reset(sampleRate: 44_100, channels: 2, startFrameOffset: 0)
        attenuator.setActiveDeck(true)
        attenuator.configure(isEnabled: true, vocalLevel: 1.0)
        let itemID = UUID()
        attenuator.attachFullTrackStem(cachedStem, for: itemID)

        let ingestLen = min(pcmFrames, 8192)
        pcm.withUnsafeBufferPointer { buf in
            attenuator.ingestDecodedFrames(buf.baseAddress!, frameCount: ingestLen, at: 0)
        }
        waitFor("offset-0 lag lock") { attenuator.alignedLagFrames != nil }
        print("Alignment @ offset 0: locked lag = \(attenuator.alignedLagFrames!)")
        precondition(attenuator.alignedLagFrames == 0, "Expected lag == 0 at offset 0, got \(String(describing: attenuator.alignedLagFrames))")

        // Verify vocalLevel = 1.0 passthrough
        var passthrough = Array(pcm.prefix(2048 * 2))
        let expectedPassthrough = passthrough
        passthrough.withUnsafeMutableBufferPointer { buf in
            attenuator.processRenderFrames(buf.baseAddress!, frameCount: 2048, at: 0)
        }
        let passErr = rmsError(expectedPassthrough, passthrough)
        print(String(format: "Full-track vocalLevel=1.0 passthrough RMS: %.6e", passErr))
        precondition(passErr < 1e-6, "vocalLevel=1.0 must be exact passthrough")

        // Verify vocalLevel = 0.0 renders entire song cleanly with fast real-time timing.
        attenuator.configure(isEnabled: true, vocalLevel: 0.0)
        var outFull = pcm
        var renderTimesMS: [Double] = []
        renderTimesMS.reserveCapacity(pcmFrames / 512 + 1)
        var maxJump: Float = 0
        var peakAbs: Float = 0
        var hasNaN = false
        var pos = 0
        let slice = 512
        outFull.withUnsafeMutableBufferPointer { buf in
            while pos < pcmFrames {
                let count = min(slice, pcmFrames - pos)
                let t0 = CFAbsoluteTimeGetCurrent()
                attenuator.processRenderFrames(buf.baseAddress! + pos * 2, frameCount: count, at: Int64(pos))
                renderTimesMS.append((CFAbsoluteTimeGetCurrent() - t0) * 1000.0)
                pos += count
            }
        }
        renderTimesMS.sort()
        let p50RenderMS = renderTimesMS[renderTimesMS.count / 2]
        let p99RenderMS = renderTimesMS[min(renderTimesMS.count - 1, Int(Double(renderTimesMS.count) * 0.99))]
        let maxRenderMS = renderTimesMS.last ?? 0
        for i in 0..<outFull.count {
            let s = outFull[i]
            if !s.isFinite { hasNaN = true }
            let a = abs(s)
            if a > peakAbs { peakAbs = a }
            if i >= 2 {
                let jump = abs(s - outFull[i - 2])
                if jump > maxJump { maxJump = jump }
            }
        }
        let fullDiff = rmsError(pcm, outFull)
        print(String(format: "Full-track vocalLevel=0.0: diffRMS=%.5f, peak=%.4f, maxJump=%.4f, nan/inf=%@, render512 p50=%.3f ms p99=%.3f ms max=%.3f ms", fullDiff, peakAbs, maxJump, hasNaN ? "YES" : "NO", p50RenderMS, p99RenderMS, maxRenderMS))
        precondition(!hasNaN, "Output contains NaN/Inf")
        precondition(peakAbs <= 1.0, "Output exceeded 1.0: \(peakAbs)")
        precondition(fullDiff > 1e-4, "Expected vocal attenuation to modify audio")
        precondition(p99RenderMS < 0.5, "p99 render time for 512 frames too high: \(p99RenderMS) ms")

        // 5b. Simulated seek to frame 44100 (1.0 s)
        let seekOffset: Int64 = 44_100
        attenuator.reset(sampleRate: 44_100, channels: 2, startFrameOffset: seekOffset)
        precondition(attenuator.hasFullTrackStem(for: itemID), "Full-track stem must persist across seek reset")
        pcm.withUnsafeBufferPointer { buf in
            let count = min(8192, pcmFrames - Int(seekOffset))
            attenuator.ingestDecodedFrames(buf.baseAddress! + Int(seekOffset) * 2, frameCount: count, at: seekOffset)
        }
        waitFor("seek lag lock") { attenuator.alignedLagFrames != nil }
        print("Alignment @ seek 44100: locked lag = \(attenuator.alignedLagFrames!)")
        precondition(attenuator.alignedLagFrames == 0, "Expected lag == 0 after seek, got \(String(describing: attenuator.alignedLagFrames))")

        // 5c. Synthetic +528 priming shift (live stream skipped 528 samples -> stemFrame = frame + 528)
        let shiftPos = 44_100
        let shift = 528
        attenuator.reset(sampleRate: 44_100, channels: 2, startFrameOffset: Int64(shiftPos))
        pcm.withUnsafeBufferPointer { buf in
            let count = min(8192, pcmFrames - (shiftPos + shift))
            attenuator.ingestDecodedFrames(buf.baseAddress! + (shiftPos + shift) * 2, frameCount: count, at: Int64(shiftPos))
        }
        waitFor("+528 shift lag lock") { attenuator.alignedLagFrames != nil }
        print("Alignment @ +528 shift: locked lag = \(attenuator.alignedLagFrames!)")
        precondition(attenuator.alignedLagFrames == Int64(shift), "Expected lag == \(shift), got \(String(describing: attenuator.alignedLagFrames))")

        // 5d. Synthetic -528 priming shift (live stream prepended 528 samples -> stemFrame = frame - 528)
        attenuator.reset(sampleRate: 44_100, channels: 2, startFrameOffset: Int64(shiftPos))
        pcm.withUnsafeBufferPointer { buf in
            let count = min(8192, pcmFrames - (shiftPos - shift))
            attenuator.ingestDecodedFrames(buf.baseAddress! + (shiftPos - shift) * 2, frameCount: count, at: Int64(shiftPos))
        }
        waitFor("-528 shift lag lock") { attenuator.alignedLagFrames != nil }
        print("Alignment @ -528 shift: locked lag = \(attenuator.alignedLagFrames!)")
        precondition(attenuator.alignedLagFrames == Int64(-shift), "Expected lag == \(-shift), got \(String(describing: attenuator.alignedLagFrames))")

        print("ALL KARAOKE CHECKS PASSED!")
    }
}
