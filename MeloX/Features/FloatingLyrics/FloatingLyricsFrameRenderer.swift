import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import SwiftUI
import UIKit

@MainActor
final class FloatingLyricsFrameRenderer {
    static let classicRenderSize = CGSize(width: 960, height: 320)
    static let fullScreenRenderSize = CGSize(width: 640, height: 360)
    static let renderSize = classicRenderSize
    static let classicFrameDuration = CMTime(value: 1, timescale: 60)
    static let fullScreenFrameDuration = CMTime(value: 1, timescale: 60)
    static let presentationLeadTime = CMTime(value: 1, timescale: 60)

    private let player: PlayerStore
    private let settings: AppSettings

    private var classicRenderer: ImageRenderer<FloatingLyricsClassicRootView>?
    private var fullScreenRenderer: ImageRenderer<FloatingLyricsFullScreenRootView>?
    private var pixelBufferPools: [PixelBufferSizeKey: CVPixelBufferPool] = [:]
    private var formatDescriptions: [PixelBufferSizeKey: CMVideoFormatDescription] = [:]

    private struct PixelBufferSizeKey: Hashable {
        let width: Int
        let height: Int
    }

    private struct FloatingLyricsClassicRootView: View {
        let presentation: FloatingLyricsPresentation
        let artworkImage: CGImage?
        let blurredArtworkImage: CGImage?
        let player: PlayerStore
        let settings: AppSettings
        let size: CGSize

        var body: some View {
            FloatingLyricsContentView(
                presentation: presentation,
                artworkImage: artworkImage,
                blurredArtworkImage: blurredArtworkImage
            )
            .frame(width: size.width, height: size.height)
            .environment(player)
            .environment(settings)
            .environment(\.effectiveLyricsRefreshRate, .fps60)
        }
    }

    private struct FloatingLyricsFullScreenRootView: View {
        let snapshot: FloatingLyricsFullScreenSnapshot
        let player: PlayerStore
        let settings: AppSettings
        let size: CGSize

        var body: some View {
            FloatingLyricsFullScreenContentView(snapshot: snapshot)
                .frame(width: size.width, height: size.height)
                .environment(player)
                .environment(settings)
                .environment(\.effectiveLyricsRefreshRate, .fps60)
        }
    }

    init(player: PlayerStore, settings: AppSettings) {
        self.player = player
        self.settings = settings
    }

    func makeSampleBuffer(
        presentation: FloatingLyricsPresentation,
        artworkImage: CGImage?,
        blurredArtworkImage: CGImage? = nil,
        presentationTime: CMTime,
        frameDuration: CMTime = FloatingLyricsFrameRenderer.classicFrameDuration
    ) -> CMSampleBuffer? {
        let size = Self.classicRenderSize
        let rootView = FloatingLyricsClassicRootView(
            presentation: presentation,
            artworkImage: artworkImage,
            blurredArtworkImage: blurredArtworkImage,
            player: player,
            settings: settings,
            size: size
        )
        let renderer: ImageRenderer<FloatingLyricsClassicRootView>
        if let existing = classicRenderer {
            existing.content = rootView
            renderer = existing
        } else {
            let created = ImageRenderer(content: rootView)
            created.isOpaque = false
            created.scale = 1
            created.proposedSize = ProposedViewSize(size)
            classicRenderer = created
            renderer = created
        }

        return makeSampleBuffer(
            size: size,
            isOpaque: false,
            frameDuration: frameDuration,
            presentationTime: presentationTime
        ) { context in
            renderer.render { _, draw in
                draw(context)
            }
        }
    }

    func makeFullScreenSampleBuffer(
        snapshot: FloatingLyricsFullScreenSnapshot,
        presentationTime: CMTime,
        frameDuration: CMTime = FloatingLyricsFrameRenderer.fullScreenFrameDuration
    ) -> CMSampleBuffer? {
        let size = Self.fullScreenRenderSize
        let rootView = FloatingLyricsFullScreenRootView(
            snapshot: snapshot,
            player: player,
            settings: settings,
            size: size
        )
        let renderer: ImageRenderer<FloatingLyricsFullScreenRootView>
        if let existing = fullScreenRenderer {
            existing.content = rootView
            renderer = existing
        } else {
            let created = ImageRenderer(content: rootView)
            created.isOpaque = true
            created.scale = 1
            created.proposedSize = ProposedViewSize(size)
            fullScreenRenderer = created
            renderer = created
        }

        return makeSampleBuffer(
            size: size,
            isOpaque: true,
            frameDuration: frameDuration,
            presentationTime: presentationTime
        ) { context in
            renderer.render { _, draw in
                draw(context)
            }
        }
    }

