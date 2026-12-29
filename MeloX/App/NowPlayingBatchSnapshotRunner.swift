#if DEBUG && targetEnvironment(simulator)
import Foundation
import SwiftUI
import UIKit

struct BatchSnapshotScenario: Identifiable {
    let id: String
    let group: String
    let label: String
    let size: CGSize
    let page: NowPlayingPage
    var showsWindowChrome: Bool = false
    var fullScreenLyrics: Bool = false
    var foliaExpanded: Bool = false
    var foliaInitialTab: FoliaCardTab = .playback
    var isPlaying: Bool = false
    var karaokeEnabled: Bool = false
    var karaokeLevel: Float = 0.35
    var karaokeProgress: Double? = nil
    var karaokeExpanded: Bool = false

    static let all: [BatchSnapshotScenario] = [
        // iPhone (393×852)
        .init(id: "iphone-artwork", group: "iPhone (393×852)", label: "Artwork", size: CGSize(width: 393, height: 852), page: .artwork),
        .init(id: "iphone-artwork-playing", group: "iPhone (393×852)", label: "Artwork (Playing)", size: CGSize(width: 393, height: 852), page: .artwork, isPlaying: true),
        .init(id: "iphone-lyrics", group: "iPhone (393×852)", label: "Lyrics", size: CGSize(width: 393, height: 852), page: .lyrics),
        .init(id: "iphone-queue", group: "iPhone (393×852)", label: "Queue", size: CGSize(width: 393, height: 852), page: .queue),
        .init(id: "iphone-comments", group: "iPhone (393×852)", label: "Comments", size: CGSize(width: 393, height: 852), page: .comments),
        .init(id: "iphone-karaoke", group: "iPhone (393×852)", label: "Karaoke Expanded + Toast", size: CGSize(width: 393, height: 852), page: .lyrics, karaokeEnabled: true, karaokeLevel: 0.35, karaokeProgress: 0.42, karaokeExpanded: true),
        .init(id: "iphone-folia", group: "iPhone (393×852)", label: "Folia Collapsed", size: CGSize(width: 393, height: 852), page: .lyrics, fullScreenLyrics: true),
        .init(id: "iphone-folia-karaoke", group: "iPhone (393×852)", label: "Folia Expanded · Karaoke Tab", size: CGSize(width: 393, height: 852), page: .lyrics, fullScreenLyrics: true, foliaExpanded: true, foliaInitialTab: .karaoke, karaokeEnabled: true, karaokeLevel: 0.25, karaokeProgress: 0.42),

        // iPhone Duo Outer (466×678)
        .init(id: "duo-outer-artwork", group: "iPhone Duo Outer (466×678)", label: "Artwork", size: CGSize(width: 466, height: 678), page: .artwork),
        .init(id: "duo-outer-lyrics", group: "iPhone Duo Outer (466×678)", label: "Lyrics", size: CGSize(width: 466, height: 678), page: .lyrics),
        .init(id: "duo-outer-queue", group: "iPhone Duo Outer (466×678)", label: "Queue", size: CGSize(width: 466, height: 678), page: .queue),
        .init(id: "duo-outer-karaoke", group: "iPhone Duo Outer (466×678)", label: "Karaoke Expanded + Toast", size: CGSize(width: 466, height: 678), page: .lyrics, karaokeEnabled: true, karaokeLevel: 0.35, karaokeProgress: 0.68, karaokeExpanded: true),
        .init(id: "duo-outer-folia", group: "iPhone Duo Outer (466×678)", label: "Folia Collapsed", size: CGSize(width: 466, height: 678), page: .lyrics, fullScreenLyrics: true),
        .init(id: "duo-outer-folia-expanded", group: "iPhone Duo Outer (466×678)", label: "Folia Expanded", size: CGSize(width: 466, height: 678), page: .lyrics, fullScreenLyrics: true, foliaExpanded: true),

        // iPhone Duo Inner (669×951)
        .init(id: "duo-inner-artwork", group: "iPhone Duo Inner (669×951)", label: "Artwork", size: CGSize(width: 669, height: 951), page: .artwork),
        .init(id: "duo-inner-lyrics", group: "iPhone Duo Inner (669×951)", label: "Lyrics", size: CGSize(width: 669, height: 951), page: .lyrics),
        .init(id: "duo-inner-queue", group: "iPhone Duo Inner (669×951)", label: "Queue", size: CGSize(width: 669, height: 951), page: .queue),

        // iPadOS Window Sizes
        .init(id: "ipad-320x420-artwork", group: "iPadOS Window Sizes", label: "320×420 · Artwork", size: CGSize(width: 320, height: 420), page: .artwork, showsWindowChrome: true),
        .init(id: "ipad-320x420-lyrics", group: "iPadOS Window Sizes", label: "320×420 · Lyrics", size: CGSize(width: 320, height: 420), page: .lyrics, showsWindowChrome: true),
        .init(id: "ipad-320x420-queue", group: "iPadOS Window Sizes", label: "320×420 · Queue", size: CGSize(width: 320, height: 420), page: .queue, showsWindowChrome: true),
        .init(id: "ipad-320x420-comments", group: "iPadOS Window Sizes", label: "320×420 · Comments", size: CGSize(width: 320, height: 420), page: .comments, showsWindowChrome: true),
        .init(id: "ipad-349x514-artwork", group: "iPadOS Window Sizes", label: "349×514 · Artwork", size: CGSize(width: 349, height: 514), page: .artwork, showsWindowChrome: true),
        .init(id: "ipad-349x514-queue", group: "iPadOS Window Sizes", label: "349×514 · Queue", size: CGSize(width: 349, height: 514), page: .queue, showsWindowChrome: true),
        .init(id: "ipad-361x455-queue", group: "iPadOS Window Sizes", label: "361×455 · Queue", size: CGSize(width: 361, height: 455), page: .queue, showsWindowChrome: true),
        .init(id: "ipad-402x533-artwork", group: "iPadOS Window Sizes", label: "402×533 · Artwork", size: CGSize(width: 402, height: 533), page: .artwork, showsWindowChrome: true),
        .init(id: "ipad-560x380-artwork", group: "iPadOS Window Sizes", label: "560×380 · Compact Landscape Artwork", size: CGSize(width: 560, height: 380), page: .artwork, showsWindowChrome: true),
        .init(id: "ipad-560x380-lyrics", group: "iPadOS Window Sizes", label: "560×380 · Compact Landscape Lyrics", size: CGSize(width: 560, height: 380), page: .lyrics, showsWindowChrome: true),
        .init(id: "ipad-720x520-lyrics", group: "iPadOS Window Sizes", label: "720×520 · Min Split Lyrics", size: CGSize(width: 720, height: 520), page: .lyrics, showsWindowChrome: true),
        .init(id: "ipad-720x520-queue", group: "iPadOS Window Sizes", label: "720×520 · Min Split Queue", size: CGSize(width: 720, height: 520), page: .queue, showsWindowChrome: true),

        // iPadOS Fullscreen (1194×834)
        .init(id: "ipad-1194x834-playing", group: "iPadOS Fullscreen (1194×834)", label: "Split · Playing (Full Artwork Shadow)", size: CGSize(width: 1194, height: 834), page: .lyrics, showsWindowChrome: true, isPlaying: true),
        .init(id: "ipad-1194x834-lyrics", group: "iPadOS Fullscreen (1194×834)", label: "Split · Lyrics", size: CGSize(width: 1194, height: 834), page: .lyrics, showsWindowChrome: true),
        .init(id: "ipad-1194x834-queue", group: "iPadOS Fullscreen (1194×834)", label: "Split · Queue", size: CGSize(width: 1194, height: 834), page: .queue, showsWindowChrome: true),
        .init(id: "ipad-1194x834-comments", group: "iPadOS Fullscreen (1194×834)", label: "Split · Comments", size: CGSize(width: 1194, height: 834), page: .comments, showsWindowChrome: true),
        .init(id: "ipad-1194x834-karaoke", group: "iPadOS Fullscreen (1194×834)", label: "Split · Karaoke Expanded + Toast", size: CGSize(width: 1194, height: 834), page: .lyrics, showsWindowChrome: true, karaokeEnabled: true, karaokeLevel: 0.35, karaokeProgress: 0.52, karaokeExpanded: true),
        .init(id: "ipad-1194x834-folia", group: "iPadOS Fullscreen (1194×834)", label: "Folia Collapsed", size: CGSize(width: 1194, height: 834), page: .lyrics, fullScreenLyrics: true),
        .init(id: "ipad-1194x834-folia-expanded", group: "iPadOS Fullscreen (1194×834)", label: "Folia Expanded", size: CGSize(width: 1194, height: 834), page: .lyrics, fullScreenLyrics: true, foliaExpanded: true),
        .init(id: "ipad-1194x834-folia-karaoke", group: "iPadOS Fullscreen (1194×834)", label: "Folia Expanded · Karaoke Tab", size: CGSize(width: 1194, height: 834), page: .lyrics, fullScreenLyrics: true, foliaExpanded: true, foliaInitialTab: .karaoke, karaokeEnabled: true, karaokeLevel: 0.15),
    ]
}

