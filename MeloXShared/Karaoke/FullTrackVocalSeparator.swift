import Accelerate
import AVFoundation
import CoreMedia
import CryptoKit
import Darwin
import Foundation

nonisolated enum FullTrackVocalSeparationError: Error {
    case invalidRemoteResponse
    case audioTrackMissing
    case readerCouldNotStart(Error?)
    case readerFailed(Error?)
    case invalidAudioBuffer
    case invalidStemFile
    case ioFailed
}

/// Memory-mapped read-only full-track vocal stem file (`.mxk`).
///
/// Layout:
/// - 32-byte header:
///   - `0..<4`:  `magic: UInt32` (`0x4D584B31`, `"MXK1"`)
///   - `4..<8`:  `version: UInt32` (`1`)
///   - `8..<16`: `sampleRate: Double`
///   - `16..<24`: `frameCount: Int64`
///   - `24..<28`: `channels: UInt32` (`2`)
///   - `28..<32`: `reserved: UInt32` (`0`)
/// - Payload starting at byte 32:
///   - `frameCount` interleaved frames of 3 `Int16`s: `[vocL, vocR, mixMono]`.
nonisolated final class KaraokeFullTrackStem: @unchecked Sendable {
    static let magic: UInt32 = 0x4D584B31 // "MXK1"
    static let version: UInt32 = 1
    static let headerSize = 32
    static let shortsPerFrame = 3
    static let bytesPerFrame = shortsPerFrame * MemoryLayout<Int16>.stride // 6 bytes
    static let invInt16Scale: Float = 1.0 / 32767.0

    let fileURL: URL
    let sampleRate: Double
    let frameCount: Int64
    let framesPointer: UnsafePointer<Int16>

    private let mappedAddress: UnsafeMutableRawPointer
    private let mappedLength: Int

    init(fileURL: URL) throws {
        let fd = open(fileURL.path, O_RDONLY)
        guard fd >= 0 else {
            throw FullTrackVocalSeparationError.invalidStemFile
        }
        defer { close(fd) }

        var st = stat()
        guard fstat(fd, &st) == 0 else {
            throw FullTrackVocalSeparationError.invalidStemFile
        }
        let fileSize = Int(st.st_size)
        guard fileSize >= Self.headerSize else {
            throw FullTrackVocalSeparationError.invalidStemFile
        }

        guard let addr = mmap(nil, fileSize, PROT_READ, MAP_PRIVATE, fd, 0),
              addr != MAP_FAILED else {
            throw FullTrackVocalSeparationError.invalidStemFile
        }

        let header = Self.readHeader(from: UnsafeRawPointer(addr))
        guard header.magic == Self.magic,
              header.version == Self.version,
              header.channels == 2,
              header.sampleRate > 0,
              header.frameCount >= 0 else {
            munmap(addr, fileSize)
            throw FullTrackVocalSeparationError.invalidStemFile
        }

        let (payloadBytes, overflow) = Int(header.frameCount).multipliedReportingOverflow(by: Self.bytesPerFrame)
        guard !overflow, fileSize >= Self.headerSize + payloadBytes else {
            munmap(addr, fileSize)
            throw FullTrackVocalSeparationError.invalidStemFile
        }

        self.fileURL = fileURL
        self.sampleRate = header.sampleRate
        self.frameCount = header.frameCount
        self.mappedAddress = addr
        self.mappedLength = fileSize
        self.framesPointer = UnsafePointer(addr.advanced(by: Self.headerSize).assumingMemoryBound(to: Int16.self))
    }

    deinit {
        munmap(mappedAddress, mappedLength)
    }

    func copyMonoMix(from startFrame: Int64, count: Int, into destination: UnsafeMutablePointer<Float>) {
        guard count > 0 else { return }
        let scale = Self.invInt16Scale
        let total = frameCount
        let ptr = framesPointer

        for i in 0..<count {
            let f = startFrame + Int64(i)
            if f >= 0 && f < total {
                destination[i] = Float(ptr[Int(f) * Self.shortsPerFrame + 2]) * scale
            } else {
                destination[i] = 0
            }
        }
    }

    static func validateFile(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let headerData = try? handle.read(upToCount: headerSize), headerData.count == headerSize else {
            return false
        }
        let header = headerData.withUnsafeBytes { readHeader(from: $0.baseAddress!) }
        guard header.magic == magic,
              header.version == version,
              header.channels == 2,
              header.sampleRate > 0,
              header.frameCount > 0 else {
            return false
        }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else {
            return false
        }
        let (payloadBytes, overflow) = header.frameCount.multipliedReportingOverflow(by: Int64(bytesPerFrame))
        guard !overflow else { return false }
        return size.int64Value >= Int64(headerSize) + payloadBytes
    }

    fileprivate struct Header {
        let magic: UInt32
        let version: UInt32
        let sampleRate: Double
        let frameCount: Int64
        let channels: UInt32
        let reserved: UInt32
    }

    fileprivate static func readHeader(from raw: UnsafeRawPointer) -> Header {
        let magic = raw.loadUnaligned(fromByteOffset: 0, as: UInt32.self).littleEndian
        let version = raw.loadUnaligned(fromByteOffset: 4, as: UInt32.self).littleEndian
        let srBits = raw.loadUnaligned(fromByteOffset: 8, as: UInt64.self).littleEndian
        let frameCount = Int64(bitPattern: raw.loadUnaligned(fromByteOffset: 16, as: UInt64.self).littleEndian)
        let channels = raw.loadUnaligned(fromByteOffset: 24, as: UInt32.self).littleEndian
        let reserved = raw.loadUnaligned(fromByteOffset: 28, as: UInt32.self).littleEndian
        return Header(
            magic: magic,
            version: version,
            sampleRate: Double(bitPattern: srBits),
            frameCount: frameCount,
            channels: channels,
            reserved: reserved
        )
    }

    fileprivate static func encodeHeader(sampleRate: Double, frameCount: Int64) -> Data {
        var data = Data(count: headerSize)
        data.withUnsafeMutableBytes { buf in
            buf.storeBytes(of: magic.littleEndian, toByteOffset: 0, as: UInt32.self)
            buf.storeBytes(of: version.littleEndian, toByteOffset: 4, as: UInt32.self)
            buf.storeBytes(of: sampleRate.bitPattern.littleEndian, toByteOffset: 8, as: UInt64.self)
            buf.storeBytes(of: UInt64(bitPattern: frameCount).littleEndian, toByteOffset: 16, as: UInt64.self)
            buf.storeBytes(of: UInt32(2).littleEndian, toByteOffset: 24, as: UInt32.self)
            buf.storeBytes(of: UInt32(0).littleEndian, toByteOffset: 28, as: UInt32.self)
        }
        return data
    }
}