    func resetCaches() {
        classicRenderer = nil
        fullScreenRenderer = nil
        pixelBufferPools.removeAll()
        formatDescriptions.removeAll()
    }

    private func makeSampleBuffer(
        size: CGSize,
        isOpaque: Bool,
        frameDuration: CMTime,
        presentationTime: CMTime,
        draw: (CGContext) -> Void
    ) -> CMSampleBuffer? {
        guard let pixelBuffer = renderPixelBuffer(size: size, isOpaque: isOpaque, draw: draw),
              let formatDescription = cachedFormatDescription(for: pixelBuffer, size: size) else {
            return nil
        }

        var timing = CMSampleTimingInfo(
            duration: frameDuration,
            presentationTimeStamp: presentationTime,
            decodeTimeStamp: .invalid
        )
        var sampleBuffer: CMSampleBuffer?
        let status = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDescription,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer
        )
        guard status == noErr, let sampleBuffer else { return nil }
        return sampleBuffer
    }

    private func pixelBufferPool(for width: Int, height: Int) -> CVPixelBufferPool? {
        let key = PixelBufferSizeKey(width: width, height: height)
        if let existing = pixelBufferPools[key] {
            return existing
        }
        let poolAttributes: [CFString: Any] = [
            kCVPixelBufferPoolMinimumBufferCountKey: 4,
        ]
        let bufferAttributes: [CFString: Any] = [
            kCVPixelBufferWidthKey: width,
            kCVPixelBufferHeightKey: height,
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferMetalCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:],
        ]
        var pool: CVPixelBufferPool?
        let status = CVPixelBufferPoolCreate(
            kCFAllocatorDefault,
            poolAttributes as CFDictionary,
            bufferAttributes as CFDictionary,
            &pool
        )
        guard status == kCVReturnSuccess, let pool else { return nil }
        pixelBufferPools[key] = pool
        return pool
    }

    private func renderPixelBuffer(
        size: CGSize,
        isOpaque: Bool,
        draw: (CGContext) -> Void
    ) -> CVPixelBuffer? {
        let width = Int(size.width)
        let height = Int(size.height)
        var pixelBuffer: CVPixelBuffer?

        if let pool = pixelBufferPool(for: width, height: height) {
            let status = CVPixelBufferPoolCreatePixelBuffer(
                kCFAllocatorDefault,
                pool,
                &pixelBuffer
            )
            if status != kCVReturnSuccess {
                pixelBuffer = nil
            }
        }

        if pixelBuffer == nil {
            let attributes: [CFString: Any] = [
                kCVPixelBufferCGImageCompatibilityKey: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey: true,
                kCVPixelBufferMetalCompatibilityKey: true,
                kCVPixelBufferIOSurfacePropertiesKey: [:],
            ]
            let status = CVPixelBufferCreate(
                kCFAllocatorDefault,
                width,
                height,
                kCVPixelFormatType_32BGRA,
                attributes as CFDictionary,
                &pixelBuffer
            )
            guard status == kCVReturnSuccess else { return nil }
        }

        guard let pixelBuffer else { return nil }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer {
            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
        }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            return nil
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.union(
            CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)
        )
        guard let context = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else {
            return nil
        }

        if !isOpaque {
            context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        }
        draw(context)
        return pixelBuffer
    }

    private func cachedFormatDescription(
        for pixelBuffer: CVPixelBuffer,
        size: CGSize
    ) -> CMVideoFormatDescription? {
        let key = PixelBufferSizeKey(width: Int(size.width), height: Int(size.height))
        if let existing = formatDescriptions[key] {
            return existing
        }
        var formatDescription: CMVideoFormatDescription?
        let status = CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDescription
        )
        guard status == noErr, let formatDescription else { return nil }
        formatDescriptions[key] = formatDescription
        return formatDescription
    }
}