struct NowPlayingBatchSnapshotHostView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(NeteaseAPI.self) private var api
    @Environment(LibraryStore.self) private var library
    @Environment(CloudMusicStore.self) private var cloud
    @Environment(DownloadStore.self) private var downloads
    @Environment(PlayerStore.self) private var player
    @Environment(ListenTogetherStore.self) private var listenTogether
    @Environment(LyricsStore.self) private var lyrics
    @Environment(FloatingLyricsController.self) private var floatingLyrics
    @Environment(LyricsNotificationController.self) private var lyricsNotifications
    @Environment(ScreenAwakeCoordinator.self) private var screenAwakeCoordinator
    @Environment(AppReleaseNotesStore.self) private var releaseNotes

    @State private var statusText = "Preparing batch snapshots…"
    @State private var didStart = false

    var body: some View {
        ZStack {
            Color(red: 0.06, green: 0.07, blue: 0.11).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                    .tint(.white)
                Text(statusText)
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
        }
        .task {
            guard !didStart else { return }
            didStart = true
            await runBatch()
        }
    }

    private struct ManifestItem: Codable {
        let id: String
        let group: String
        let label: String
        let file: String
        let logicalWidth: Int
        let logicalHeight: Int
        let pixelWidth: Int
        let pixelHeight: Int
        let variance: Double
        let ok: Bool
        let error: String?
    }

    private struct DoneMarker: Codable {
        let total: Int
        let passed: Int
        let failed: Int
        let outputDir: String
        let elapsedSeconds: Double
    }

    @MainActor
    private func runBatch() async {
        let startedAt = Date()
        let outputDir: URL = {
            if let custom = MeloXDesignPreview.batchSnapshotOutputPath, !custom.isEmpty {
                return URL(fileURLWithPath: custom, isDirectory: true)
            }
            return FileManager.default.temporaryDirectory.appendingPathComponent("melox-batch-snapshots", isDirectory: true)
        }()
        try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        guard let windowScene = await waitForWindowScene() else {
            let done = DoneMarker(total: 0, passed: 0, failed: 1, outputDir: outputDir.path, elapsedSeconds: 0)
            if let data = try? JSONEncoder().encode(done) {
                try? data.write(to: outputDir.appendingPathComponent("DONE.json"))
            }
            statusText = "No active UIWindowScene"
            return
        }

        let scenarios = BatchSnapshotScenario.all
        var items: [ManifestItem] = []

        for (index, scenario) in scenarios.enumerated() {
            statusText = "Rendering \(index + 1)/\(scenarios.count): \(scenario.id)"
            let karaokeStatus: KaraokeVocalStatus = {
                if let progress = scenario.karaokeProgress {
                    return .preparing(progress: progress)
                }
                return scenario.karaokeEnabled ? .active : .idle
            }()

            player.loadDesignPreviewState(
                isPlaying: scenario.isPlaying,
                karaokeEnabled: scenario.karaokeEnabled,
                karaokeVocalLevel: scenario.karaokeLevel,
                karaokeStatus: karaokeStatus
            )
            lyrics.loadDesignPreviewLyrics(for: player.currentSong)

            let rootView = Group {
                NowPlayingView(
                    initialPage: scenario.page,
                    initialFullScreenLyrics: scenario.fullScreenLyrics
                )
                .frame(width: scenario.size.width, height: scenario.size.height)
                .overlay(alignment: .topLeading) {
                    if scenario.showsWindowChrome {
                        simulatedTrafficLights
                            .padding(.leading, 12)
                            .padding(.top, 12)
                            .allowsHitTesting(false)
                    }
                }
            }
            .environment(settings)
            .environment(api)
            .environment(library)
            .environment(cloud)
            .environment(downloads)
            .environment(player)
            .environment(listenTogether)
            .environment(lyrics)
            .environment(floatingLyrics)
            .environment(lyricsNotifications)
            .environment(screenAwakeCoordinator)
            .environment(releaseNotes)
            .environment(\.effectiveLyricsRefreshRate, settings.lyricsRefreshRate)
            .environment(\.locale, settings.appLanguage.locale)
            .environment(\.previewKaraokeControlExpanded, scenario.karaokeExpanded)
            .environment(\.previewFoliaPlayerExpanded, scenario.foliaExpanded)
            .environment(\.previewFoliaInitialTab, scenario.foliaInitialTab)
            .tint(.red)
            .preferredColorScheme(.dark)

            let host = UIHostingController(rootView: rootView)
            host.view.backgroundColor = .black
            let window = UIWindow(windowScene: windowScene)
            window.frame = CGRect(origin: .zero, size: scenario.size)
            window.overrideUserInterfaceStyle = .dark
            window.backgroundColor = .black
            window.windowLevel = .normal + 1
            window.rootViewController = host
            window.isHidden = false
            window.layoutIfNeeded()
            host.view.layoutIfNeeded()

            let settleMs = index == 0 ? 420 : 240
            try? await Task.sleep(for: .milliseconds(settleMs))
            window.layoutIfNeeded()
            host.view.layoutIfNeeded()

            let format = UIGraphicsImageRendererFormat()
            format.scale = 2.0
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
            let image = renderer.image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }

            window.isHidden = true
            window.rootViewController = nil

            let filename = "\(scenario.id).png"
            let fileURL = outputDir.appendingPathComponent(filename)
            let pngData = image.pngData()
            let variance = image.cgImage.map(luminanceVariance(of:)) ?? 0
            var errorMessage: String?
            if let pngData {
                do {
                    try pngData.write(to: fileURL)
                    if variance < 2.0 {
                        errorMessage = "low variance (\(String(format: "%.2f", variance)))"
                    }
                } catch {
                    errorMessage = error.localizedDescription
                }
            } else {
                errorMessage = "pngData() returned nil"
            }

            items.append(
                ManifestItem(
                    id: scenario.id,
                    group: scenario.group,
                    label: scenario.label,
                    file: filename,
                    logicalWidth: Int(scenario.size.width),
                    logicalHeight: Int(scenario.size.height),
                    pixelWidth: image.cgImage?.width ?? 0,
                    pixelHeight: image.cgImage?.height ?? 0,
                    variance: variance,
                    ok: errorMessage == nil,
                    error: errorMessage
                )
            )
        }

        let passed = items.filter(\.ok).count
        let failed = items.count - passed
        let elapsed = Date().timeIntervalSince(startedAt)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let manifestData = try? encoder.encode(items) {
            try? manifestData.write(to: outputDir.appendingPathComponent("manifest.json"))
        }
        writeGallery(items: items, outDir: outputDir, elapsed: elapsed)

        let done = DoneMarker(total: items.count, passed: passed, failed: failed, outputDir: outputDir.path, elapsedSeconds: elapsed)
        if let doneData = try? encoder.encode(done) {
            try? doneData.write(to: outputDir.appendingPathComponent("DONE.json"))
        }
        statusText = "Done: \(passed)/\(items.count) passed in \(String(format: "%.1f", elapsed))s"
    }

    private func waitForWindowScene() async -> UIWindowScene? {
        for _ in 0..<25 {
            if let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }) {
                return scene
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }

    private var simulatedTrafficLights: some View {
        HStack(spacing: 6) {
            Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34)).frame(width: 9, height: 9)
            Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18)).frame(width: 9, height: 9)
            Circle().fill(Color(red: 0.15, green: 0.78, blue: 0.33)).frame(width: 9, height: 9)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: .capsule)
        .overlay {
            Capsule().stroke(.white.opacity(0.22), lineWidth: 0.5)
        }
    }

    private func luminanceVariance(of image: CGImage) -> Double {
        let w = 64
        let h = 64
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return 0
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var sum = 0.0
        var sumSq = 0.0
        let count = Double(w * h)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let lum = 0.2126 * Double(pixels[i]) + 0.7152 * Double(pixels[i + 1]) + 0.0722 * Double(pixels[i + 2])
            sum += lum
            sumSq += lum * lum
        }
        let mean = sum / count
        return max(0, (sumSq / count) - mean * mean)
    }

    private func writeGallery(items: [ManifestItem], outDir: URL, elapsed: Double) {
        var groups: [(String, [ManifestItem])] = []
        for item in items {
            if let idx = groups.firstIndex(where: { $0.0 == item.group }) {
                groups[idx].1.append(item)
            } else {
                groups.append((item.group, [item]))
            }
        }

        var bodyHTML = ""
        for (groupName, groupItems) in groups {
            bodyHTML += "<section><h2>\(groupName)</h2><div class='grid'>"
            for item in groupItems {
                let badge = item.ok ? "OK" : "FAIL: \(item.error ?? "unknown")"
                let badgeClass = item.ok ? "ok" : "fail"
                bodyHTML += """
                <figure>
                  <img src="\(item.file)" loading="lazy" alt="\(item.label)">
                  <figcaption>
                    <strong>\(item.label)</strong>
                    <span>\(item.logicalWidth)×\(item.logicalHeight) pt · \(item.pixelWidth)×\(item.pixelHeight) px · <em class='\(badgeClass)'>\(badge)</em></span>
                  </figcaption>
                </figure>
                """
            }
            bodyHTML += "</div></section>"
        }

        let passed = items.filter(\.ok).count
        let html = """
        <!doctype html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8">
          <title>MeloX UIHostingController Batch Snapshots</title>
          <style>
            body { margin: 0; padding: 28px; background: #0e1017; color: #f3f5fa; font-family: -apple-system, BlinkMacSystemFont, sans-serif; }
            h1 { font-size: 22px; margin: 0 0 6px; }
            p.meta { color: #9aa3b2; margin: 0 0 28px; font-size: 13px; }
            h2 { font-size: 16px; margin: 28px 0 12px; color: #d5dbe6; }
            .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(260px, 1fr)); gap: 18px; }
            figure { margin: 0; background: #181b25; border: 1px solid rgba(255,255,255,0.08); border-radius: 14px; overflow: hidden; }
            img { width: 100%; height: auto; display: block; background: #000; }
            figcaption { padding: 10px 12px; display: flex; flex-direction: column; gap: 3px; font-size: 12px; }
            figcaption span { color: #9aa3b2; font-variant-numeric: tabular-nums; }
            em.ok { color: #5bd68f; font-style: normal; }
            em.fail { color: #ff6b6b; font-style: normal; }
          </style>
        </head>
        <body>
          <h1>MeloX · 原生 SwiftUI 批量快照（单次启动）</h1>
          <p class="meta">通过 \(passed)/\(items.count) · 总耗时 \(String(format: "%.1f", elapsed))s · 保留完整 UIViewRepresentable / MelismaKit / Liquid Glass。</p>
          \(bodyHTML)
        </body>
        </html>
        """
        try? html.write(to: outDir.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
    }
}
#endif
