import AppKit
import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Lightweight stubs for standalone pure-Swift ImageRenderer checks

enum L10n {
    static func string(_ key: String) -> String {
        switch key {
        case "ui.karaoke.preparing": return "正在分离人声…"
        case "ui.karaoke.title": return "K 歌模式"
        case "ui.karaoke.vocal_level": return "人声强度"
        case "ui.common.cancel": return "取消"
        case "ui.player.mixing": return "混音中"
        case "ui.player.up_next": return "接下来播放"
        default: return key
        }
    }

    static func percent(_ value: Double) -> String {
        "\(Int((min(max(value, 0), 1) * 100).rounded()))%"
    }
}

struct LocalMusicFolderAccess: Equatable, Sendable {}

struct ArtworkDetailPalette: Equatable, Sendable {
    let backgroundRGB: SIMD3<Double>
    let accentRGB: SIMD3<Double>
    let prefersDarkAppearance: Bool
}

struct ArtworkFlowingLightPalette: Equatable, Sendable {
    let displayColorsRGB: [SIMD3<Double>]
}

struct ArtworkDetailAssets: @unchecked Sendable {
    let palette: ArtworkDetailPalette
    let flowingLightPalette: ArtworkFlowingLightPalette
    let blurredBackdropImage: CGImage?
}

struct LyricSyllable: Identifiable, Hashable, Sendable {
    let text: String
    let startTime: TimeInterval
    let endTime: TimeInterval
    var id: String { "\(startTime)-\(endTime)-\(text)" }
}

struct LyricLine: Identifiable, Hashable, Sendable {
    let time: TimeInterval
    let duration: TimeInterval?
    let text: String
    let syllables: [LyricSyllable]
    let romanization: String?
    let translation: String?
    var id: String { "\(time)-\(text)" }
    var isSyllableSynced: Bool { !syllables.isEmpty }
    var hasTranslation: Bool { !(translation?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) }
    var hasRomanization: Bool { !(romanization?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) }
    init(
        time: TimeInterval,
        duration: TimeInterval? = nil,
        text: String,
        syllables: [LyricSyllable] = [],
        romanization: String? = nil,
        translation: String? = nil
    ) {
        self.time = time
        self.duration = duration
        self.text = text
        self.syllables = syllables
        self.romanization = romanization
        self.translation = translation
    }
}

/// Offline gradient cover stub so ImageRenderer runs instantaneously with zero network I/O.
struct FoliaCrispArtworkView: View {
    let artworkURL: URL?
    let accentColor: Color
    let cornerRadius: CGFloat

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    accentColor.opacity(0.92),
                    Color(red: 0.24, green: 0.16, blue: 0.42),
                    Color(red: 0.08, green: 0.10, blue: 0.20),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(.white.opacity(0.18))
                .frame(width: 66, height: 66)
                .offset(x: -24, y: -22)
            Image(systemName: "music.note")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(.white.opacity(0.88))
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

// MARK: - Karaoke state specimen view

private struct KaraokeCapsuleSpecimen: View {
    let label: String
    let isEnabled: Bool
    let isExpanded: Bool
    let level: CGFloat
    let size: CGFloat = 44
    let expandedHeight: CGFloat = 148

    var body: some View {
        let currentHeight = isExpanded ? expandedHeight : size
        let fillHeight = isExpanded ? currentHeight * level : (isEnabled ? size : 0)

        VStack(spacing: 10) {
            ZStack(alignment: .bottom) {
                Color.white.opacity(isExpanded ? 0.10 : 0.04)

                KaraokeSingGlyph(size: 19)
                    .foregroundStyle(.white.opacity(0.94))
                    .frame(width: size, height: size)

                ZStack(alignment: .bottom) {
                    Color.white.opacity(0.95)
                    KaraokeSingGlyph(size: 19)
                        .foregroundStyle(Color.black.opacity(0.68))
                        .frame(width: size, height: size)
                }
                .mask(alignment: .bottom) {
                    Rectangle().frame(height: max(0, fillHeight))
                }
            }
            .frame(width: size, height: currentHeight, alignment: .bottom)
            .clipShape(.capsule)
            .overlay {
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.45), .white.opacity(0.14), .white.opacity(0.22)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
            }
            .frame(height: expandedHeight, alignment: .bottom)

            Text(label)
                .font(.caption.monospacedDigit().weight(.medium))
                .foregroundStyle(.white.opacity(0.78))
        }
    }
}