/// Offline streaming single-pass full-track vocal separator with bounded LRU
/// disk cache (`Caches/MeloX/Karaoke/`). Keeps peak memory low (~8 MB) while
/// producing a memory-mapped `.mxk` stem for instant zero-stall playback & seek.
actor FullTrackVocalSeparator {
    static let shared = FullTrackVocalSeparator()

    private static let maxCachedStems = 4
    private static let maxCacheBytes: Int64 = 260 * 1024 * 1024

    private let cacheDirectory: URL
    private let stagingDirectory: URL
    private let modelStore: VocalSeparatorModelStore
    private var inFlightTasks: [String: Task<KaraokeFullTrackStem, Error>] = [:]
    private var inFlightWaiters: [String: Int] = [:]

    init(
        cacheDirectory: URL? = nil,
        modelStore: VocalSeparatorModelStore = .shared
    ) {
        let baseDir = cacheDirectory ?? {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            return caches.appending(path: "MeloX/Karaoke", directoryHint: .isDirectory)
        }()
        self.cacheDirectory = baseDir
        self.stagingDirectory = baseDir.appending(path: "Staging", directoryHint: .isDirectory)
        self.modelStore = modelStore
    }

    func separate(
        source: KaraokeAudioSource,
        targetSampleRate: Double,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> KaraokeFullTrackStem {
        let resolvedRate = targetSampleRate > 0 ? targetSampleRate : MDXSTFTProcessor.sampleRate
        let filename = Self.cacheFilename(for: source.cacheKey, sampleRate: resolvedRate)
        let finalURL = cacheDirectory.appending(path: filename, directoryHint: .notDirectory)

        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)

        if KaraokeFullTrackStem.validateFile(at: finalURL) {
            try? FileManager.default.setAttributes(
                [.modificationDate: Date()],
                ofItemAtPath: finalURL.path
            )
            onProgress(1.0)
            return try KaraokeFullTrackStem(fileURL: finalURL)
        } else if FileManager.default.fileExists(atPath: finalURL.path) {
            try? FileManager.default.removeItem(at: finalURL)
        }

        // Deduplicate concurrent separations for the exact same cache key.
        if let existing = inFlightTasks[filename] {
            inFlightWaiters[filename, default: 0] += 1
            return try await awaitDeduplicated(key: filename, task: existing)
        }

        let cacheDir = cacheDirectory
        let stageDir = stagingDirectory
        let store = modelStore
        let task = Task.detached(priority: .userInitiated) { [source, resolvedRate, finalURL, cacheDir, stageDir, store, onProgress] () throws -> KaraokeFullTrackStem in
            try await Self.performSeparation(
                source: source,
                targetSampleRate: resolvedRate,
                finalURL: finalURL,
                cacheDirectory: cacheDir,
                stagingDirectory: stageDir,
                modelStore: store,
                onProgress: onProgress
            )
        }
        inFlightTasks[filename] = task
        inFlightWaiters[filename] = 1
        return try await awaitDeduplicated(key: filename, task: task)
    }

    private func awaitDeduplicated(key: String, task: Task<KaraokeFullTrackStem, Error>) async throws -> KaraokeFullTrackStem {
        defer {
            let remaining = (inFlightWaiters[key] ?? 1) - 1
            if remaining <= 0 {
                inFlightWaiters.removeValue(forKey: key)
                inFlightTasks.removeValue(forKey: key)
                task.cancel()
            } else {
                inFlightWaiters[key] = remaining
            }
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            Task { await self.cancelIfLastWaiter(key: key) }
        }
    }

    private func cancelIfLastWaiter(key: String) {
        if (inFlightWaiters[key] ?? 0) <= 1 {
            inFlightTasks[key]?.cancel()
        }
    }

    // MARK: - Core Separation Pipeline

    private static func performSeparation(
        source: KaraokeAudioSource,
        targetSampleRate: Double,
        finalURL: URL,
        cacheDirectory: URL,
        stagingDirectory: URL,
        modelStore: VocalSeparatorModelStore,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> KaraokeFullTrackStem {
        // Keep folder grant alive for local security-scoped files.
        let _folderAccess = source.folderAccess
        _ = _folderAccess

        try Task.checkCancellation()
        cleanupTemporaryFiles(in: cacheDirectory, stagingDirectory: stagingDirectory)
        onProgress(0.0)

        let localURL: URL
        var stagedURLToDelete: URL?
        let baseProgress: Double
        if source.url.isFileURL {
            localURL = source.url
            baseProgress = 0.02
            onProgress(baseProgress)
        } else {
            let downloaded = try await downloadRemoteAudio(
                source: source,
                stagingDirectory: stagingDirectory,
                onProgress: { dlProgress in
                    onProgress(min(0.15, max(0.0, dlProgress * 0.15)))
                }
            )
            localURL = downloaded
            stagedURLToDelete = downloaded
            baseProgress = 0.15
            onProgress(baseProgress)
        }
        defer {
            if let stagedURLToDelete {
                try? FileManager.default.removeItem(at: stagedURLToDelete)
            }
        }

        try Task.checkCancellation()

        let asset = AVURLAsset(url: localURL)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard let audioTrack = tracks.first else {
            throw FullTrackVocalSeparationError.audioTrackMissing
        }
        let durationCM = try await asset.load(.duration)
        let durationSeconds = durationCM.isNumeric && durationCM.seconds.isFinite && durationCM.seconds > 0
            ? durationCM.seconds
            : 0
        let estimatedFrames = durationSeconds > 0
            ? max(1, Int64((durationSeconds * targetSampleRate).rounded()))
            : Int64(0)

        let reader = try AVAssetReader(asset: asset)
        let outputSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: targetSampleRate,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let trackOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: outputSettings)
        trackOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(trackOutput) else {
            throw FullTrackVocalSeparationError.invalidAudioBuffer
        }
        reader.add(trackOutput)
        guard reader.startReading() else {
            throw FullTrackVocalSeparationError.readerCouldNotStart(reader.error)
        }
        defer {
            if reader.status == .reading {
                reader.cancelReading()
            }
        }

        let dimT = try modelStore.dimT()
        let stft = try MDXSTFTProcessor(dimT: dimT)
        let inputTensor = try stft.makeSpectrogramArray()

        let chunkFrames = max(1, Int((Double(stft.chunkSamples) * targetSampleRate / MDXSTFTProcessor.sampleRate).rounded()))
        let overlap = chunkFrames / 4
        let step = max(1, chunkFrames - overlap)

        // Precompute raised-cosine crossfade curves.
        var fadeIn = [Float](repeating: 0, count: overlap)
        var fadeOut = [Float](repeating: 0, count: overlap)
        let denom = Float(max(overlap, 1))
        for i in 0..<overlap {
            let w = 0.5 * (1.0 - cos(Float.pi * Float(i) / denom))
            fadeIn[i] = w
            fadeOut[i] = 1.0 - w
        }

        // Open temp stem file and reserve 32-byte header.
        let tmpURL = cacheDirectory.appending(
            path: "\(finalURL.deletingPathExtension().lastPathComponent).\(UUID().uuidString).tmp",
            directoryHint: .notDirectory
        )
        FileManager.default.createFile(atPath: tmpURL.path, contents: nil)
        guard let writeHandle = try? FileHandle(forWritingTo: tmpURL) else {
            try? FileManager.default.removeItem(at: tmpURL)
            throw FullTrackVocalSeparationError.ioFailed
        }
        var didMoveTemp = false
        defer {
            try? writeHandle.close()
            if !didMoveTemp {
                try? FileManager.default.removeItem(at: tmpURL)
            }
        }
        try writeHandle.write(contentsOf: Data(count: KaraokeFullTrackStem.headerSize))

        // Rolling stereo input buffers + overlap tail buffers.
        var inMixL = [Float]()
        var inMixR = [Float]()
        inMixL.reserveCapacity(chunkFrames * 2)
        inMixR.reserveCapacity(chunkFrames * 2)
        var inputReadIndex = 0

        var pendingVocL = [Float](repeating: 0, count: overlap)
        var pendingVocR = [Float](repeating: 0, count: overlap)
        var pendingMixMono = [Float](repeating: 0, count: overlap)
        var hasPending = false

        // Reusable chunk scratch buffers.
        var chunkMixL = [Float](repeating: 0, count: chunkFrames)
        var chunkMixR = [Float](repeating: 0, count: chunkFrames)
        var chunkMixMono = [Float](repeating: 0, count: chunkFrames)
        var blendedL = [Float](repeating: 0, count: overlap)
        var blendedR = [Float](repeating: 0, count: overlap)
        var tempScaledA = [Float](repeating: 0, count: overlap)
        var tempScaledB = [Float](repeating: 0, count: overlap)
        var writeFloats = [Float](repeating: 0, count: chunkFrames * KaraokeFullTrackStem.shortsPerFrame)
        var writeShorts = [Int16](repeating: 0, count: chunkFrames * KaraokeFullTrackStem.shortsPerFrame)
        var totalFramesWritten: Int64 = 0
        var lastReportedProgress = baseProgress

        func compactInputIfNeeded() {
            if inputReadIndex > 0 && (inputReadIndex >= chunkFrames || inputReadIndex * 2 >= inMixL.count) {
                let remaining = inMixL.count - inputReadIndex
                if remaining > 0 {
                    inMixL.removeSubrange(0..<inputReadIndex)
                    inMixR.removeSubrange(0..<inputReadIndex)
                } else {
                    inMixL.removeAll(keepingCapacity: true)
                    inMixR.removeAll(keepingCapacity: true)
                }
                inputReadIndex = 0
            }
        }

        func appendPCMFrames(
            vocLPtr: UnsafePointer<Float>,
            vocRPtr: UnsafePointer<Float>,
            mixMonoPtr: UnsafePointer<Float>,
            count: Int
        ) throws {
            guard count > 0 else { return }
            let totalSamples = count * KaraokeFullTrackStem.shortsPerFrame
            writeFloats.withUnsafeMutableBufferPointer { floatBuf in
                writeShorts.withUnsafeMutableBufferPointer { shortBuf in
                    let fPtr = floatBuf.baseAddress!
                    let sPtr = shortBuf.baseAddress!
                    for i in 0..<count {
                        let base = i * 3
                        fPtr[base] = vocLPtr[i]
                        fPtr[base + 1] = vocRPtr[i]
                        fPtr[base + 2] = mixMonoPtr[i]
                    }
                    var minVal: Float = -1.0
                    var maxVal: Float = 1.0
                    var scale: Float = 32767.0
                    let n = vDSP_Length(totalSamples)
                    vDSP_vclip(fPtr, 1, &minVal, &maxVal, fPtr, 1, n)
                    vDSP_vsmul(fPtr, 1, &scale, fPtr, 1, n)
                    vDSP_vfix16(fPtr, 1, sPtr, 1, n)
                }
            }
            let byteCount = totalSamples * MemoryLayout<Int16>.stride
            try writeShorts.withUnsafeBufferPointer { shortBuf in
                let data = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: shortBuf.baseAddress!), count: byteCount, deallocator: .none)
                try writeHandle.write(contentsOf: data)
            }
            totalFramesWritten += Int64(count)
        }

        func processAvailableChunks(isEOF: Bool) throws {
            while true {
                let available = inMixL.count - inputReadIndex
                if !isEOF && available < chunkFrames { break }
                if available <= 0 { break }

                try Task.checkCancellation()

                let validCount = min(available, chunkFrames)
                let isFinalChunk = isEOF && available <= chunkFrames

                inMixL.withUnsafeBufferPointer { srcL in
                    inMixR.withUnsafeBufferPointer { srcR in
                        chunkMixL.withUnsafeMutableBufferPointer { dstL in
                            chunkMixR.withUnsafeMutableBufferPointer { dstR in
                                let bytes = validCount * MemoryLayout<Float>.stride
                                memcpy(dstL.baseAddress!, srcL.baseAddress! + inputReadIndex, bytes)
                                memcpy(dstR.baseAddress!, srcR.baseAddress! + inputReadIndex, bytes)
                                if validCount < chunkFrames {
                                    vDSP_vclr(dstL.baseAddress! + validCount, 1, vDSP_Length(chunkFrames - validCount))
                                    vDSP_vclr(dstR.baseAddress! + validCount, 1, vDSP_Length(chunkFrames - validCount))
                                }
                            }
                        }
                    }
                }

                // Compute mono mix of this chunk for later cross-correlation alignment.
                chunkMixL.withUnsafeBufferPointer { lBuf in
                    chunkMixR.withUnsafeBufferPointer { rBuf in
                        chunkMixMono.withUnsafeMutableBufferPointer { mBuf in
                            var half: Float = 0.5
                            vDSP_vadd(lBuf.baseAddress!, 1, rBuf.baseAddress!, 1, mBuf.baseAddress!, 1, vDSP_Length(chunkFrames))
                            vDSP_vsmul(mBuf.baseAddress!, 1, &half, mBuf.baseAddress!, 1, vDSP_Length(chunkFrames))
                        }
                    }
                }

                // Run CoreML MDX-Net separation.
                let (inL, inR) = MDXSTFTProcessor.resampleZeroPhase(
                    left: chunkMixL,
                    right: chunkMixR,
                    fromRate: targetSampleRate,
                    toRate: MDXSTFTProcessor.sampleRate,
                    targetFrames: stft.chunkSamples
                )
                try stft.stft(left: inL, right: inR, into: inputTensor)
                let vocalSpec = try modelStore.predict(spectrogram: inputTensor)
                let (vocL44, vocR44) = try stft.istft(spectrogram: vocalSpec)
                let (vocL, vocR) = MDXSTFTProcessor.resampleZeroPhase(
                    left: vocL44,
                    right: vocR44,
                    fromRate: MDXSTFTProcessor.sampleRate,
                    toRate: targetSampleRate,
                    targetFrames: chunkFrames
                )

                // Overlap-add and stream finalized frames straight to disk.
                try vocL.withUnsafeBufferPointer { vocLBuf in
                    try vocR.withUnsafeBufferPointer { vocRBuf in
                        try chunkMixMono.withUnsafeBufferPointer { mixMBuf in
                            let vLPtr = vocLBuf.baseAddress!
                            let vRPtr = vocRBuf.baseAddress!
                            let mPtr = mixMBuf.baseAddress!

                            if !hasPending {
                                if isFinalChunk {
                                    try appendPCMFrames(vocLPtr: vLPtr, vocRPtr: vRPtr, mixMonoPtr: mPtr, count: validCount)
                                } else {
                                    try appendPCMFrames(vocLPtr: vLPtr, vocRPtr: vRPtr, mixMonoPtr: mPtr, count: step)
                                    let tailBytes = overlap * MemoryLayout<Float>.stride
                                    pendingVocL.withUnsafeMutableBufferPointer { _ = memcpy($0.baseAddress!, vLPtr + step, tailBytes) }
                                    pendingVocR.withUnsafeMutableBufferPointer { _ = memcpy($0.baseAddress!, vRPtr + step, tailBytes) }
                                    pendingMixMono.withUnsafeMutableBufferPointer { _ = memcpy($0.baseAddress!, mPtr + step, tailBytes) }
                                    hasPending = true
                                }
                            } else {
                                let blendCount = min(overlap, validCount)
                                let bLen = vDSP_Length(blendCount)
                                pendingVocL.withUnsafeBufferPointer { pL in
                                    pendingVocR.withUnsafeBufferPointer { pR in
                                        fadeOut.withUnsafeBufferPointer { fOut in
                                            fadeIn.withUnsafeBufferPointer { fIn in
                                                tempScaledA.withUnsafeMutableBufferPointer { tA in
                                                    tempScaledB.withUnsafeMutableBufferPointer { tB in
                                                        blendedL.withUnsafeMutableBufferPointer { bL in
                                                            blendedR.withUnsafeMutableBufferPointer { bR in
                                                                vDSP_vmul(pL.baseAddress!, 1, fOut.baseAddress!, 1, tA.baseAddress!, 1, bLen)
                                                                vDSP_vmul(vLPtr, 1, fIn.baseAddress!, 1, tB.baseAddress!, 1, bLen)
                                                                vDSP_vadd(tA.baseAddress!, 1, tB.baseAddress!, 1, bL.baseAddress!, 1, bLen)

                                                                vDSP_vmul(pR.baseAddress!, 1, fOut.baseAddress!, 1, tA.baseAddress!, 1, bLen)
                                                                vDSP_vmul(vRPtr, 1, fIn.baseAddress!, 1, tB.baseAddress!, 1, bLen)
                                                                vDSP_vadd(tA.baseAddress!, 1, tB.baseAddress!, 1, bR.baseAddress!, 1, bLen)
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                try blendedL.withUnsafeBufferPointer { bL in
                                    try blendedR.withUnsafeBufferPointer { bR in
                                        try pendingMixMono.withUnsafeBufferPointer { pM in
                                            try appendPCMFrames(vocLPtr: bL.baseAddress!, vocRPtr: bR.baseAddress!, mixMonoPtr: pM.baseAddress!, count: blendCount)
                                        }
                                    }
                                }

                                if isFinalChunk {
                                    if validCount > blendCount {
                                        let tail = validCount - blendCount
                                        try appendPCMFrames(
                                            vocLPtr: vLPtr + blendCount,
                                            vocRPtr: vRPtr + blendCount,
                                            mixMonoPtr: mPtr + blendCount,
                                            count: tail
                                        )
                                    }
                                } else {
                                    let middleCount = step - overlap
                                    if middleCount > 0 {
                                        try appendPCMFrames(
                                            vocLPtr: vLPtr + overlap,
                                            vocRPtr: vRPtr + overlap,
                                            mixMonoPtr: mPtr + overlap,
                                            count: middleCount
                                        )
                                    }
                                    let tailBytes = overlap * MemoryLayout<Float>.stride
                                    pendingVocL.withUnsafeMutableBufferPointer { _ = memcpy($0.baseAddress!, vLPtr + step, tailBytes) }
                                    pendingVocR.withUnsafeMutableBufferPointer { _ = memcpy($0.baseAddress!, vRPtr + step, tailBytes) }
                                    pendingMixMono.withUnsafeMutableBufferPointer { _ = memcpy($0.baseAddress!, mPtr + step, tailBytes) }
                                }
                            }
                        }
                    }
                }

                if isFinalChunk {
                    inputReadIndex = inMixL.count
                    break
                } else {
                    inputReadIndex += step
                    compactInputIfNeeded()
                }

                if estimatedFrames > 0 {
                    let frac = min(0.99, Double(totalFramesWritten) / Double(estimatedFrames))
                    let mapped = baseProgress + frac * (1.0 - baseProgress)
                    if mapped - lastReportedProgress >= 0.02 {
                        lastReportedProgress = mapped
                        onProgress(mapped)
                    }
                }
            }
        }

        // Read PCM chunks from AVAssetReader.
        var deinterleaveL = [Float]()
        var deinterleaveR = [Float]()
        while reader.status == .reading {
            try Task.checkCancellation()
            guard let sampleBuffer = trackOutput.copyNextSampleBuffer() else { break }
            defer { CMSampleBufferInvalidate(sampleBuffer) }

            let numFrames = CMSampleBufferGetNumSamples(sampleBuffer)
            guard numFrames > 0, let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }

            var lengthAtOffset = 0
            var totalLength = 0
            var dataPointer: UnsafeMutablePointer<Int8>?
            let status = CMBlockBufferGetDataPointer(
                blockBuffer,
                atOffset: 0,
                lengthAtOffsetOut: &lengthAtOffset,
                totalLengthOut: &totalLength,
                dataPointerOut: &dataPointer
            )
            guard status == kCMBlockBufferNoErr, let dataPointer else {
                throw FullTrackVocalSeparationError.invalidAudioBuffer
            }

            let availableBytes = min(lengthAtOffset, totalLength)
            let sampleFrames = min(numFrames, availableBytes / (2 * MemoryLayout<Float>.stride))
            guard sampleFrames > 0 else { continue }

            if deinterleaveL.count < sampleFrames {
                deinterleaveL = [Float](repeating: 0, count: sampleFrames)
                deinterleaveR = [Float](repeating: 0, count: sampleFrames)
            }
            dataPointer.withMemoryRebound(to: DSPComplex.self, capacity: sampleFrames) { complexPtr in
                deinterleaveL.withUnsafeMutableBufferPointer { lBuf in
                    deinterleaveR.withUnsafeMutableBufferPointer { rBuf in
                        var split = DSPSplitComplex(realp: lBuf.baseAddress!, imagp: rBuf.baseAddress!)
                        vDSP_ctoz(complexPtr, 2, &split, 1, vDSP_Length(sampleFrames))
                    }
                }
            }
            inMixL.append(contentsOf: deinterleaveL.prefix(sampleFrames))
            inMixR.append(contentsOf: deinterleaveR.prefix(sampleFrames))

            try processAvailableChunks(isEOF: false)
        }

        if reader.status == .failed {
            throw FullTrackVocalSeparationError.readerFailed(reader.error)
        }
        try processAvailableChunks(isEOF: true)

        guard totalFramesWritten > 0 else {
            throw FullTrackVocalSeparationError.invalidAudioBuffer
        }

        // Write finalized header at offset 0.
        try writeHandle.seek(toOffset: 0)
        try writeHandle.write(contentsOf: KaraokeFullTrackStem.encodeHeader(sampleRate: targetSampleRate, frameCount: totalFramesWritten))
        try writeHandle.synchronize()
        try writeHandle.close()

        pruneCache(in: cacheDirectory, preserving: nil)
        if FileManager.default.fileExists(atPath: finalURL.path) {
            try? FileManager.default.removeItem(at: finalURL)
        }
        try FileManager.default.moveItem(at: tmpURL, to: finalURL)
        didMoveTemp = true

        // Enforce cap again including the newly written stem.
        pruneCache(in: cacheDirectory, preserving: finalURL)
        onProgress(1.0)
        return try KaraokeFullTrackStem(fileURL: finalURL)
    }

    // MARK: - Remote Staging & Cache Helpers

    private static func downloadRemoteAudio(
        source: KaraokeAudioSource,
        stagingDirectory: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        try FileManager.default.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)

        var request = URLRequest(url: source.url)
        for (key, value) in source.headers {
            request.setValue(value, forHTTPHeaderField: key)
        }

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw FullTrackVocalSeparationError.invalidRemoteResponse
        }

        let expectedLength = response.expectedContentLength > 0 ? response.expectedContentLength : 0
        let rawExt = resolvedExtension(source: source, response: response)
        let tempFile = stagingDirectory.appending(
            path: rawExt.isEmpty ? UUID().uuidString : "\(UUID().uuidString).\(rawExt)",
            directoryHint: .notDirectory
        )
        FileManager.default.createFile(atPath: tempFile.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: tempFile) else {
            try? FileManager.default.removeItem(at: tempFile)
            throw FullTrackVocalSeparationError.ioFailed
        }

        var finished = false
        defer {
            try? handle.close()
            if !finished {
                try? FileManager.default.removeItem(at: tempFile)
            }
        }

        var chunk = Data()
        chunk.reserveCapacity(64 * 1024)
        var headMagic = Data()
        var received: Int64 = 0
        var lastProgress = 0.0

        for try await byte in bytes {
            chunk.append(byte)
            if headMagic.count < 12 { headMagic.append(byte) }
            received += 1
            if chunk.count >= 64 * 1024 {
                try Task.checkCancellation()
                try handle.write(contentsOf: chunk)
                chunk.removeAll(keepingCapacity: true)
                if expectedLength > 0 {
                    let p = min(1.0, Double(received) / Double(expectedLength))
                    if p - lastProgress >= 0.05 {
                        lastProgress = p
                        onProgress(p)
                    }
                }
            }
        }
        if !chunk.isEmpty {
            try handle.write(contentsOf: chunk)
        }
        try handle.close()

        var outputURL = tempFile
        if rawExt.isEmpty, let sniffed = sniffAudioExtension(headMagic) {
            let renamed = tempFile.appendingPathExtension(sniffed)
            try FileManager.default.moveItem(at: tempFile, to: renamed)
            outputURL = renamed
        }
        finished = true
        onProgress(1.0)
        return outputURL
    }

    private static func resolvedExtension(source: KaraokeAudioSource, response: URLResponse) -> String {
        let candidates: [String] = [
            source.formatHint ?? "",
            source.url.pathExtension,
            response.suggestedFilename.map { URL(fileURLWithPath: $0).pathExtension } ?? "",
            mimeExtension(response.mimeType),
        ]
        let known: Set<String> = ["mp3", "flac", "m4a", "aac", "wav", "alac", "mp4", "ogg", "caf", "aiff"]
        for raw in candidates {
            let ext = raw.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            if known.contains(ext) { return ext }
        }
        return ""
    }

    private static func mimeExtension(_ mime: String?) -> String {
        guard let mime = mime?.lowercased() else { return "" }
        if mime.contains("flac") { return "flac" }
        if mime.contains("mpeg") || mime.contains("mp3") { return "mp3" }
        if mime.contains("mp4") || mime.contains("m4a") { return "m4a" }
        if mime.contains("aac") { return "aac" }
        if mime.contains("wav") { return "wav" }
        if mime.contains("aiff") { return "aiff" }
        return ""
    }

    private static func sniffAudioExtension(_ header: Data) -> String? {
        guard header.count >= 4 else { return nil }
        let b = Array(header)
        if b[0] == 0x66 && b[1] == 0x4C && b[2] == 0x61 && b[3] == 0x43 { return "flac" } // fLaC
        if b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33 { return "mp3" } // ID3
        if b[0] == 0xFF && (b[1] & 0xE0) == 0xE0 { return "mp3" } // MPEG sync
        if b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 { return "wav" } // RIFF
        if b.count >= 8 && b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70 { return "m4a" } // ftyp
        return nil
    }

    private static func cacheFilename(for cacheKey: String, sampleRate: Double) -> String {
        let seed = "\(cacheKey)|sr=\(Int(sampleRate.rounded()))|v1"
        let digest = SHA256.hash(data: Data(seed.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "\(hex).mxk"
    }

    private static func cleanupTemporaryFiles(in cacheDirectory: URL, stagingDirectory: URL) {
        let fm = FileManager.default
        if let items = try? fm.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil) {
            for item in items where item.pathExtension == "tmp" {
                try? fm.removeItem(at: item)
            }
        }
        if let staged = try? fm.contentsOfDirectory(at: stagingDirectory, includingPropertiesForKeys: [.contentModificationDateKey]) {
            let cutoff = Date().addingTimeInterval(-3600)
            for item in staged {
                let mtime = (try? item.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                if mtime < cutoff {
                    try? fm.removeItem(at: item)
                }
            }
        }
    }

    private static func pruneCache(in cacheDirectory: URL, preserving: URL?) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]
        ) else { return }

        struct Entry {
            let url: URL
            let date: Date
            let size: Int64
        }

        var entries: [Entry] = []
        for url in urls where url.pathExtension == "mxk" {
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            entries.append(Entry(
                url: url,
                date: values?.contentModificationDate ?? .distantPast,
                size: Int64(values?.fileSize ?? 0)
            ))
        }

        // Oldest first for eviction.
        entries.sort { $0.date < $1.date }
        var totalSize = entries.reduce(Int64(0)) { $0 + $1.size }
        var count = entries.count

        for entry in entries {
            if count <= maxCachedStems && totalSize <= maxCacheBytes { break }
            if let preserving, entry.url.lastPathComponent == preserving.lastPathComponent { continue }
            try? fm.removeItem(at: entry.url)
            totalSize -= entry.size
            count -= 1
        }
    }
}
