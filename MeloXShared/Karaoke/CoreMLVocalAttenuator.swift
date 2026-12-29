import Accelerate
import AudioStreaming
import CoreML
import Foundation
import os

/// Vocal attenuator backed by CoreML MDX-Net separation.
///
/// Primary mode: **Full-track pre-separated memory-mapped stem** (`.mxk`),
/// aligned sample-exactly to `AudioStreaming`'s live decoded PCM via a fast
/// two-stage cross-correlation lag lock (~0.2 ms off the audio thread).
///
/// Fallback mode: **Real-time lookahead ring buffer** (only activated if
/// full-track download/decode fails).
///
/// Locking contract (zero audio-thread stalls):
/// - `mixLock` protects only `mixRing` and is **never** acquired in
///   `processRenderFrames`.
/// - `renderLock` protects tiny render state and is **never** held during
///   heap allocations, deallocations, `cos()` loops, or large copies.
/// - The two locks are never nested.
nonisolated final class CoreMLVocalAttenuator: AudioVocalAttenuator, @unchecked Sendable {
    var onStatusChanged: ((KaraokeVocalStatus) -> Void)?

    private static let ringDurationSeconds: Double = 14.0
    private static let fastStartMinSeconds: Double = 1.5
    private static let fastStartLeadInSeconds: Double = 0.25
    private static let fastStartReliableTailTrimSeconds: Double = 0.2
    private static let playheadSafetyMarginSeconds: Double = 0.05
    private static let commitSliceFrames = 4_096
    private static let alignWindowFrames = 4_096
    private static let alignMinFrames = 2_048
    private static let alignMaxLagSeconds: Double = 0.50
    private static let alignMinCorrelation: Float = 0.85
    private static let alignSilenceRMS: Float = 0.002
    private static let alignMaxFailedAttempts = 12
    private static let workerQueue = DispatchQueue(label: "MeloX.VocalSeparator", qos: .userInitiated)

    private enum SeparationMode {
        case idle
        case preparingFullTrack(itemID: UUID, progress: Double?)
        case fullTrackReady(itemID: UUID, stem: KaraokeFullTrackStem)
        case streamingFallback
    }

    private enum StemAlignmentState {
        case pending
        case tentative(attempts: Int)
        case locked(lag: Int64)
        case failed
    }

    // Never hold both locks simultaneously. Never acquire mixLock in processRenderFrames.
    private var mixLock = os_unfair_lock_s()
    private var renderLock = os_unfair_lock_s()

    // MARK: mixLock-guarded state
    private var mixRing: [Float] = []
    private var mixCapacityFrames: Int = 0
    private var mixHeadFrame: Int64 = 0
    private var mixTailFrame: Int64 = 0
    private var eofFrame: Int64?

    // MARK: renderLock-guarded state
    private var _isEnabled = false
    private var _isActiveDeck = false
    private var _targetVocalLevel: Float = KaraokeVocalConfiguration.defaultActiveVocalLevel
    private var _generation: UInt64 = 0
    private var _sampleRate: Double = MDXSTFTProcessor.sampleRate
    private var _channels: Int = 2
    private var mode: SeparationMode = .idle
    private var stemAlignmentState: StemAlignmentState = .pending
    private var lastLockedLag: Int64?
    private var lastAlignTailFrame: Int64 = 0
    private var cachedModelAvailable = true
    private var lastRenderedFrame: Int64 = 0
    private var isWorkerRunning = false
    private var isAlignRunning = false
    private var lastPublishedStatus: KaraokeVocalStatus = .idle

    // Streaming fallback ring (lazily allocated only when mode == .streamingFallback).
    private var vocalRing: [Float] = []
    private var vocalCapacityFrames: Int = 0
    private var vocalValidStart: Int64 = 0
    private var vocalValidEnd: Int64 = 0

    // Audio-thread smoothing state (only mutated in processRenderFrames / reset).
    private var currentWet: Float = 0
    private var smoothAlpha: Float = 0.0009

    // Worker-owned reusable DSP processor & scratch buffers (only touched on workerQueue).
    private var stftProcessor: MDXSTFTProcessor?
    private var inputTensor: MLMultiArray?
    private var activeDimT: Int = MDXSTFTProcessor.defaultDimT
    private var commitInterleavedScratch: [Float] = []
    private var commitFadeInScratch: [Float] = []

    private let modelStore: VocalSeparatorModelStore

    init(modelStore: VocalSeparatorModelStore = .shared) {
        self.modelStore = modelStore
        self.cachedModelAvailable = modelStore.isAvailable
        updateSmoothAlpha(sampleRate: MDXSTFTProcessor.sampleRate)
    }

    // MARK: - Control API

    var isEnabled: Bool {
        os_unfair_lock_lock(&renderLock)
        defer { os_unfair_lock_unlock(&renderLock) }
        return _isEnabled
    }

    var currentStatus: KaraokeVocalStatus {
        os_unfair_lock_lock(&renderLock)
        defer { os_unfair_lock_unlock(&renderLock) }
        return resolveStatusLocked()
    }

    /// Exposed for standalone verification harnesses to inspect exact lag lock.
    var alignedLagFrames: Int64? {
        os_unfair_lock_lock(&renderLock)
        defer { os_unfair_lock_unlock(&renderLock) }
        if case .locked(let lag) = stemAlignmentState {
            return lag
        }
        return nil
    }

    func hasFullTrackStem(for itemID: UUID) -> Bool {
        os_unfair_lock_lock(&renderLock)
        defer { os_unfair_lock_unlock(&renderLock) }
        if case .fullTrackReady(let id, _) = mode {
            return id == itemID
        }
        return false
    }

    func setActiveDeck(_ active: Bool) {
        var statusToPublish: KaraokeVocalStatus?
        var shouldKickWorker = false
        var shouldAlign = false
        var sampleRateForAlloc: Double = MDXSTFTProcessor.sampleRate
        var needsMixRing = false
        var oldVocalRing: [Float] = []
        var oldMixRing: [Float] = []
        var oldMode: SeparationMode = .idle

        os_unfair_lock_lock(&renderLock)
        if _isActiveDeck != active {
            _isActiveDeck = active
            _generation &+= 1
            if active {
                sampleRateForAlloc = _sampleRate
                needsMixRing = _channels <= 2
                if _isEnabled {
                    statusToPublish = resolveStatusLocked()
                    if case .streamingFallback = mode {
                        shouldKickWorker = true
                    } else if case .fullTrackReady = mode {
                        shouldAlign = needsAlignmentLocked()
                    }
                } else {
                    statusToPublish = .idle
                }
            } else {
                oldVocalRing = vocalRing
                vocalRing = []
                vocalCapacityFrames = 0
                vocalValidStart = 0
                vocalValidEnd = 0
                if case .streamingFallback = mode {
                    oldMode = mode
                    mode = .idle
                }
                stemAlignmentState = .pending
                lastRenderedFrame = 0
            }
        }
        os_unfair_lock_unlock(&renderLock)

        // Manage mixRing outside renderLock to avoid nesting locks.
        if active && needsMixRing {
            ensureMixRing(sampleRate: sampleRateForAlloc)
        } else if !active {
            os_unfair_lock_lock(&mixLock)
            oldMixRing = mixRing
            mixRing = []
            mixCapacityFrames = 0
            mixHeadFrame = 0
            mixTailFrame = 0
            eofFrame = nil
            os_unfair_lock_unlock(&mixLock)
        }

        // Release dropped allocations outside all locks.
        _ = oldVocalRing
        _ = oldMixRing
        _ = oldMode

        if let statusToPublish { publishStatus(statusToPublish) }
        if shouldAlign { scheduleStemAlignmentIfNeeded() }
        if shouldKickWorker {
            ensureVocalRing(sampleRate: sampleRateForAlloc)
            scheduleWorkerIfNeeded()
        }
    }

    func configure(isEnabled: Bool, vocalLevel: Float) {
        let clamped = min(max(vocalLevel, 0), 1)
        let modelAvailable = modelStore.isAvailable
        var statusToPublish: KaraokeVocalStatus?
        var shouldKickWorker = false
        var shouldAlign = false
        var needsMixRing = false
        var sampleRateForAlloc: Double = MDXSTFTProcessor.sampleRate
        var oldVocalRing: [Float] = []

        os_unfair_lock_lock(&renderLock)
        cachedModelAvailable = modelAvailable
        let wasEnabled = _isEnabled
        _isEnabled = isEnabled
        _targetVocalLevel = clamped
        sampleRateForAlloc = _sampleRate

        if !isEnabled {
            if wasEnabled {
                _generation &+= 1
                oldVocalRing = vocalRing
                vocalRing = []
                vocalCapacityFrames = 0
                vocalValidStart = 0
                vocalValidEnd = 0
            }
            if _isActiveDeck { statusToPublish = .idle }
        } else if _isActiveDeck {
            if _channels > 2 {
                statusToPublish = .unavailable
            } else {
                needsMixRing = true
                if !wasEnabled {
                    _generation &+= 1
                    vocalValidStart = 0
                    vocalValidEnd = 0
                }
                statusToPublish = resolveStatusLocked()
                switch mode {
                case .streamingFallback:
                    shouldKickWorker = true
                case .fullTrackReady:
                    shouldAlign = needsAlignmentLocked()
                case .idle, .preparingFullTrack:
                    break
                }
            }
        }
        os_unfair_lock_unlock(&renderLock)

        _ = oldVocalRing

        if needsMixRing { ensureMixRing(sampleRate: sampleRateForAlloc) }
        if let statusToPublish { publishStatus(statusToPublish) }
        if shouldAlign { scheduleStemAlignmentIfNeeded() }
        if shouldKickWorker {
            ensureVocalRing(sampleRate: sampleRateForAlloc)
            scheduleWorkerIfNeeded()
        }
    }

    func beginFullTrackPreparation(for itemID: UUID) {
        var statusToPublish: KaraokeVocalStatus?
        var oldVocalRing: [Float] = []
        var oldMode: SeparationMode = .idle

        os_unfair_lock_lock(&renderLock)
        if case .fullTrackReady(let existingID, _) = mode, existingID == itemID {
            os_unfair_lock_unlock(&renderLock)
            return
        }
        _generation &+= 1
        oldMode = mode
        mode = .preparingFullTrack(itemID: itemID, progress: 0)
        stemAlignmentState = .pending
        oldVocalRing = vocalRing
        vocalRing = []
        vocalCapacityFrames = 0
        vocalValidStart = 0
        vocalValidEnd = 0
        if _isActiveDeck && _isEnabled {
            statusToPublish = resolveStatusLocked()
        }
        os_unfair_lock_unlock(&renderLock)

        _ = oldVocalRing
        _ = oldMode

        if let statusToPublish { publishStatus(statusToPublish) }
    }

    func updateFullTrackPreparationProgress(_ progress: Double, for itemID: UUID) {
        let clamped = min(max(progress, 0), 1)
        var statusToPublish: KaraokeVocalStatus?

        os_unfair_lock_lock(&renderLock)
        if case .preparingFullTrack(let currentID, _) = mode, currentID == itemID {
            mode = .preparingFullTrack(itemID: itemID, progress: clamped)
            if _isActiveDeck && _isEnabled {
                statusToPublish = .preparing(progress: clamped)
            }
        }
        os_unfair_lock_unlock(&renderLock)

        if let statusToPublish { publishStatus(statusToPublish) }
    }

    func attachFullTrackStem(_ stem: KaraokeFullTrackStem, for itemID: UUID) {
        var statusToPublish: KaraokeVocalStatus?
        var shouldAlign = false
        var oldVocalRing: [Float] = []
        var oldMode: SeparationMode = .idle

        os_unfair_lock_lock(&renderLock)
        // Reject stem if sample rate mismatches current stream format.
        if abs(stem.sampleRate - _sampleRate) > 1.0 {
            os_unfair_lock_unlock(&renderLock)
            fallbackToStreaming(for: itemID)
            return
        }
        _generation &+= 1
        oldMode = mode
        mode = .fullTrackReady(itemID: itemID, stem: stem)
        stemAlignmentState = .pending
        lastLockedLag = nil
        lastAlignTailFrame = 0
        oldVocalRing = vocalRing
        vocalRing = []
        vocalCapacityFrames = 0
        vocalValidStart = 0
        vocalValidEnd = 0
        if _isActiveDeck && _isEnabled {
            statusToPublish = resolveStatusLocked()
            shouldAlign = true
        }
        os_unfair_lock_unlock(&renderLock)

        _ = oldVocalRing
        _ = oldMode

        if let statusToPublish { publishStatus(statusToPublish) }
        if shouldAlign { scheduleStemAlignmentIfNeeded() }
    }

    func fallbackToStreaming(for itemID: UUID? = nil) {
        var statusToPublish: KaraokeVocalStatus?
        var shouldKickWorker = false
        var sampleRateForAlloc: Double = MDXSTFTProcessor.sampleRate

        os_unfair_lock_lock(&renderLock)
        if let itemID {
            switch mode {
            case .preparingFullTrack(let currentID, _), .fullTrackReady(let currentID, _):
                guard currentID == itemID else {
                    os_unfair_lock_unlock(&renderLock)
                    return
                }
            case .idle, .streamingFallback:
                break
            }
        }
        _generation &+= 1
        mode = .streamingFallback
        stemAlignmentState = .failed
        sampleRateForAlloc = _sampleRate
        if _isActiveDeck && _isEnabled && _channels <= 2 {
            statusToPublish = resolveStatusLocked()
            shouldKickWorker = true
        }
        os_unfair_lock_unlock(&renderLock)

        if let statusToPublish { publishStatus(statusToPublish) }
        if shouldKickWorker {
            ensureMixRing(sampleRate: sampleRateForAlloc)
            ensureVocalRing(sampleRate: sampleRateForAlloc)
            scheduleWorkerIfNeeded()
        }
    }

    func clear() {
        var statusToPublish: KaraokeVocalStatus?
        var oldVocalRing: [Float] = []
        var oldMode: SeparationMode = .idle

        os_unfair_lock_lock(&renderLock)
        _generation &+= 1
        oldMode = mode
        mode = .idle
        stemAlignmentState = .pending
        lastLockedLag = nil
        lastAlignTailFrame = 0
        oldVocalRing = vocalRing
        vocalRing = []
        vocalCapacityFrames = 0
        vocalValidStart = 0
        vocalValidEnd = 0
        lastRenderedFrame = 0
        currentWet = 0
        if _isActiveDeck {
            statusToPublish = _isEnabled ? .preparing(progress: nil) : .idle
        }
        os_unfair_lock_unlock(&renderLock)

        os_unfair_lock_lock(&mixLock)
        mixHeadFrame = 0
        mixTailFrame = 0
        eofFrame = nil
        os_unfair_lock_unlock(&mixLock)

        _ = oldVocalRing
        _ = oldMode

        if let statusToPublish { publishStatus(statusToPublish) }
    }

    // MARK: - AudioVocalAttenuator

    func reset(sampleRate: Double, channels: Int, startFrameOffset: Int64) {
        let resolvedRate = sampleRate > 0 ? sampleRate : MDXSTFTProcessor.sampleRate
        let resolvedChannels = max(channels, 1)

        var statusToPublish: KaraokeVocalStatus?
        var formatChanged = false
        var shouldKeepMixRing = false
        var shouldClearVocalRing = false
        var oldVocalRing: [Float] = []
        var oldMode: SeparationMode = .idle

        os_unfair_lock_lock(&renderLock)
        formatChanged = abs(_sampleRate - resolvedRate) > 1.0 || _channels != resolvedChannels
        _sampleRate = resolvedRate
        _channels = resolvedChannels
        _generation &+= 1
        lastRenderedFrame = startFrameOffset
        currentWet = 0
        updateSmoothAlpha(sampleRate: resolvedRate)

        switch mode {
        case .fullTrackReady(_, let stem):
            if abs(stem.sampleRate - resolvedRate) > 1.0 {
                oldMode = mode
                mode = .idle
                stemAlignmentState = .pending
                lastLockedLag = nil
                lastAlignTailFrame = 0
            } else {
                // Keep the full-track stem across seeks and softly hold the last
                // proven lag while re-verifying alignment on fresh post-seek audio.
                lastAlignTailFrame = startFrameOffset
                stemAlignmentState = lastLockedLag != nil ? .tentative(attempts: 0) : .pending
            }
        case .preparingFullTrack:
            stemAlignmentState = .pending
        case .streamingFallback:
            vocalValidStart = 0
            vocalValidEnd = 0
            if formatChanged { shouldClearVocalRing = true }
        case .idle:
            stemAlignmentState = .pending
        }

        if shouldClearVocalRing {
            oldVocalRing = vocalRing
            vocalRing = []
            vocalCapacityFrames = 0
        }

        if _isActiveDeck {
            if _channels > 2 {
                statusToPublish = _isEnabled ? .unavailable : .idle
            } else {
                shouldKeepMixRing = true
                statusToPublish = resolveStatusLocked()
            }
        }
        os_unfair_lock_unlock(&renderLock)

        _ = oldVocalRing
        _ = oldMode

        if formatChanged {
            os_unfair_lock_lock(&mixLock)
            let prevMix = mixRing
            mixRing = []
            mixCapacityFrames = 0
            mixHeadFrame = startFrameOffset
            mixTailFrame = startFrameOffset
            eofFrame = nil
            os_unfair_lock_unlock(&mixLock)
            _ = prevMix
        } else {
            os_unfair_lock_lock(&mixLock)
            mixHeadFrame = startFrameOffset
            mixTailFrame = startFrameOffset
            eofFrame = nil
            os_unfair_lock_unlock(&mixLock)
        }

        if shouldKeepMixRing {
            ensureMixRing(sampleRate: resolvedRate)
        }
        if let statusToPublish { publishStatus(statusToPublish) }
    }

    func ingestDecodedFrames(_ frames: UnsafePointer<Float>, frameCount: Int, at streamFrameOffset: Int64) {
        guard frameCount > 0 else { return }

        // Read lightweight format flags from renderLock (~30 ns). Never nest locks.
        os_unfair_lock_lock(&renderLock)
        let active = _isActiveDeck
        let enabled = _isEnabled
        let channels = _channels
        let currentMode = mode
        let needsAlign: Bool
        if case .fullTrackReady = currentMode {
            needsAlign = needsAlignmentLocked()
        } else {
            needsAlign = false
        }
        let isStreamingFallback: Bool
        if case .streamingFallback = currentMode {
            isStreamingFallback = true
        } else {
            isStreamingFallback = false
        }
        os_unfair_lock_unlock(&renderLock)

        guard active, channels <= 2 else { return }

        os_unfair_lock_lock(&mixLock)
        if mixCapacityFrames > 0, !mixRing.isEmpty {
            let capacity = mixCapacityFrames
            let cap64 = Int64(capacity)
            let startOffset = streamFrameOffset
            let endOffset = streamFrameOffset + Int64(frameCount)

            if mixTailFrame == mixHeadFrame || startOffset < mixHeadFrame || startOffset > mixTailFrame + cap64 {
                mixHeadFrame = startOffset
                mixTailFrame = startOffset
            }

            let startSlot = Int(((startOffset % cap64) + cap64) % cap64)
            mixRing.withUnsafeMutableBufferPointer { dstBuf in
                let dstBase = dstBuf.baseAddress!
                if channels == 2 {
                    let firstFrames = min(frameCount, capacity - startSlot)
                    let secondFrames = frameCount - firstFrames
                    memcpy(dstBase + startSlot * 2, frames, firstFrames * 2 * MemoryLayout<Float>.stride)
                    if secondFrames > 0 {
                        memcpy(dstBase, frames + firstFrames * 2, secondFrames * 2 * MemoryLayout<Float>.stride)
                    }
                } else {
                    for i in 0..<frameCount {
                        let slot = (startSlot + i) % capacity
                        let s = frames[i]
                        dstBase[slot * 2] = s
                        dstBase[slot * 2 + 1] = s
                    }
                }
            }

            if endOffset > mixTailFrame {
                mixTailFrame = endOffset
            }
            let minHead = mixTailFrame - cap64
            if mixHeadFrame < minHead {
                mixHeadFrame = minHead
            }
        }
        os_unfair_lock_unlock(&mixLock)

        if enabled {
            if needsAlign {
                scheduleStemAlignmentIfNeeded()
            } else if isStreamingFallback {
                scheduleWorkerIfNeeded()
            }
        }
    }

    func markEndOfStream(at totalFrames: Int64) {
        os_unfair_lock_lock(&mixLock)
        eofFrame = totalFrames
        os_unfair_lock_unlock(&mixLock)

        os_unfair_lock_lock(&renderLock)
        let active = _isActiveDeck
        let enabled = _isEnabled
        let shouldAlign: Bool
        let shouldKick: Bool
        switch mode {
        case .fullTrackReady:
            shouldAlign = needsAlignmentLocked()
            shouldKick = false
        case .streamingFallback:
            shouldAlign = false
            shouldKick = true
        case .idle, .preparingFullTrack:
            shouldAlign = false
            shouldKick = false
        }
        os_unfair_lock_unlock(&renderLock)

        guard active && enabled else { return }
        if shouldAlign { scheduleStemAlignmentIfNeeded() }
        if shouldKick { scheduleWorkerIfNeeded() }
    }

    func processRenderFrames(_ buffer: UnsafeMutablePointer<Float>, frameCount: Int, at streamFrameOffset: Int64) {
        guard frameCount > 0 else { return }
        var shouldKickWorker = false
        var shouldAlign = false
        var statusToPublish: KaraokeVocalStatus?

        guard os_unfair_lock_trylock(&renderLock) else { return }
        let enabled = _isEnabled
        let active = _isActiveDeck
        let targetVocal = _targetVocalLevel
        let channels = _channels
        let alpha = smoothAlpha
        let endFrame = streamFrameOffset + Int64(frameCount)
        if endFrame > lastRenderedFrame {
            lastRenderedFrame = endFrame
        }

        if enabled && active && channels <= 2 {
            switch mode {
            case .fullTrackReady(_, let stem):
                let canApply: Bool
                let lagOffset: Int64
                switch stemAlignmentState {
                case .locked(let lag):
                    canApply = true
                    lagOffset = lag
                case .tentative:
                    canApply = true
                    lagOffset = lastLockedLag ?? 0
                case .pending:
                    canApply = false
                    lagOffset = 0
                    shouldAlign = true
                case .failed:
                    canApply = false
                    lagOffset = 0
                }

                if case .tentative = stemAlignmentState {
                    shouldAlign = true
                }

                let ptr = stem.framesPointer
                let totalFrames = stem.frameCount
                let invScale = KaraokeFullTrackStem.invInt16Scale
                var wet = currentWet
                var appliedVocal = false

                for i in 0..<frameCount {
                    let stemFrame = streamFrameOffset + Int64(i) + lagOffset
                    let inRange = canApply && stemFrame >= 0 && stemFrame < totalFrames
                    let targetWet: Float = inRange ? (1.0 - targetVocal) : 0.0
                    wet += (targetWet - wet) * alpha

                    if inRange, wet > 0.0001 {
                        appliedVocal = true
                        let base = Int(stemFrame) * KaraokeFullTrackStem.shortsPerFrame
                        let vocL = Float(ptr[base]) * invScale
                        let vocR = Float(ptr[base + 1]) * invScale
                        if channels == 2 {
                            buffer[i * 2] = Self.softLimit(buffer[i * 2] - wet * vocL)
                            buffer[i * 2 + 1] = Self.softLimit(buffer[i * 2 + 1] - wet * vocR)
                        } else {
                            let vMono = 0.5 * (vocL + vocR)
                            buffer[i] = Self.softLimit(buffer[i] - wet * vMono)
                        }
                    }
                }
                currentWet = wet
                if appliedVocal, lastPublishedStatus != .active {
                    statusToPublish = .active
                }

            case .preparingFullTrack, .idle:
                // Smoothly fade to clean unmodified original audio while full-track stem prepares.
                currentWet *= max(0, 1.0 - alpha * Float(frameCount))

            case .streamingFallback:
                let capacity = vocalCapacityFrames
                let validStart = vocalValidStart
                let validEnd = vocalValidEnd
                let hasVocalRing = !vocalRing.isEmpty && capacity > 0

                if hasVocalRing {
                    var wet = currentWet
                    var appliedVocal = false
                    let cap64 = Int64(capacity)
                    vocalRing.withUnsafeBufferPointer { vBuf in
                        let vPtr = vBuf.baseAddress!
                        for i in 0..<frameCount {
                            let frame = streamFrameOffset + Int64(i)
                            let hasVocal = frame >= validStart && frame < validEnd
                            let targetWet: Float = hasVocal ? (1.0 - targetVocal) : 0.0
                            wet += (targetWet - wet) * alpha

                            if hasVocal, wet > 0.0001 {
                                appliedVocal = true
                                let slot = Int(((frame % cap64) + cap64) % cap64) * 2
                                if channels == 2 {
                                    buffer[i * 2] = Self.softLimit(buffer[i * 2] - wet * vPtr[slot])
                                    buffer[i * 2 + 1] = Self.softLimit(buffer[i * 2 + 1] - wet * vPtr[slot + 1])
                                } else {
                                    let vMono = 0.5 * (vPtr[slot] + vPtr[slot + 1])
                                    buffer[i] = Self.softLimit(buffer[i] - wet * vMono)
                                }
                            }
                        }
                    }
                    currentWet = wet
                    if appliedVocal, lastPublishedStatus != .active {
                        statusToPublish = .active
                    }
                } else {
                    currentWet *= max(0, 1.0 - alpha * Float(frameCount))
                }
                shouldKickWorker = true
            }
        } else {
            currentWet *= max(0, 1.0 - alpha * Float(frameCount))
        }
        os_unfair_lock_unlock(&renderLock)

        if let statusToPublish { publishStatus(statusToPublish) }
        if shouldAlign { scheduleStemAlignmentIfNeeded() }
        if shouldKickWorker { scheduleWorkerIfNeeded() }
    }

    // MARK: - Sample-Exact Cross-Correlation Lag Alignment

    private func needsAlignmentLocked() -> Bool {
        switch stemAlignmentState {
        case .pending, .tentative:
            return true
        case .locked, .failed:
            return false
        }
    }

    private func scheduleStemAlignmentIfNeeded() {
        os_unfair_lock_lock(&renderLock)
        guard !isAlignRunning, _isEnabled, _isActiveDeck, _channels <= 2,
              case .fullTrackReady = mode, needsAlignmentLocked() else {
            os_unfair_lock_unlock(&renderLock)
            return
        }
        isAlignRunning = true
        os_unfair_lock_unlock(&renderLock)

        Self.workerQueue.async { [weak self] in
            self?.runStemAlignment()
        }
    }

    private func runStemAlignment() {
        defer {
            os_unfair_lock_lock(&renderLock)
            isAlignRunning = false
            os_unfair_lock_unlock(&renderLock)
        }

        // Snapshot stem + state under renderLock.
        os_unfair_lock_lock(&renderLock)
        guard _isEnabled, _isActiveDeck,
              case .fullTrackReady(let itemID, let stem) = mode,
              needsAlignmentLocked() else {
            os_unfair_lock_unlock(&renderLock)
            return
        }
        let gen = _generation
        let rate = _sampleRate
        let prevAttempts: Int
        if case .tentative(let a) = stemAlignmentState {
            prevAttempts = a
        } else {
            prevAttempts = 0
        }
        let priorTailFrame = lastAlignTailFrame
        let hadLockedLag = lastLockedLag != nil
        os_unfair_lock_unlock(&renderLock)

        // Snapshot recent mono mix window from mixLock (no lock nesting).
        var liveMono: [Float] = []
        var anchorFrame: Int64 = 0
        var hasEOF = false

        os_unfair_lock_lock(&mixLock)
        let head = mixHeadFrame
        let tail = mixTailFrame
        hasEOF = eofFrame != nil
        let available = Int(max(0, tail - head))
        let minNeeded = hasEOF ? min(available, 512) : Self.alignMinFrames
        let enoughFreshAudio = hasEOF || prevAttempts == 0 || tail < priorTailFrame || (tail - priorTailFrame) >= Int64(Self.alignMinFrames)
        if enoughFreshAudio && available >= minNeeded && available > 0 && mixCapacityFrames > 0 && !mixRing.isEmpty {
            let winLen = min(Self.alignWindowFrames, available)
            anchorFrame = tail - Int64(winLen)
            liveMono = [Float](repeating: 0, count: winLen)
            let cap = mixCapacityFrames
            let cap64 = Int64(cap)
            mixRing.withUnsafeBufferPointer { mBuf in
                liveMono.withUnsafeMutableBufferPointer { lBuf in
                    let mPtr = mBuf.baseAddress!
                    let lPtr = lBuf.baseAddress!
                    for i in 0..<winLen {
                        let f = anchorFrame + Int64(i)
                        let slot = Int(((f % cap64) + cap64) % cap64) * 2
                        lPtr[i] = 0.5 * (mPtr[slot] + mPtr[slot + 1])
                    }
                }
            }
        }
        os_unfair_lock_unlock(&mixLock)

        guard !liveMono.isEmpty else { return }

        // Check signal energy before attempting correlation.
        var rms: Float = 0
        vDSP_rmsqv(liveMono, 1, &rms, vDSP_Length(liveMono.count))
        if rms < Self.alignSilenceRMS {
            os_unfair_lock_lock(&renderLock)
            if _generation == gen, case .fullTrackReady(let curID, _) = mode, curID == itemID {
                lastAlignTailFrame = tail
                if case .pending = stemAlignmentState {
                    stemAlignmentState = .tentative(attempts: prevAttempts)
                }
            }
            os_unfair_lock_unlock(&renderLock)
            return
        }

        // Two-stage normalized cross-correlation lag search in [-maxLag, +maxLag].
        let maxLag = max(64, Int((Self.alignMaxLagSeconds * rate).rounded()))
        let (bestLag, bestCorr) = Self.findBestLag(
            liveMono: liveMono,
            anchorFrame: anchorFrame,
            stem: stem,
            maxLag: maxLag
        )

        var shouldPublishActive = false
        var shouldFallback = false

        os_unfair_lock_lock(&renderLock)
        if _generation == gen, case .fullTrackReady(let curID, _) = mode, curID == itemID {
            lastAlignTailFrame = tail
            if bestCorr >= Self.alignMinCorrelation {
                lastLockedLag = Int64(bestLag)
                stemAlignmentState = .locked(lag: Int64(bestLag))
                if lastPublishedStatus != .active {
                    shouldPublishActive = true
                }
            } else {
                let nextAttempts = prevAttempts + 1
                if nextAttempts >= Self.alignMaxFailedAttempts {
                    if hadLockedLag, let locked = lastLockedLag {
                        // Reuse the proven lag for this track rather than dropping to heavy real-time streaming.
                        stemAlignmentState = .locked(lag: locked)
                        if lastPublishedStatus != .active {
                            shouldPublishActive = true
                        }
                    } else {
                        stemAlignmentState = .failed
                        shouldFallback = true
                    }
                } else {
                    stemAlignmentState = .tentative(attempts: nextAttempts)
                }
            }
        }
        os_unfair_lock_unlock(&renderLock)

        if shouldPublishActive {
            publishStatus(.active)
        } else if shouldFallback {
            fallbackToStreaming(for: itemID)
        }
    }

    private static func findBestLag(
        liveMono: [Float],
        anchorFrame: Int64,
        stem: KaraokeFullTrackStem,
        maxLag: Int
    ) -> (lag: Int, correlation: Float) {
        let winLen = liveMono.count
        let refStart = anchorFrame - Int64(maxLag)
        let refLen = winLen + 2 * maxLag
        var refMono = [Float](repeating: 0, count: refLen)
        refMono.withUnsafeMutableBufferPointer { refBuf in
            stem.copyMonoMix(from: refStart, count: refLen, into: refBuf.baseAddress!)
        }

        var liveEnergy: Float = 0
        vDSP_svesq(liveMono, 1, &liveEnergy, vDSP_Length(winLen))
        guard liveEnergy > 1e-9 else { return (0, 0) }
        let liveNorm = sqrt(liveEnergy)

        // Stage 1: 8x decimated coarse cross-correlation.
        let decimate = 8
        let coarseWinLen = winLen / decimate
        let coarseMaxLag = maxLag / decimate
        var candidateLags: [Int] = [0]

        if coarseWinLen >= 32 && coarseMaxLag >= 2 {
            let coarseRefLen = coarseWinLen + 2 * coarseMaxLag
            var coarseLive = [Float](repeating: 0, count: coarseWinLen)
            var coarseRef = [Float](repeating: 0, count: coarseRefLen)
            let invD = 1.0 / Float(decimate)

            liveMono.withUnsafeBufferPointer { lBuf in
                coarseLive.withUnsafeMutableBufferPointer { cLBuf in
                    let lPtr = lBuf.baseAddress!
                    let cPtr = cLBuf.baseAddress!
                    for i in 0..<coarseWinLen {
                        var sum: Float = 0
                        let base = i * decimate
                        for k in 0..<decimate { sum += lPtr[base + k] }
                        cPtr[i] = sum * invD
                    }
                }
            }
            refMono.withUnsafeBufferPointer { rBuf in
                coarseRef.withUnsafeMutableBufferPointer { cRBuf in
                    let rPtr = rBuf.baseAddress!
                    let cPtr = cRBuf.baseAddress!
                    for i in 0..<coarseRefLen {
                        var sum: Float = 0
                        let base = i * decimate
                        for k in 0..<decimate { sum += rPtr[base + k] }
                        cPtr[i] = sum * invD
                    }
                }
            }

            let numCoarseLags = 2 * coarseMaxLag + 1
            var coarseCorr = [Float](repeating: 0, count: numCoarseLags)
            coarseRef.withUnsafeBufferPointer { rBuf in
                coarseLive.withUnsafeBufferPointer { lBuf in
                    coarseCorr.withUnsafeMutableBufferPointer { cBuf in
                        vDSP_conv(
                            rBuf.baseAddress!, 1,
                            lBuf.baseAddress!, 1,
                            cBuf.baseAddress!, 1,
                            vDSP_Length(numCoarseLags),
                            vDSP_Length(coarseWinLen)
                        )
                    }
                }
            }

            // Normalize coarse correlations via O(N) prefix sum of squares so
            // louder regions cannot overshadow the true alignment peak.
            var prefixSq = [Double](repeating: 0, count: coarseRefLen + 1)
            for i in 0..<coarseRefLen {
                let v = Double(coarseRef[i])
                prefixSq[i + 1] = prefixSq[i] + v * v
            }
            var coarseLiveEnergy: Float = 0
            vDSP_svesq(coarseLive, 1, &coarseLiveEnergy, vDSP_Length(coarseWinLen))
            let coarseLiveNorm = Double(sqrt(max(coarseLiveEnergy, 1e-12)))
            for idx in 0..<numCoarseLags {
                let winEnergy = max(prefixSq[idx + coarseWinLen] - prefixSq[idx], 1e-12)
                let denom = coarseLiveNorm * sqrt(winEnergy)
                coarseCorr[idx] = Float(Double(coarseCorr[idx]) / denom)
            }

            // Pick top 8 distinct coarse peaks.
            var pickedIndices: [Int] = []
            for _ in 0..<8 {
                var bestIdx = -1
                var bestVal: Float = -Float.infinity
                for idx in 0..<numCoarseLags {
                    if pickedIndices.contains(where: { abs($0 - idx) < 4 }) { continue }
                    let val = coarseCorr[idx]
                    if val > bestVal {
                        bestVal = val
                        bestIdx = idx
                    }
                }
                if bestIdx >= 0 {
                    pickedIndices.append(bestIdx)
                    candidateLags.append((bestIdx - coarseMaxLag) * decimate)
                }
            }
        }

        // Stage 2: Full-resolution fine search within ±16 samples around each candidate.
        var bestLag = 0
        var bestCorr: Float = -1
        let fineRadius = 16
        var fineBuffer = [Float](repeating: 0, count: fineRadius * 2 + 1)

        refMono.withUnsafeBufferPointer { rBuf in
            liveMono.withUnsafeBufferPointer { lBuf in
                let rPtr = rBuf.baseAddress!
                let lPtr = lBuf.baseAddress!
                for centerLag in candidateLags {
                    let lagStart = max(-maxLag, centerLag - fineRadius)
                    let lagEnd = min(maxLag, centerLag + fineRadius)
                    let count = lagEnd - lagStart + 1
                    guard count > 0 else { continue }
                    let refOffset = maxLag + lagStart

                    fineBuffer.withUnsafeMutableBufferPointer { fBuf in
                        vDSP_conv(
                            rPtr + refOffset, 1,
                            lPtr, 1,
                            fBuf.baseAddress!, 1,
                            vDSP_Length(count),
                            vDSP_Length(winLen)
                        )
                        for k in 0..<count {
                            let lag = lagStart + k
                            let dot = fBuf.baseAddress![k]
                            if dot <= 0 { continue }
                            var refEnergy: Float = 0
                            vDSP_svesq(rPtr + maxLag + lag, 1, &refEnergy, vDSP_Length(winLen))
                            let denom = liveNorm * sqrt(max(refEnergy, 1e-12))
                            let r = dot / denom
                            if r > bestCorr {
                                bestCorr = r
                                bestLag = lag
                            }
                        }
                    }
                }
            }
        }

        return (bestLag, bestCorr)
    }

    // MARK: - Streaming Fallback Background Worker

    private struct WorkJob {
        let generation: UInt64
        let streamRate: Double
        let startFrame: Int64
        let chunkFramesInStreamRate: Int
        let writeStartFrame: Int64
        let writeEndFrame: Int64
        let crossfadeFrames: Int
        let mixLeft: [Float]
        let mixRight: [Float]
    }

    private func scheduleWorkerIfNeeded() {
        os_unfair_lock_lock(&renderLock)
        guard !isWorkerRunning, _isEnabled, _isActiveDeck, _channels <= 2,
              case .streamingFallback = mode else {
            os_unfair_lock_unlock(&renderLock)
            return
        }
        isWorkerRunning = true
        os_unfair_lock_unlock(&renderLock)

        Self.workerQueue.async { [weak self] in
            self?.runWorkerLoop()
        }
    }

    private func runWorkerLoop() {
        let dimT: Int
        do {
            dimT = try modelStore.dimT()
            if stftProcessor == nil || stftProcessor?.dimT != dimT {
                stftProcessor = try MDXSTFTProcessor(dimT: dimT)
                inputTensor = try stftProcessor?.makeSpectrogramArray()
                activeDimT = dimT
            }
        } catch {
            os_unfair_lock_lock(&renderLock)
            isWorkerRunning = false
            os_unfair_lock_unlock(&renderLock)
            publishStatus(.unavailable)
            return
        }

        while true {
            guard let job = nextWorkJob(dimT: activeDimT) else {
                os_unfair_lock_lock(&renderLock)
                isWorkerRunning = false
                os_unfair_lock_unlock(&renderLock)
                return
            }

            do {
                guard let stft = stftProcessor, let tensor = inputTensor else { continue }
                let (inL, inR) = MDXSTFTProcessor.resampleZeroPhase(
                    left: job.mixLeft,
                    right: job.mixRight,
                    fromRate: job.streamRate,
                    toRate: MDXSTFTProcessor.sampleRate,
                    targetFrames: stft.chunkSamples
                )
                try stft.stft(left: inL, right: inR, into: tensor)
                let vocalSpec = try modelStore.predict(spectrogram: tensor)
                let (vocL44, vocR44) = try stft.istft(spectrogram: vocalSpec)
                let (vocL, vocR) = MDXSTFTProcessor.resampleZeroPhase(
                    left: vocL44,
                    right: vocR44,
                    fromRate: MDXSTFTProcessor.sampleRate,
                    toRate: job.streamRate,
                    targetFrames: job.chunkFramesInStreamRate
                )
                commit(job: job, vocalLeft: vocL, vocalRight: vocR)
            } catch {
                os_unfair_lock_lock(&renderLock)
                isWorkerRunning = false
                os_unfair_lock_unlock(&renderLock)
                publishStatus(.unavailable)
                return
            }
        }
    }

    private func nextWorkJob(dimT: Int) -> WorkJob? {
        // Snapshot render state (fast, zero allocations).
        os_unfair_lock_lock(&renderLock)
        guard _isEnabled, _isActiveDeck, _channels <= 2,
              case .streamingFallback = mode,
              vocalCapacityFrames > 0, !vocalRing.isEmpty else {
            os_unfair_lock_unlock(&renderLock)
            return nil
        }
        let gen = _generation
        let rate = _sampleRate
        let rendered = lastRenderedFrame
        let validEnd = vocalValidEnd
        os_unfair_lock_unlock(&renderLock)

        let modelChunkSamples = (dimT - 1) * MDXSTFTProcessor.hopLength
        let chunkFrames = max(1, Int((Double(modelChunkSamples) * rate / MDXSTFTProcessor.sampleRate).rounded()))
        let overlap = chunkFrames / 4
        let step = chunkFrames - overlap
        let lookaheadTarget = rendered + Int64(chunkFrames + step)

        // Check mix bounds under mixLock without holding renderLock.
        os_unfair_lock_lock(&mixLock)
        let head = mixHeadFrame
        let tail = mixTailFrame
        let eof = eofFrame
        let hasMix = mixCapacityFrames > 0 && !mixRing.isEmpty
        os_unfair_lock_unlock(&mixLock)

        guard hasMix else { return nil }
        let effectiveEnd = eof.map { min(tail, $0) } ?? tail
        guard effectiveEnd > head else { return nil }

        if validEnd >= lookaheadTarget && validEnd >= effectiveEnd {
            return nil
        }
        if validEnd >= effectiveEnd && eof != nil {
            return nil
        }

        let needsFastStart = validEnd <= rendered
        let startFrame: Int64
        let writeStart: Int64
        let writeEnd: Int64
        let crossfade: Int

        if needsFastStart {
            let leadIn = Int64(rate * Self.fastStartLeadInSeconds)
            let desiredStart = max(head, rendered - leadIn)
            let available = effectiveEnd - desiredStart
            let minNeeded = Int64(rate * Self.fastStartMinSeconds)
            guard available >= minNeeded || eof != nil else { return nil }
            startFrame = desiredStart
            writeStart = startFrame
            let tailTrim = eof == nil ? Int64(rate * Self.fastStartReliableTailTrimSeconds) : 0
            writeEnd = min(startFrame + Int64(chunkFrames), max(startFrame + 1, effectiveEnd - tailTrim))
            crossfade = 0
        } else {
            let desiredStart = max(head, validEnd - Int64(overlap))
            let available = effectiveEnd - desiredStart
            guard available >= Int64(chunkFrames) || eof != nil else { return nil }
            startFrame = desiredStart
            writeStart = startFrame
            writeEnd = min(startFrame + Int64(chunkFrames), effectiveEnd)
            crossfade = Int(max(0, min(validEnd - startFrame, Int64(overlap))))
        }

        guard writeEnd > writeStart else { return nil }

        // Allocate outside all locks.
        var mixL = [Float](repeating: 0, count: chunkFrames)
        var mixR = [Float](repeating: 0, count: chunkFrames)

        os_unfair_lock_lock(&mixLock)
        if mixCapacityFrames > 0, !mixRing.isEmpty {
            let cap = mixCapacityFrames
            let cap64 = Int64(cap)
            let currentTail = eofFrame.map { min(mixTailFrame, $0) } ?? mixTailFrame
            let copyCount = Int(max(0, min(currentTail - startFrame, Int64(chunkFrames))))
            mixRing.withUnsafeBufferPointer { mBuf in
                mixL.withUnsafeMutableBufferPointer { lBuf in
                    mixR.withUnsafeMutableBufferPointer { rBuf in
                        let mPtr = mBuf.baseAddress!
                        let lPtr = lBuf.baseAddress!
                        let rPtr = rBuf.baseAddress!
                        for i in 0..<copyCount {
                            let f = startFrame + Int64(i)
                            let slot = Int(((f % cap64) + cap64) % cap64) * 2
                            lPtr[i] = mPtr[slot]
                            rPtr[i] = mPtr[slot + 1]
                        }
                    }
                }
            }
        }
        os_unfair_lock_unlock(&mixLock)

        return WorkJob(
            generation: gen,
            streamRate: rate,
            startFrame: startFrame,
            chunkFramesInStreamRate: chunkFrames,
            writeStartFrame: writeStart,
            writeEndFrame: writeEnd,
            crossfadeFrames: crossfade,
            mixLeft: mixL,
            mixRight: mixR
        )
    }

    private func commit(job: WorkJob, vocalLeft: [Float], vocalRight: [Float]) {
        let total = Int(job.writeEndFrame - job.writeStartFrame)
        let count = min(total, min(vocalLeft.count, vocalRight.count))
        guard count > 0 else { return }

        // Read current head from mixLock for clipping bounds.
        os_unfair_lock_lock(&mixLock)
        let currentMixHead = mixHeadFrame
        os_unfair_lock_unlock(&mixLock)

        // Prepare interleaved output outside renderLock.
        let requiredFloats = count * 2
        if commitInterleavedScratch.count < requiredFloats {
            commitInterleavedScratch = [Float](repeating: 0, count: requiredFloats)
        }
        if job.crossfadeFrames > 0 && commitFadeInScratch.count < job.crossfadeFrames {
            commitFadeInScratch = [Float](repeating: 0, count: job.crossfadeFrames)
        }
        if job.crossfadeFrames > 0 {
            let cf = job.crossfadeFrames
            let inv = Float.pi / Float(max(cf, 1))
            commitFadeInScratch.withUnsafeMutableBufferPointer { fBuf in
                let fPtr = fBuf.baseAddress!
                for i in 0..<cf {
                    fPtr[i] = 0.5 * (1.0 - cos(inv * Float(i)))
                }
            }
        }

        // Compute safe start frame ahead of playhead so we never overwrite near the IO head.
        os_unfair_lock_lock(&renderLock)
        guard _generation == job.generation, _isEnabled, _isActiveDeck,
              case .streamingFallback = mode,
              vocalCapacityFrames > 0, !vocalRing.isEmpty else {
            os_unfair_lock_unlock(&renderLock)
            return
        }
        let safetyMargin = Int64(job.streamRate * Self.playheadSafetyMarginSeconds)
        let safeStart = max(max(job.writeStartFrame, currentMixHead), lastRenderedFrame + safetyMargin)
        let writeEnd = job.writeEndFrame
        let prevValidStart = vocalValidStart
        let prevValidEnd = vocalValidEnd
        let cap = vocalCapacityFrames
        let cap64 = Int64(cap)
        os_unfair_lock_unlock(&renderLock)

        guard writeEnd > safeStart else { return }
        let startOffsetInChunk = Int(safeStart - job.writeStartFrame)
        let effectiveCount = Int(writeEnd - safeStart)
        guard startOffsetInChunk >= 0, effectiveCount > 0, startOffsetInChunk + effectiveCount <= count else { return }

        // Pack interleaved vocal frames outside renderLock.
        commitInterleavedScratch.withUnsafeMutableBufferPointer { outBuf in
            vocalLeft.withUnsafeBufferPointer { lBuf in
                vocalRight.withUnsafeBufferPointer { rBuf in
                    let outPtr = outBuf.baseAddress!
                    let lPtr = lBuf.baseAddress!
                    let rPtr = rBuf.baseAddress!
                    for i in 0..<effectiveCount {
                        let srcIdx = startOffsetInChunk + i
                        outPtr[i * 2] = lPtr[srcIdx]
                        outPtr[i * 2 + 1] = rPtr[srcIdx]
                    }
                }
            }
        }

        // Copy slices into vocalRing using short lock holds (< 5 us each).
        var becameActive = false
        var offset = 0
        while offset < effectiveCount {
            let sliceCount = min(Self.commitSliceFrames, effectiveCount - offset)
            let sliceStartFrame = safeStart + Int64(offset)

            os_unfair_lock_lock(&renderLock)
            guard _generation == job.generation, _isEnabled, _isActiveDeck,
                  case .streamingFallback = mode,
                  vocalCapacityFrames == cap, !vocalRing.isEmpty else {
                os_unfair_lock_unlock(&renderLock)
                return
            }

            let overlapCount = max(0, min(sliceCount, Int((job.writeStartFrame + Int64(job.crossfadeFrames)) - sliceStartFrame)))
            let nonOverlapCount = sliceCount - overlapCount

            commitInterleavedScratch.withUnsafeBufferPointer { srcBuf in
                commitFadeInScratch.withUnsafeBufferPointer { fadeBuf in
                    vocalRing.withUnsafeMutableBufferPointer { dstBuf in
                        let srcPtr = srcBuf.baseAddress! + offset * 2
                        let dstBase = dstBuf.baseAddress!
                        let fadePtr = fadeBuf.baseAddress

                        // Raised-cosine crossfade in overlap region (if already valid).
                        if overlapCount > 0, let fadePtr {
                            for i in 0..<overlapCount {
                                let frame = sliceStartFrame + Int64(i)
                                let slot = Int(((frame % cap64) + cap64) % cap64) * 2
                                if frame >= prevValidStart && frame < prevValidEnd {
                                    let chunkIdx = startOffsetInChunk + offset + i
                                    let w = fadePtr[chunkIdx]
                                    let invW = 1.0 - w
                                    dstBase[slot] = dstBase[slot] * invW + srcPtr[i * 2] * w
                                    dstBase[slot + 1] = dstBase[slot + 1] * invW + srcPtr[i * 2 + 1] * w
                                } else {
                                    dstBase[slot] = srcPtr[i * 2]
                                    dstBase[slot + 1] = srcPtr[i * 2 + 1]
                                }
                            }
                        }

                        // Fast memcpy for non-overlapping frames.
                        if nonOverlapCount > 0 {
                            let copyStartFrame = sliceStartFrame + Int64(overlapCount)
                            let copySrc = srcPtr + overlapCount * 2
                            let startSlot = Int(((copyStartFrame % cap64) + cap64) % cap64)
                            let first = min(nonOverlapCount, cap - startSlot)
                            let second = nonOverlapCount - first
                            memcpy(dstBase + startSlot * 2, copySrc, first * 2 * MemoryLayout<Float>.stride)
                            if second > 0 {
                                memcpy(dstBase, copySrc + first * 2, second * 2 * MemoryLayout<Float>.stride)
                            }
                        }
                    }
                }
            }

            let sliceEndFrame = sliceStartFrame + Int64(sliceCount)
            if vocalValidEnd == 0 || safeStart <= vocalValidStart {
                vocalValidStart = max(safeStart, currentMixHead)
            }
            vocalValidEnd = max(vocalValidEnd, sliceEndFrame)
            let minValidStart = vocalValidEnd - cap64
            if vocalValidStart < minValidStart {
                vocalValidStart = minValidStart
            }
            if vocalValidEnd > lastRenderedFrame, lastPublishedStatus != .active {
                becameActive = true
            }
            os_unfair_lock_unlock(&renderLock)

            offset += sliceCount
        }

        if becameActive {
            publishStatus(.active)
        }
    }

    // MARK: - Helpers

    private func resolveStatusLocked() -> KaraokeVocalStatus {
        guard _isEnabled else { return .idle }
        if _channels > 2 { return .unavailable }
        if !cachedModelAvailable { return .unavailable }
        switch mode {
        case .fullTrackReady:
            return .active
        case .preparingFullTrack(_, let progress):
            return .preparing(progress: progress)
        case .streamingFallback:
            if vocalValidEnd > lastRenderedFrame { return .active }
            return .preparing(progress: nil)
        case .idle:
            return .preparing(progress: nil)
        }
    }

    private func ensureMixRing(sampleRate: Double) {
        let required = max(1, Int((sampleRate * Self.ringDurationSeconds).rounded()))
        os_unfair_lock_lock(&mixLock)
        if mixCapacityFrames == required && mixRing.count == required * 2 {
            os_unfair_lock_unlock(&mixLock)
            return
        }
        os_unfair_lock_unlock(&mixLock)

        // Allocate outside lock.
        let newRing = [Float](repeating: 0, count: required * 2)
        var oldRing: [Float] = []
        os_unfair_lock_lock(&mixLock)
        if mixCapacityFrames != required || mixRing.count != required * 2 {
            oldRing = mixRing
            mixRing = newRing
            mixCapacityFrames = required
            mixHeadFrame = 0
            mixTailFrame = 0
        }
        os_unfair_lock_unlock(&mixLock)
        _ = oldRing
    }

    private func ensureVocalRing(sampleRate: Double) {
        let required = max(1, Int((sampleRate * Self.ringDurationSeconds).rounded()))
        os_unfair_lock_lock(&renderLock)
        if vocalCapacityFrames == required && vocalRing.count == required * 2 {
            os_unfair_lock_unlock(&renderLock)
            return
        }
        os_unfair_lock_unlock(&renderLock)

        // Allocate outside lock.
        let newRing = [Float](repeating: 0, count: required * 2)
        var oldRing: [Float] = []
        os_unfair_lock_lock(&renderLock)
        if case .streamingFallback = mode, vocalCapacityFrames != required || vocalRing.count != required * 2 {
            oldRing = vocalRing
            vocalRing = newRing
            vocalCapacityFrames = required
            vocalValidStart = 0
            vocalValidEnd = 0
        }
        os_unfair_lock_unlock(&renderLock)
        _ = oldRing
    }

    private func updateSmoothAlpha(sampleRate: Double) {
        let sr = max(sampleRate, 8_000)
        smoothAlpha = Float(1.0 - exp(-1.0 / (0.025 * sr)))
    }

    private func publishStatus(_ status: KaraokeVocalStatus) {
        os_unfair_lock_lock(&renderLock)
        guard lastPublishedStatus != status else {
            os_unfair_lock_unlock(&renderLock)
            return
        }
        lastPublishedStatus = status
        let handler = onStatusChanged
        os_unfair_lock_unlock(&renderLock)
        handler?(status)
    }

    @inline(__always)
    private static func softLimit(_ x: Float) -> Float {
        let threshold: Float = 0.98
        let headroom: Float = 0.02
        if x > threshold {
            return threshold + headroom * tanh((x - threshold) / headroom)
        } else if x < -threshold {
            return -threshold + headroom * tanh((x + threshold) / headroom)
        }
        return x
    }
}