private struct KaraokeStatesBoard: View {
    var body: some View {
        VStack(spacing: 34) {
            Text("Apple Music Sing 形态与顶部进度 Toast")
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)

            HStack(alignment: .bottom, spacing: 26) {
                KaraokeCapsuleSpecimen(label: "关闭", isEnabled: false, isExpanded: false, level: 0)
                KaraokeCapsuleSpecimen(label: "已开启", isEnabled: true, isExpanded: false, level: 0.15)
                KaraokeCapsuleSpecimen(label: "15%", isEnabled: true, isExpanded: true, level: 0.15)
                KaraokeCapsuleSpecimen(label: "35%", isEnabled: true, isExpanded: true, level: 0.35)
                KaraokeCapsuleSpecimen(label: "75%", isEnabled: true, isExpanded: true, level: 0.75)
                KaraokeCapsuleSpecimen(label: "100%→退出", isEnabled: true, isExpanded: true, level: 1.0)
            }

            VStack(spacing: 12) {
                KaraokePreparationToastView(status: .preparing(progress: 0.0))
                KaraokePreparationToastView(status: .preparing(progress: 0.42), onCancel: {})
                KaraokePreparationToastView(status: .preparing(progress: 0.88))
                KaraokePreparationToastView(status: .preparing(progress: nil))
            }
        }
        .padding(36)
        .frame(width: 720, height: 500)
        .background(
            LinearGradient(
                colors: [Color(red: 0.30, green: 0.22, blue: 0.18), Color(red: 0.14, green: 0.10, blue: 0.09)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }
}

// MARK: - Runner & Pixel Checks

private struct RenderedEntry {
    let filename: String
    let group: String
    let title: String
    let width: Int
    let height: Int
    let variance: Double
}

@MainActor
private func render<V: View>(
    _ view: V,
    size: CGSize,
    scale: CGFloat = 2.0,
    filename: String,
    group: String,
    title: String,
    outDir: URL,
    minVariance: Double = 8.0
) -> RenderedEntry {
    let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
    renderer.scale = scale
    guard let cgImage = renderer.cgImage else {
        fatalError("ImageRenderer returned nil cgImage for \(filename)")
    }
    let variance = luminanceVariance(of: cgImage)
    precondition(
        variance >= minVariance,
        "Blank or flat image detected for \(filename): variance=\(variance) < \(minVariance)"
    )

    let url = outDir.appendingPathComponent(filename)
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fatalError("Failed to create PNG destination for \(url.path)")
    }
    CGImageDestinationAddImage(dest, cgImage, nil)
    precondition(CGImageDestinationFinalize(dest), "Failed to finalize PNG \(url.path)")

    print(String(format: "  OK %-36s %dx%d  var=%.1f", (filename as NSString).utf8String!, cgImage.width, cgImage.height, variance))
    return RenderedEntry(
        filename: filename,
        group: group,
        title: title,
        width: cgImage.width,
        height: cgImage.height,
        variance: variance
    )
}

private func luminanceVariance(of image: CGImage) -> Double {
    let sampleW = 64
    let sampleH = 64
    var pixels = [UInt8](repeating: 0, count: sampleW * sampleH * 4)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: &pixels,
        width: sampleW,
        height: sampleH,
        bitsPerComponent: 8,
        bytesPerRow: sampleW * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        return 0
    }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))
    var sum = 0.0
    var sumSq = 0.0
    let count = Double(sampleW * sampleH)
    for i in stride(from: 0, to: pixels.count, by: 4) {
        let r = Double(pixels[i])
        let g = Double(pixels[i + 1])
        let b = Double(pixels[i + 2])
        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        sum += lum
        sumSq += lum * lum
    }
    let mean = sum / count
    return max(0, (sumSq / count) - mean * mean)
}

private func writeGallery(entries: [RenderedEntry], outDir: URL) {
    var groups: [(String, [RenderedEntry])] = []
    for entry in entries {
        if let idx = groups.firstIndex(where: { $0.0 == entry.group }) {
            groups[idx].1.append(entry)
        } else {
            groups.append((entry.group, [entry]))
        }
    }

    var bodyHTML = ""
    for (groupName, items) in groups {
        bodyHTML += "<section><h2>\(groupName)</h2><div class='grid'>"
        for item in items {
            bodyHTML += """
            <figure>
              <img src="\(item.filename)" loading="lazy" alt="\(item.title)">
              <figcaption><strong>\(item.title)</strong><span>\(item.width)×\(item.height) · var \(String(format: "%.1f", item.variance))</span></figcaption>
            </figure>
            """
        }
        bodyHTML += "</div></section>"
    }

    let html = """
    <!doctype html>
    <html lang="zh-CN">
    <head>
      <meta charset="utf-8">
      <title>MeloX SwiftUI ImageRenderer Checks</title>
      <style>
        body { margin: 0; padding: 28px; background: #0e1017; color: #f3f5fa; font-family: -apple-system, BlinkMacSystemFont, sans-serif; }
        h1 { font-size: 22px; margin: 0 0 6px; }
        p.meta { color: #9aa3b2; margin: 0 0 28px; font-size: 13px; }
        h2 { font-size: 16px; margin: 28px 0 12px; color: #d5dbe6; }
        .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(280px, 1fr)); gap: 18px; }
        figure { margin: 0; background: #181b25; border: 1px solid rgba(255,255,255,0.08); border-radius: 14px; overflow: hidden; }
        img { width: 100%; height: auto; display: block; background: #000; }
        figcaption { padding: 10px 12px; display: flex; flex-direction: column; gap: 3px; font-size: 12px; }
        figcaption span { color: #9aa3b2; font-variant-numeric: tabular-nums; }
      </style>
    </head>
    <body>
      <h1>MeloX · SwiftUI ImageRenderer 快照（免模拟器）</h1>
      <p class="meta">共 \(entries.count) 张图片，全部通过像素方差非空白断言。</p>
      \(bodyHTML)
    </body>
    </html>
    """
    let htmlURL = outDir.appendingPathComponent("index.html")
    try? html.write(to: htmlURL, atomically: true, encoding: .utf8)
}

