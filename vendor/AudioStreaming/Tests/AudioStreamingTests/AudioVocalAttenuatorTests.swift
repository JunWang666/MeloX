import AVFoundation
import XCTest
@testable import AudioStreaming

final class AudioVocalAttenuatorTests: XCTestCase {
    func testIngestedAndRenderedFramesMatchAcrossWrapAroundAndSeek() async throws {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: "audio", withExtension: "flac", subdirectory: "Fixtures")
        )
        let session = SampleBufferAudioSession()
        // Use a small ring buffer (0.5s) to force multiple wrap-arounds during playback.
        let player = AudioPlayer(
            configuration: AudioPlayerConfiguration(
                bufferSizeInSeconds: 0.5,
                secondsRequiredToStartPlaying: 0.1,
                gracePeriodAfterSeekInSeconds: 0.05
            ),
            sampleBufferSession: session
        )
        let probe = FrameAlignmentProbe()
        player.vocalAttenuator = probe
        player.volume = 0
        player.play(url: url)
        defer { player.stop() }

        try await until { player.state == .playing }
        player.setPresentationEnabled(true)
        try await until { probe.matchedFrames >= 44_100 }
        XCTAssertEqual(probe.mismatchedFrames, 0, "Ingested and rendered frames must align across buffer wrap-around")
        XCTAssertGreaterThan(probe.resetCount, 0)

        let resetsBeforeSeek = probe.resetCount
        let matchedBeforeSeek = probe.matchedFrames
        player.seek(to: 1.5)
        try await until { !player.isSeeking && probe.resetCount > resetsBeforeSeek && probe.matchedFrames > matchedBeforeSeek + 22_050 }
        let expectedSeekOffset = Int64((1.5 * 44_100.0).rounded())
        XCTAssertLessThanOrEqual(abs(probe.lastResetStartFrameOffset - expectedSeekOffset), 1, "Seek reset must report absolute stream startFrameOffset")
        XCTAssertEqual(probe.mismatchedFrames, 0, "Ingested and rendered frames must align after seek")
    }

    private func until(
        timeout: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            try await Task.sleep(nanoseconds: 15_000_000)
        }
        guard condition() else {
            XCTFail("Timed out waiting for vocal attenuator condition", file: file, line: line)
            throw CancellationError()
        }
    }

    private final class FrameAlignmentProbe: AudioVocalAttenuator {
        private let lock = NSLock()
        private var channels = 2
        private var samplesByOffset: [Int64: (Float, Float)] = [:]
        private var _matchedFrames = 0
        private var _mismatchedFrames = 0
        private var _resetCount = 0
        private var _lastResetStartFrameOffset: Int64 = 0

        var isEnabled: Bool { true }
        var matchedFrames: Int { lock.withLock { _matchedFrames } }
        var mismatchedFrames: Int { lock.withLock { _mismatchedFrames } }
        var resetCount: Int { lock.withLock { _resetCount } }
        var lastResetStartFrameOffset: Int64 { lock.withLock { _lastResetStartFrameOffset } }

        func reset(sampleRate: Double, channels: Int, startFrameOffset: Int64) {
            lock.withLock {
                self.channels = channels
                samplesByOffset.removeAll(keepingCapacity: true)
                _resetCount += 1
                _lastResetStartFrameOffset = startFrameOffset
            }
        }

        func ingestDecodedFrames(_ frames: UnsafePointer<Float>, frameCount: Int, at streamFrameOffset: Int64) {
            lock.withLock {
                for i in 0..<frameCount {
                    let l = frames[i * channels]
                    let r = channels > 1 ? frames[i * channels + 1] : l
                    samplesByOffset[streamFrameOffset + Int64(i)] = (l, r)
                }
            }
        }

        func markEndOfStream(at totalFrames: Int64) {}

        func processRenderFrames(_ buffer: UnsafeMutablePointer<Float>, frameCount: Int, at streamFrameOffset: Int64) {
            lock.withLock {
                for i in 0..<frameCount {
                    let idx = streamFrameOffset + Int64(i)
                    let l = buffer[i * channels]
                    let r = channels > 1 ? buffer[i * channels + 1] : l
                    if let expected = samplesByOffset.removeValue(forKey: idx) {
                        if abs(expected.0 - l) < 1e-6 && abs(expected.1 - r) < 1e-6 {
                            _matchedFrames += 1
                        } else {
                            _mismatchedFrames += 1
                        }
                    } else {
                        _mismatchedFrames += 1
                    }
                }
            }
        }
    }
}
