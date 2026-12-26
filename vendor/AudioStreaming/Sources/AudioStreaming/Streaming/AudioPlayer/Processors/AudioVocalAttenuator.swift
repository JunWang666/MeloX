import Foundation

public protocol AudioVocalAttenuator: AnyObject {
    var isEnabled: Bool { get }
    func reset(sampleRate: Double, channels: Int, startFrameOffset: Int64)
    func ingestDecodedFrames(_ frames: UnsafePointer<Float>, frameCount: Int, at streamFrameOffset: Int64)
    func markEndOfStream(at totalFrames: Int64)
    func processRenderFrames(_ buffer: UnsafeMutablePointer<Float>, frameCount: Int, at streamFrameOffset: Int64)
}