@main
struct SwiftUIImageRendererChecks {
    @MainActor
    static func main() {
        _ = NSApplication.shared
        let outPath = CommandLine.arguments.dropFirst().first ?? "build/ui-snapshots/image-renderer"
        let outDir = URL(fileURLWithPath: outPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let palette = FoliaThemePalette(
            background: SIMD3(0.09, 0.08, 0.16),
            primaryText: SIMD3(0.97, 0.97, 1.0),
            secondaryText: SIMD3(0.80, 0.82, 0.90),
            accent: SIMD3(0.56, 0.72, 1.0),
            glow: SIMD3(0.45, 0.65, 1.0),
            meshColors: Array(repeating: SIMD3(0.32, 0.44, 0.82), count: 6),
            keywordPalette: [SIMD3(0.58, 0.78, 1.0), SIMD3(0.98, 0.62, 0.78), SIMD3(0.62, 0.94, 0.82)]
        )
        let dummyCover = URL(string: "https://example.invalid/cover.jpg")!

        var entries: [RenderedEntry] = []
        print("Running SwiftUIImageRendererChecks -> \(outDir.path)")

        // 1. Karaoke states & toast
        entries.append(
            render(
                KaraokeStatesBoard(),
                size: CGSize(width: 720, height: 500),
                filename: "karaoke-capsule-states.png",
                group: "K 歌模式组件",
                title: "球转胶囊各比例 + 顶部进度 Toast",
                outDir: outDir
            )
        )

        // 2. Folia Interlude Hero across 3 form factors
        for (id, label, sz) in [
            ("folia-hero-iphone.png", "iPhone 393×852", CGSize(width: 393, height: 852)),
            ("folia-hero-duo.png", "iPhone Duo 466×678", CGSize(width: 466, height: 678)),
            ("folia-hero-ipad.png", "iPad 1194×834", CGSize(width: 1194, height: 834)),
        ] {
            let hero = ZStack {
                palette.backgroundColor
                FoliaInterludeHeroView(
                    songTitle: "Song of Wings -As One-",
                    artistName: "PROJECT ACES",
                    artworkURL: dummyCover,
                    upcomingLineText: "Let the quiet melody carry us through",
                    palette: palette,
                    visualTime: 2.0,
                    progress: 0.48,
                    audio: .zero,
                    prefersSerif: false,
                    reduceMotion: true
                )
            }
            entries.append(render(hero, size: sz, scale: 1.5, filename: id, group: "Folia 间奏 Hero", title: label, outDir: outDir))
        }

        // 3. Folia Fume continuous track stream: exact sub-pixel rebase invariant + spliced snapshots
        func makeSyntheticCover(topColor: (CGFloat, CGFloat, CGFloat), bottomColor: (CGFloat, CGFloat, CGFloat), accent: (CGFloat, CGFloat, CGFloat)) -> CGImage {
            let side = 256
            let cs = CGColorSpaceCreateDeviceRGB()
            let ctx = CGContext(
                data: nil,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: side * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            let grad = CGGradient(
                colorsSpace: cs,
                colors: [
                    CGColor(red: topColor.0, green: topColor.1, blue: topColor.2, alpha: 1),
                    CGColor(red: bottomColor.0, green: bottomColor.1, blue: bottomColor.2, alpha: 1),
                ] as CFArray,
                locations: [0, 1]
            )!
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: side), end: CGPoint(x: side, y: 0), options: [])
            ctx.setFillColor(CGColor(red: accent.0, green: accent.1, blue: accent.2, alpha: 0.72))
            ctx.fillEllipse(in: CGRect(x: 56, y: 56, width: 144, height: 144))
            ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.35))
            ctx.setLineWidth(4)
            ctx.strokeEllipse(in: CGRect(x: 36, y: 36, width: 184, height: 184))
            return ctx.makeImage()!
        }

        let coverA = makeSyntheticCover(topColor: (0.16, 0.24, 0.56), bottomColor: (0.42, 0.16, 0.44), accent: (0.76, 0.84, 1.0))
        let coverB = makeSyntheticCover(topColor: (0.58, 0.24, 0.28), bottomColor: (0.16, 0.18, 0.34), accent: (1.0, 0.74, 0.56))

        let songALines = [
            LyricLine(time: 10.0, duration: 3.5, text: "霓虹在雨幕里渐渐模糊"),
            LyricLine(time: 14.0, duration: 3.5, text: "我们把未说完的旋律留给夜风"),
            LyricLine(time: 18.0, duration: 3.8, text: "直到最后一个音符轻轻落定"),
        ]
        let songBLines = [
            LyricLine(time: 2.0, duration: 3.2, text: "下一阵风吹开陌生的街角"),
            LyricLine(time: 5.5, duration: 3.4, text: "阳光沿着屋檐慢慢爬上窗台"),
            LyricLine(time: 9.2, duration: 3.4, text: "Let the morning echo carry us onward"),
            LyricLine(time: 13.0, duration: 3.6, text: "新的序章就这样无缝衔接"),
        ]
        let docA = FoliaLyricDocument(songID: 101, songTitle: "夜风与霓虹", artistName: "MeloX Ensemble", lines: songALines, duration: 24)
        let docB = FoliaLyricDocument(songID: 102, songTitle: "晨光序章", artistName: "Starlight Quartet", lines: songBLines, duration: 30)
        let docBLong = FoliaLyricDocument(
            songID: 103,
            songTitle: "【bilibili音乐】一话一世界《星光漫游企划》",
            artistName: "雪霏岚岚 & 早木旋子 / 张小她",
            lines: songBLines,
            duration: 30
        )

        let paletteB = FoliaThemePalette(
            background: SIMD3(0.14, 0.08, 0.12),
            primaryText: SIMD3(0.99, 0.96, 0.94),
            secondaryText: SIMD3(0.86, 0.78, 0.76),
            accent: SIMD3(1.0, 0.68, 0.50),
            glow: SIMD3(1.0, 0.56, 0.36),
            meshColors: Array(repeating: SIMD3(0.55, 0.28, 0.30), count: 6),
            keywordPalette: [SIMD3(1.0, 0.68, 0.50), SIMD3(0.96, 0.48, 0.56), SIMD3(0.76, 0.72, 1.0)]
        )

        // Verify exact sub-pixel rebase invariant across Song A -> Song B advance.
        let testSize = CGSize(width: 860, height: 640)
        let beforeStream = FoliaFumeVisualizer.buildStreamLayout(
            currentDocument: docA,
            previousDocument: nil,
            upcomingDocument: docB,
            size: testSize,
            fontScale: 1.0,
            prefersSerif: false
        )
        let afterStream = FoliaFumeVisualizer.buildStreamLayout(
            currentDocument: docB,
            previousDocument: docA,
            upcomingDocument: nil,
            size: testSize,
            fontScale: 1.0,
            prefersSerif: false
        )
        let oldCamY = beforeStream.upcomingDivider!.centerY + 26
        let rebase = FoliaFumeVisualizer.rebasedCameraY(
            oldCameraY: oldCamY,
            oldUpcomingOriginY: beforeStream.upcomingOriginY!
        )
        precondition(!rebase.shouldResetVelocity, "Nearby track advance should perform seamless rebase without velocity reset")
        let oldBlockAScreenY = beforeStream.currentSection.blocks.last!.y - oldCamY
        let newBlockAScreenY = (afterStream.previousOriginY! + afterStream.previousSection!.blocks.last!.y) - rebase.y
        precondition(abs(newBlockAScreenY - oldBlockAScreenY) < 0.001, "Song A last line shifted during rebase: \(oldBlockAScreenY) vs \(newBlockAScreenY)")
        let oldDividerBScreenY = beforeStream.upcomingDivider!.centerY - oldCamY
        let newDividerBScreenY = afterStream.leadingDivider.centerY - rebase.y
        precondition(abs(newDividerBScreenY - oldDividerBScreenY) < 0.001, "Song B divider shifted during rebase: \(oldDividerBScreenY) vs \(newDividerBScreenY)")
        let oldBlockBScreenY = (beforeStream.upcomingOriginY! + beforeStream.upcomingSection!.blocks[0].y) - oldCamY
        let newBlockBScreenY = afterStream.currentSection.blocks[0].y - rebase.y
        precondition(abs(newBlockBScreenY - oldBlockBScreenY) < 0.001, "Song B first line shifted during rebase: \(oldBlockBScreenY) vs \(newBlockBScreenY)")

        // Snapshot 1: iPad outro gliding onto Song B cover divider with Song A above & Song B spliced below
        let fumeOutroInput = FoliaVisualizerInput(
            document: docA,
            runtime: FoliaRuntimeState.resolve(document: docA, at: 22.8),
            playbackTime: 22.8,
            visualTime: 22.8,
            palette: palette,
            audio: .zero,
            intensity: .normal,
            fontScale: 1.0,
            glowIntensity: 0.85,
            prefersSerif: false,
            luminousEnableWordRotation: true,
            partitaShowsGuideLines: true,
            pendoloShowsClockworkDecor: true,
            pendoloShowsCoverInDial: true,
            claddaghEllipseTiltDegrees: 12,
            dioramaShowsWaterReflection: true,
            dioramaShowsParticleField: true,
            artworkURL: nil,
            monetMirrorsLayout: false,
            monetUsesSquarePortrait: false,
            monetUsesLineSpectrum: false,
            cappellaShowsEmoMessages: true,
            sonnetShowsOuterFrame: true,
            temperaHighContrastBlocks: true,
            nebbiaScene: .rainyCity,
            metaphorInvertColors: false,
            hanabiShowsCollage: false,
            tuneScene: .auto,
            machiScene: .auto,
            coverImage: nil,
            isPlaying: true,
            reduceMotion: true,
            onSeek: { _ in },
            crispCoverImage: coverA,
            upcomingChapter: FoliaUpcomingChapter(
                document: docB,
                artworkURL: nil,
                crispCoverImage: coverB,
                palette: paletteB,
                lyricsAdvanceTime: 0,
                autoMixProgress: nil,
                autoMixIncomingStartTime: nil,
                autoMixDuration: nil
            )
        )
        entries.append(render(
            ZStack { palette.backgroundColor; FoliaFumeVisualizer(input: fumeOutroInput) },
            size: CGSize(width: 860, height: 640),
            scale: 1.5,
            filename: "fume-spliced-outro-ipad.png",
            group: "浮名（Fume）连续拼接切歌",
            title: "尾奏衔接封面隔断（上首尾句 + 封面 + 下首预载歌词）",
            outDir: outDir,
            minVariance: 6.0
        ))

        // Snapshot 2: AutoMix live crossfade where Song B's line 01 is already printing
        let fumeLiveInput = FoliaVisualizerInput(
            document: docA,
            runtime: FoliaRuntimeState.resolve(document: docA, at: 22.8),
            playbackTime: 22.8,
            visualTime: 22.8,
            palette: palette,
            audio: .zero,
            intensity: .normal,
            fontScale: 1.0,
            glowIntensity: 0.9,
            prefersSerif: false,
            luminousEnableWordRotation: true,
            partitaShowsGuideLines: true,
            pendoloShowsClockworkDecor: true,
            pendoloShowsCoverInDial: true,
            claddaghEllipseTiltDegrees: 12,
            dioramaShowsWaterReflection: true,
            dioramaShowsParticleField: true,
            artworkURL: nil,
            monetMirrorsLayout: false,
            monetUsesSquarePortrait: false,
            monetUsesLineSpectrum: false,
            cappellaShowsEmoMessages: true,
            sonnetShowsOuterFrame: true,
            temperaHighContrastBlocks: true,
            nebbiaScene: .rainyCity,
            metaphorInvertColors: false,
            hanabiShowsCollage: false,
            tuneScene: .auto,
            machiScene: .auto,
            coverImage: nil,
            isPlaying: true,
            reduceMotion: true,
            onSeek: { _ in },
            crispCoverImage: coverA,
            upcomingChapter: FoliaUpcomingChapter(
                document: docB,
                artworkURL: nil,
                crispCoverImage: coverB,
                palette: paletteB,
                lyricsAdvanceTime: 0,
                autoMixProgress: 0.65,
                autoMixIncomingStartTime: 0.0,
                autoMixDuration: 5.5
            )
        )
        entries.append(render(
            ZStack { paletteB.backgroundColor; FoliaFumeVisualizer(input: fumeLiveInput) },
            size: CGSize(width: 860, height: 640),
            scale: 1.5,
            filename: "fume-spliced-automix-live.png",
            group: "浮名（Fume）连续拼接切歌",
            title: "AutoMix 混音中（封面进度条 + 下首第 1 句实时点亮）",
            outDir: outDir,
            minVariance: 6.0
        ))

        // Snapshot 3: Narrow iPhone portrait with long Chinese title wrapping cleanly beside cover
        let fumeNarrowInput = FoliaVisualizerInput(
            document: docA,
            runtime: FoliaRuntimeState.resolve(document: docA, at: 22.8),
            playbackTime: 22.8,
            visualTime: 22.8,
            palette: palette,
            audio: .zero,
            intensity: .normal,
            fontScale: 1.0,
            glowIntensity: 0.85,
            prefersSerif: false,
            luminousEnableWordRotation: true,
            partitaShowsGuideLines: true,
            pendoloShowsClockworkDecor: true,
            pendoloShowsCoverInDial: true,
            claddaghEllipseTiltDegrees: 12,
            dioramaShowsWaterReflection: true,
            dioramaShowsParticleField: true,
            artworkURL: nil,
            monetMirrorsLayout: false,
            monetUsesSquarePortrait: false,
            monetUsesLineSpectrum: false,
            cappellaShowsEmoMessages: true,
            sonnetShowsOuterFrame: true,
            temperaHighContrastBlocks: true,
            nebbiaScene: .rainyCity,
            metaphorInvertColors: false,
            hanabiShowsCollage: false,
            tuneScene: .auto,
            machiScene: .auto,
            coverImage: nil,
            isPlaying: true,
            reduceMotion: true,
            onSeek: { _ in },
            crispCoverImage: coverA,
            upcomingChapter: FoliaUpcomingChapter(
                document: docBLong,
                artworkURL: nil,
                crispCoverImage: coverB,
                palette: paletteB,
                lyricsAdvanceTime: 0,
                autoMixProgress: 0.45,
                autoMixIncomingStartTime: 0.0,
                autoMixDuration: 5.0
            )
        )
        entries.append(render(
            ZStack { palette.backgroundColor; FoliaFumeVisualizer(input: fumeNarrowInput) },
            size: CGSize(width: 393, height: 852),
            scale: 1.5,
            filename: "fume-spliced-narrow-iphone.png",
            group: "浮名（Fume）连续拼接切歌",
            title: "iPhone 窄屏长标题自动换行（无溢出重叠）",
            outDir: outDir,
            minVariance: 6.0
        ))

        // 3b. English typography, wrapping, and word-level highlighting invariants & snapshots
        let englishLines = [
            LyricLine(time: 4.0, duration: 3.6, text: "We've known what to believe, without any doubt"),
            LyricLine(time: 8.0, duration: 3.6, text: "Without any doubt never let us down"),
            LyricLine(time: 12.0, duration: 3.6, text: "We have taken the road for a promise true"),
            LyricLine(time: 16.0, duration: 4.0, text: "For a promise true despite the day of doom"),
            LyricLine(time: 24.0, duration: 3.6, text: "Without any doubt never let us down"),
            LyricLine(time: 28.0, duration: 4.0, text: "For a promise true despite the day of doom"),
        ]
        let englishDoc = FoliaLyricDocument(
            songID: 201,
            songTitle: "The Star-Bound Bird",
            artistName: "PROJECT ACES / 渡辺量",
            lines: englishLines,
            duration: 36
        )
        let fumePalette = FoliaThemePalette(
            background: SIMD3(0.24, 0.14, 0.36),
            primaryText: SIMD3(0.98, 0.96, 1.0),
            secondaryText: SIMD3(0.84, 0.78, 0.92),
            accent: SIMD3(0.76, 0.62, 1.0),
            glow: SIMD3(0.70, 0.54, 1.0),
            meshColors: Array(repeating: SIMD3(0.34, 0.20, 0.50), count: 6),
            keywordPalette: [SIMD3(0.76, 0.62, 1.0), SIMD3(0.60, 0.74, 1.0), SIMD3(0.94, 0.72, 0.96)]
        )

        let ipadSize = CGSize(width: 1000, height: 694)
        let iphoneSize = CGSize(width: 393, height: 852)
        let ipadLayout = FoliaFumeVisualizer.buildStreamLayout(
            currentDocument: englishDoc,
            previousDocument: nil,
            upcomingDocument: docB,
            size: ipadSize,
            fontScale: 1.0,
            prefersSerif: true
        )
        for block in ipadLayout.currentSection.blocks {
            precondition(block.width <= ipadLayout.metrics.maxWorldWidth + 1.0, "iPad English block exceeded maxWorldWidth: \(block.width) vs \(ipadLayout.metrics.maxWorldWidth) for '\(block.line.text)'")
            for row in block.rows {
                precondition(row.width <= ipadLayout.metrics.maxWorldWidth + 1.0, "iPad English row exceeded maxWorldWidth: \(row.width) vs \(ipadLayout.metrics.maxWorldWidth) for '\(row.text)'")
            }
            precondition(block.rows.map(\.text).joined(separator: " ") == block.line.text, "iPad wrapped rows lost text/spaces: '\(block.rows.map(\.text).joined(separator: " "))' vs '\(block.line.text)'")
        }

        let iphoneLayout = FoliaFumeVisualizer.buildStreamLayout(
            currentDocument: englishDoc,
            previousDocument: nil,
            upcomingDocument: docB,
            size: iphoneSize,
            fontScale: 1.0,
            prefersSerif: true
        )
        for block in iphoneLayout.currentSection.blocks {
            precondition(block.width <= iphoneLayout.metrics.maxWorldWidth + 1.0, "iPhone English block exceeded maxWorldWidth: \(block.width) vs \(iphoneLayout.metrics.maxWorldWidth) for '\(block.line.text)'")
            for row in block.rows {
                precondition(row.width <= iphoneLayout.metrics.maxWorldWidth + 1.0, "iPhone English row exceeded maxWorldWidth: \(row.width) vs \(iphoneLayout.metrics.maxWorldWidth) for '\(row.text)'")
            }
            precondition(block.rows.map(\.text).joined(separator: " ") == block.line.text, "iPhone wrapped rows lost text/spaces: '\(block.rows.map(\.text).joined(separator: " "))' vs '\(block.line.text)'")
            precondition(block.rows.count >= 2, "Expected long English line to wrap on iPhone, got \(block.rows.count) row(s) for '\(block.line.text)'")
            precondition(block.fontSize >= 18.0, "Expected readable wrapped English font size on iPhone (>= 18pt), got \(block.fontSize) for '\(block.line.text)'")
        }

        let promiseUnits = ipadLayout.currentSection.blocks[3].rows.flatMap(\.units)
        precondition(promiseUnits.count == 9 && promiseUnits.allSatisfy { !$0.isCJK }, "Expected 9 non-CJK word units for 'For a promise true despite the day of doom', got \(promiseUnits.count)")
        let cjkUnits = ipadLayout.upcomingSection!.blocks[0].rows.flatMap(\.units)
        precondition(cjkUnits.count == 11 && cjkUnits.allSatisfy(\.isCJK), "Expected 11 CJK char units for '下一阵风吹开陌生的街角', got \(cjkUnits.count)")

        let ofWord = englishDoc.lines[3].words.first { $0.text == "of" }!
        let englishActiveTime = (ofWord.startTime + ofWord.endTime) * 0.5
        let fumeEnglishIpadInput = FoliaVisualizerInput(
            document: englishDoc,
            runtime: FoliaRuntimeState.resolve(document: englishDoc, at: englishActiveTime),
            playbackTime: englishActiveTime,
            visualTime: englishActiveTime,
            palette: fumePalette,
            audio: .zero,
            intensity: .normal,
            fontScale: 1.0,
            glowIntensity: 0.9,
            prefersSerif: true,
            luminousEnableWordRotation: true,
            partitaShowsGuideLines: true,
            pendoloShowsClockworkDecor: true,
            pendoloShowsCoverInDial: true,
            claddaghEllipseTiltDegrees: 12,
            dioramaShowsWaterReflection: true,
            dioramaShowsParticleField: true,
            artworkURL: nil,
            monetMirrorsLayout: false,
            monetUsesSquarePortrait: false,
            monetUsesLineSpectrum: false,
            cappellaShowsEmoMessages: true,
            sonnetShowsOuterFrame: true,
            temperaHighContrastBlocks: true,
            nebbiaScene: .rainyCity,
            metaphorInvertColors: false,
            hanabiShowsCollage: false,
            tuneScene: .auto,
            machiScene: .auto,
            coverImage: nil,
            isPlaying: true,
            reduceMotion: true,
            onSeek: { _ in },
            crispCoverImage: coverA,
            upcomingChapter: FoliaUpcomingChapter(
                document: docB,
                artworkURL: nil,
                crispCoverImage: coverB,
                palette: fumePalette,
                lyricsAdvanceTime: 0,
                autoMixProgress: nil,
                autoMixIncomingStartTime: nil,
                autoMixDuration: nil
            )
        )
        entries.append(render(
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.28, green: 0.19, blue: 0.44), Color(red: 0.20, green: 0.11, blue: 0.26)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                FoliaFumeVisualizer(input: fumeEnglishIpadInput)
            },
            size: ipadSize,
            scale: 1.5,
            filename: "fume-english-active-ipad-serif.png",
            group: "浮名（Fume）英文排版",
            title: "iPad 衬线英文激活态（按词高亮 + 完整空格与字距）",
            outDir: outDir,
            minVariance: 6.0
        ))
        entries.append(render(
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.28, green: 0.19, blue: 0.44), Color(red: 0.20, green: 0.11, blue: 0.26)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                FoliaFumeVisualizer(input: fumeEnglishIpadInput)
            },
            size: iphoneSize,
            scale: 1.5,
            filename: "fume-english-active-iphone-serif.png",
            group: "浮名（Fume）英文排版",
            title: "iPhone 衬线英文激活态（均衡按词换行）",
            outDir: outDir,
            minVariance: 6.0
        ))

        // 4. Folia Subtitle Overlay (interlude & bilingual)
        let lines = [
            LyricLine(time: 0, duration: 3, text: "Hold this fleeting harmony close tonight", translation: "留住此刻转瞬即逝的和声"),
            LyricLine(time: 12, duration: 3, text: "Between every breath and gentle pause", translation: "在每一次呼吸与轻柔停顿之间"),
        ]
        let doc = FoliaLyricDocument(songID: 42, songTitle: "Starlight", artistName: "MeloX", lines: lines, duration: 24)
        let interludeRuntime = FoliaRuntimeState.resolve(document: doc, at: 7.5)
        precondition(interludeRuntime.isInterlude && interludeRuntime.heldLine != nil, "Expected mid-song interlude with heldLine")

        let activeRuntime = FoliaRuntimeState.resolve(document: doc, at: 1.5)
        entries.append(render(
            ZStack {
                palette.backgroundColor
                FoliaSubtitleOverlayView(runtime: interludeRuntime, palette: palette, showsTranslation: true, showsUpcoming: true, showsGlowBackdrop: true, prefersSerif: false, fontScale: 1.0, reduceMotion: true)
            },
            size: CGSize(width: 560, height: 140),
            filename: "folia-subtitle-interlude.png",
            group: "Folia 字幕层",
            title: "间奏进度点 + 下句预览",
            outDir: outDir
        ))
        entries.append(render(
            ZStack {
                palette.backgroundColor
                FoliaSubtitleOverlayView(runtime: activeRuntime, palette: palette, showsTranslation: true, showsUpcoming: true, showsGlowBackdrop: true, prefersSerif: false, fontScale: 1.0, reduceMotion: true)
            },
            size: CGSize(width: 560, height: 140),
            filename: "folia-subtitle-bilingual.png",
            group: "Folia 字幕层",
            title: "双语歌词",
            outDir: outDir
        ))

        // 5. Interlude non-blank regression across all 6 single-line visualizers
        let input = FoliaVisualizerInput(
            document: doc,
            runtime: interludeRuntime,
            playbackTime: 7.5,
            visualTime: 7.5,
            palette: palette,
            audio: .zero,
            intensity: .normal,
            fontScale: 1.0,
            glowIntensity: 0.8,
            prefersSerif: false,
            luminousEnableWordRotation: true,
            partitaShowsGuideLines: true,
            pendoloShowsClockworkDecor: true,
            pendoloShowsCoverInDial: true,
            claddaghEllipseTiltDegrees: 12,
            dioramaShowsWaterReflection: true,
            dioramaShowsParticleField: true,
            artworkURL: nil,
            monetMirrorsLayout: false,
            monetUsesSquarePortrait: false,
            monetUsesLineSpectrum: false,
            cappellaShowsEmoMessages: true,
            sonnetShowsOuterFrame: true,
            temperaHighContrastBlocks: true,
            nebbiaScene: .rainyCity,
            metaphorInvertColors: false,
            hanabiShowsCollage: false,
            tuneScene: .auto,
            machiScene: .auto,
            coverImage: nil,
            isPlaying: true,
            reduceMotion: true,
            onSeek: { _ in }
        )

        let visualizerSize = CGSize(width: 540, height: 340)
        entries.append(render(ZStack { palette.backgroundColor; FoliaLuminousVisualizer(input: input) }, size: visualizerSize, scale: 1.5, filename: "folia-interlude-luminous.png", group: "间奏防空白回归（6 种单句模式）", title: "Luminous（间奏保持可见）", outDir: outDir, minVariance: 4.0))
        entries.append(render(ZStack { palette.backgroundColor; FoliaMindscapeVisualizer(input: input) }, size: visualizerSize, scale: 1.5, filename: "folia-interlude-mindscape.png", group: "间奏防空白回归（6 种单句模式）", title: "Mindscape（间奏保持可见）", outDir: outDir, minVariance: 4.0))
        entries.append(render(ZStack { palette.backgroundColor; FoliaTiltVisualizer(input: input) }, size: visualizerSize, scale: 1.5, filename: "folia-interlude-tilt.png", group: "间奏防空白回归（6 种单句模式）", title: "Tilt（间奏保持可见）", outDir: outDir, minVariance: 4.0))
        entries.append(render(ZStack { palette.backgroundColor; FoliaPartitaVisualizer(input: input) }, size: visualizerSize, scale: 1.5, filename: "folia-interlude-partita.png", group: "间奏防空白回归（6 种单句模式）", title: "Partita（间奏保持可见）", outDir: outDir, minVariance: 4.0))
        entries.append(render(ZStack { palette.backgroundColor; FoliaSonnetVisualizer(input: input) }, size: visualizerSize, scale: 1.5, filename: "folia-interlude-sonnet.png", group: "间奏防空白回归（6 种单句模式）", title: "Sonnet（间奏保持可见）", outDir: outDir, minVariance: 4.0))
        entries.append(render(ZStack { palette.backgroundColor; FoliaTemperaVisualizer(input: input) }, size: visualizerSize, scale: 1.5, filename: "folia-interlude-tempera.png", group: "间奏防空白回归（6 种单句模式）", title: "Tempera（间奏保持可见）", outDir: outDir, minVariance: 4.0))

        // 6. Direct CVPixelBuffer orientation & 640x360 Folia render perf check
        let testW = 64, testH = 64
        var orientPB: CVPixelBuffer?
        let pbAttrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
        ]
        precondition(CVPixelBufferCreate(kCFAllocatorDefault, testW, testH, kCVPixelFormatType_32BGRA, pbAttrs as CFDictionary, &orientPB) == kCVReturnSuccess && orientPB != nil)
        let pb = orientPB!
        let orientView = VStack(spacing: 0) {
            Color(red: 1, green: 0, blue: 0).frame(height: 32)
            Color(red: 0, green: 0, blue: 1).frame(height: 32)
        }.frame(width: CGFloat(testW), height: CGFloat(testH))
        let orientRenderer = ImageRenderer(content: orientView)
        orientRenderer.isOpaque = true
        orientRenderer.scale = 1
        orientRenderer.proposedSize = ProposedViewSize(width: CGFloat(testW), height: CGFloat(testH))
        CVPixelBufferLockBaseAddress(pb, [])
        let bmpInfo = CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue))
        let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: testW, height: testH, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bmpInfo.rawValue)!
        orientRenderer.render { _, draw in draw(ctx) }
        let bpr = CVPixelBufferGetBytesPerRow(pb)
        let ptr = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)
        // 32BGRA byteOrder32Little: byte0=B, byte1=G, byte2=R, byte3=A; row 0 in memory is TOP row
        let topR = ptr[4 * 32 + 2]
        let topB = ptr[4 * 32 + 0]
        let botR = ptr[bpr * 60 + 4 * 32 + 2]
        let botB = ptr[bpr * 60 + 4 * 32 + 0]
        CVPixelBufferUnlockBaseAddress(pb, [])
        print("CVPixelBuffer orientation probe: top(R=\(topR),B=\(topB)) bot(R=\(botR),B=\(botB))")
        precondition(topR > 240 && topB < 15 && botR < 15 && botB > 240, "CVPixelBuffer orientation mismatch: top(R=\(topR),B=\(topB)) bot(R=\(botR),B=\(botB))")

        let perfSize = CGSize(width: 640, height: 360)
        var perfPB: CVPixelBuffer?
        precondition(CVPixelBufferCreate(kCFAllocatorDefault, 640, 360, kCVPixelFormatType_32BGRA, pbAttrs as CFDictionary, &perfPB) == kCVReturnSuccess && perfPB != nil)
        let perfRenderer = ImageRenderer(content: ZStack { palette.backgroundColor; FoliaLuminousVisualizer(input: input) }.frame(width: 640, height: 360))
        perfRenderer.isOpaque = true
        perfRenderer.scale = 1
        perfRenderer.proposedSize = ProposedViewSize(perfSize)
        var totalMs = 0.0
        for _ in 0..<10 {
            let t0 = CFAbsoluteTimeGetCurrent()
            CVPixelBufferLockBaseAddress(perfPB!, [])
            let pctx = CGContext(data: CVPixelBufferGetBaseAddress(perfPB!), width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(perfPB!), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bmpInfo.rawValue)!
            perfRenderer.render { _, draw in draw(pctx) }
            CVPixelBufferUnlockBaseAddress(perfPB!, [])
            totalMs += (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        }
        print(String(format: "Direct CVPixelBuffer 640x360 Luminous avg frame: %.2f ms (%.1f FPS max)", totalMs / 10.0, 1000.0 / (totalMs / 10.0)))

        writeGallery(entries: entries, outDir: outDir)
        print("SwiftUIImageRendererChecks PASSED (\(entries.count) images) -> \(outDir.appendingPathComponent("index.html").path)")
    }
}
