import CoreGraphics
import Foundation

// Minimal stub types matching common LyricLine / ArtworkDetailAssets fields for standalone checks.
enum L10n {
    static func string(_ key: String) -> String { key }
}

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
    init(time: TimeInterval, duration: TimeInterval? = nil, text: String, syllables: [LyricSyllable] = [], romanization: String? = nil, translation: String? = nil) {
        self.time = time
        self.duration = duration
        self.text = text
        self.syllables = syllables
        self.romanization = romanization
        self.translation = translation
    }
}

@main
struct FoliaLyricsCoreChecks {
    static func main() {
        // 1. Deterministic random & smoothDamp convergence
        let s1 = FoliaDeterministicRandom.hash("song:42")
        let s2 = FoliaDeterministicRandom.hash("song:42")
        precondition(s1 == s2, "Hash must be deterministic")
        let u = FoliaDeterministicRandom.unit(s1)
        precondition(u >= 0 && u < 1, "Unit must be in [0, 1)")

        var pos = 0.0
        var vel = 0.0
        for _ in 0..<120 {
            pos = FoliaDeterministicRandom.smoothDamp(current: pos, target: 100.0, velocity: &vel, smoothTime: 0.25, deltaTime: 1.0 / 60.0)
        }
        precondition(abs(pos - 100.0) < 0.1, "smoothDamp should converge to target, got \(pos)")

        // 2. Document building: plain LRC, syllable merging, chorus & interlude detection
        let lines = [
            LyricLine(time: 4.0, duration: 2.0, text: "..."),
            LyricLine(
                time: 8.0,
                duration: 3.0,
                text: "Hello, world!",
                syllables: [
                    LyricSyllable(text: "Hel", startTime: 8.0, endTime: 8.5),
                    LyricSyllable(text: "lo", startTime: 8.5, endTime: 9.0),
                    LyricSyllable(text: ",", startTime: 9.0, endTime: 9.1),
                    LyricSyllable(text: " ", startTime: 9.1, endTime: 9.2),
                    LyricSyllable(text: "world", startTime: 9.2, endTime: 10.6),
                    LyricSyllable(text: "!", startTime: 10.6, endTime: 10.9),
                ],
                translation: "你好，世界！"
            ),
            LyricLine(time: 12.0, duration: 3.0, text: "星光洒满夜空"),
            LyricLine(time: 22.0, duration: 3.0, text: "星光洒满夜空"),
        ]

        let doc = FoliaLyricDocument(songID: 99, songTitle: "Starlight", artistName: "MeloX", lines: lines, duration: 30.0)
        precondition(doc.lines.count == 4)
        precondition(doc.lines[0].isInterlude == true, "Ellipsis line must be interlude")
        precondition(doc.lines[1].isSyllableSynced == true)
        precondition(doc.lines[1].hasTranslation == true)
        precondition(doc.lines[1].words.count >= 1 && doc.lines[1].words.contains { $0.text.contains(",") }, "Sticky comma should merge")
        precondition(doc.lines[1].graphemes.map(\.text).joined() == "Hello, world!", "Explicit whitespace syllable must be preserved in graphemes, got '\(doc.lines[1].graphemes.map(\.text).joined())'")
        precondition(doc.lines[2].isChorus == true && doc.lines[3].isChorus == true, "Repeated lines should be marked chorus")
        precondition(doc.lines[2].graphemes.map(\.text).joined() == "星光洒满夜空" && !doc.lines[2].graphemes.contains(where: \.isWhitespace), "Pure CJK line should have no whitespace graphemes")

        // 2b. Whitespace preservation, contractions, quotes, TTML trailing spaces, spaceless fallback, and mixed scripts
        let englishLines = [
            LyricLine(time: 0.0, duration: 4.0, text: "For a promise true despite the day of doom"),
            LyricLine(time: 5.0, duration: 4.0, text: "We've known \"what\" to believe, 'cause it's true"),
            LyricLine(
                time: 10.0,
                duration: 3.0,
                text: "For a promise true",
                syllables: [
                    LyricSyllable(text: "For ", startTime: 10.0, endTime: 10.5),
                    LyricSyllable(text: "a ", startTime: 10.5, endTime: 10.8),
                    LyricSyllable(text: "pro", startTime: 10.8, endTime: 11.3),
                    LyricSyllable(text: "mise ", startTime: 11.3, endTime: 12.0),
                    LyricSyllable(text: "true", startTime: 12.0, endTime: 12.8),
                ]
            ),
            LyricLine(
                time: 14.0,
                duration: 3.0,
                text: "For a promise",
                syllables: [
                    LyricSyllable(text: "For", startTime: 14.0, endTime: 14.6),
                    LyricSyllable(text: "a", startTime: 14.6, endTime: 15.0),
                    LyricSyllable(text: "promise", startTime: 15.0, endTime: 16.5),
                ]
            ),
            LyricLine(time: 18.0, duration: 3.0, text: "在 starlight 之下"),
            LyricLine(time: 22.0, duration: 3.0, text: "Hello世界"),
        ]
        let englishDoc = FoliaLyricDocument(songID: 100, songTitle: "Promise", artistName: "MeloX", lines: englishLines, duration: 28.0)

        let plainEnglish = englishDoc.lines[0]
        precondition(plainEnglish.graphemes.map(\.text).joined() == plainEnglish.text, "Plain English graphemes must preserve spaces, got '\(plainEnglish.graphemes.map(\.text).joined())'")
        precondition(plainEnglish.graphemes.contains(where: \.isWhitespace), "Plain English must contain whitespace graphemes")
        precondition(
            plainEnglish.words.map(\.text) == ["For", "a", "promise", "true", "despite", "the", "day", "of", "doom"],
            "Unexpected plain English words: \(plainEnglish.words.map(\.text))"
        )

        let quotedLine = englishDoc.lines[1]
        precondition(quotedLine.graphemes.map(\.text).joined() == quotedLine.text, "Quoted English graphemes must match exact text, got '\(quotedLine.graphemes.map(\.text).joined())'")
        let quotedWords = quotedLine.words.map(\.text)
        precondition(
            quotedWords.contains("We've") && quotedWords.contains("\"what\"") && quotedWords.contains("'cause") && quotedWords.contains("it's"),
            "Contractions/quotes split unexpectedly: \(quotedWords)"
        )

        let ttmlLine = englishDoc.lines[2]
        precondition(
            ttmlLine.words.map(\.text) == ["For", "a", "promise", "true"],
            "TTML trailing-space syllables should merge into natural words, got \(ttmlLine.words.map(\.text))"
        )
        precondition(
            ttmlLine.graphemes.map(\.text).joined() == "For a promise true",
            "TTML trailing-space graphemes must preserve spaces, got '\(ttmlLine.graphemes.map(\.text).joined())'"
        )

        let fallbackLine = englishDoc.lines[3]
        precondition(
            fallbackLine.graphemes.map(\.text).joined() == "For a promise",
            "Spaceless syllable fallback must restore spaces from line text, got '\(fallbackLine.graphemes.map(\.text).joined())'"
        )

        precondition(englishDoc.lines[4].graphemes.map(\.text).joined() == "在 starlight 之下", "Mixed CJK+English spaced line must preserve spaces")
        precondition(englishDoc.lines[5].graphemes.map(\.text).joined() == "Hello世界", "Mixed CJK+English unspaced line must match exact text")

        // 3. Runtime state resolution across intro, active, interlude, and seek
        let introState = FoliaRuntimeState.resolve(document: doc, at: 1.0)
        precondition(introState.activeLine == nil && introState.interludeProgress != nil, "Intro gap should report interludeProgress")
        precondition(introState.heldLine == nil && introState.displayLine == nil && introState.isInterlude, "Intro before line 0 should not hold a line")
        precondition(introState.upcomingLines.first?.text == "Hello, world!", "Interlude ellipsis should be skipped in upcoming preview")

        let activeState = FoliaRuntimeState.resolve(document: doc, at: 9.5)
        precondition(activeState.activeIndex == 1 && activeState.activeLine?.text == "Hello, world!")
        precondition(activeState.displayLine?.text == "Hello, world!" && !activeState.isInterlude)

        let gapState = FoliaRuntimeState.resolve(document: doc, at: 18.0)
        precondition(gapState.activeLine == nil && gapState.interludeProgress != nil, "Long mid-song gap should detect interlude")
        precondition(gapState.heldLine?.text == "星光洒满夜空" && gapState.displayLine?.text == "星光洒满夜空" && gapState.isInterlude, "Mid-song gap should hold last readable lyric")

        // 4. Plain CJK segmentation
        let segs = FoliaLyricDocument.segmentPlainText("微风吹过山岗，星光闪烁。")
        precondition(!segs.isEmpty && segs.joined().contains("，") && segs.joined().contains("。"))

        // 5. Audio energy zero when paused, bounded when playing
        let pausedEnergy = FoliaAudioEnergy.sample(playbackTime: 10, isPlaying: false, spectrumLow: 0.9, spectrumMid: 0.9, spectrumHigh: 0.9, spectrumOverall: 0.9, beatPulse: 1.0, activeLine: doc.lines[2])
        precondition(pausedEnergy == .zero)
        let playingEnergy = FoliaAudioEnergy.sample(playbackTime: 10, isPlaying: true, spectrumLow: 0, spectrumMid: 0, spectrumHigh: 0, spectrumOverall: 0, beatPulse: 0.8, activeLine: doc.lines[2])
        precondition(playingEnergy.power > 0 && playingEnergy.power <= 1.0 && playingEnergy.bass > 0.5)

        // 6. FoliaMode & Background enum completeness
        precondition(FoliaMode.allCases.count == 20)
        precondition(FoliaBackgroundStyle.allCases.count == 7)
        precondition(FoliaBackgroundStyle.latent.next() == .fluidGeometric)
        precondition(FoliaBackgroundStyle.sora.next() == .latent)
        precondition(FoliaMode.still.usesSharedBackdrop == false)
        precondition(FoliaMode.hanabi.usesSharedBackdrop == false)
        precondition(FoliaMode.luminous.usesSharedBackdrop == true)
        precondition(FoliaMode.monet.rendersOwnSubtitles == true)
        precondition(FoliaMode.nebbia.rendersDuringInterlude == true)
        precondition(FoliaMode.fume.rendersDuringInterlude == true)
        precondition(FoliaMode.pendolo.rendersDuringInterlude == true)
        precondition(FoliaMode.luminous.rendersDuringInterlude == false)
        precondition(FoliaMode.fume.rendersWithoutLyrics == false && FoliaMode.nebbia.rendersWithoutLyrics == true)
        precondition(FoliaMode.fume.supportsContinuousTrackStream == true && FoliaMode.luminous.supportsContinuousTrackStream == false)
        precondition(FoliaMode.allCases.filter(\.supportsContinuousTrackStream) == [.fume])
        precondition(FoliaNomandEffect.allCases.count == 4)
        precondition(FoliaNebbiaScene.allCases.count == 2)
        precondition(FoliaTuneScene.auto.resolved(seed: doc.seed) != .auto)
        precondition(FoliaMachiScene.auto.resolved(seed: doc.seed) != .auto)
        precondition(FoliaMode.luminous.previous() == .machi)
        precondition(FoliaMode.machi.next() == .luminous)

        // 7. Diorama path monotonicity
        let path = FoliaDioramaVisualizer.buildPath(count: 10, seed: doc.seed)
        precondition(path.count == 10)
        for i in 1..<path.count {
            precondition(path[i].position.z > path[i - 1].position.z, "Diorama path must always progress forward")
        }

        // 8. Pendolo arc layout bounds
        let arcItems = FoliaPendoloVisualizer.computeArcLayout(lines: doc.lines, targetIndex: 1.0, centerX: 0, centerY: 300, baseRadius: 200)
        precondition(!arcItems.isEmpty && arcItems.contains { $0.isActive && $0.index == 1 })
        precondition(arcItems.allSatisfy { abs($0.angleRad) < .pi * 0.5 })

        // 9. Theme palette extraction, 6 mesh colors, and lerp bounds
        let assets = ArtworkDetailAssets(
            palette: ArtworkDetailPalette(backgroundRGB: SIMD3(0.1, 0.2, 0.4), accentRGB: SIMD3(0.3, 0.6, 1.0), prefersDarkAppearance: true),
            flowingLightPalette: ArtworkFlowingLightPalette(displayColorsRGB: [
                SIMD3(0.2, 0.3, 0.8),
                SIMD3(0.5, 0.2, 0.7),
                SIMD3(0.1, 0.5, 0.6),
            ]),
            blurredBackdropImage: nil
        )
        let extracted = FoliaThemePalette.extract(from: assets)
        precondition(extracted.meshColors.count == 6)
        precondition(extracted.keywordPalette.count == 3)
        precondition(extracted.background.x >= 0 && extracted.background.x <= 1)
        precondition(extracted.meshColors.allSatisfy { c in c.x >= 0 && c.x <= 1 && c.y >= 0 && c.y <= 1 && c.z >= 0 && c.z <= 1 })
        let blended = FoliaThemePalette.lerp(.fallback, extracted, t: 0.5)
        precondition(blended.meshColors.count == 6 && blended.keywordPalette.count == 3)

        // 9b. Neutral / warm-beige cover stays clean neutral instead of muddy high-saturation brown
        let neutralAssets = ArtworkDetailAssets(
            palette: ArtworkDetailPalette(backgroundRGB: SIMD3(0.25, 0.23, 0.21), accentRGB: SIMD3(0.76, 0.70, 0.62), prefersDarkAppearance: true),
            flowingLightPalette: ArtworkFlowingLightPalette(displayColorsRGB: [
                SIMD3(0.76, 0.70, 0.62),
                SIMD3(0.80, 0.80, 0.79),
                SIMD3(0.18, 0.19, 0.21),
            ]),
            blurredBackdropImage: nil
        )
        let neutralPalette = FoliaThemePalette.extract(from: neutralAssets)
        let maxNeutralSat = neutralPalette.meshColors.map { FoliaHSV(rgb: $0).saturation }.max() ?? 0
        precondition(maxNeutralSat < 0.30, "Neutral/beige cover should stay clean low-saturation, got maxSat=\(maxNeutralSat)")

        // 9c. Navy + beige editorial cover selects cool navy/blue family over warm beige
        let editorialAssets = ArtworkDetailAssets(
            palette: ArtworkDetailPalette(backgroundRGB: SIMD3(0.12, 0.14, 0.20), accentRGB: SIMD3(0.78, 0.72, 0.63), prefersDarkAppearance: true),
            flowingLightPalette: ArtworkFlowingLightPalette(displayColorsRGB: [
                SIMD3(0.78, 0.72, 0.63),
                SIMD3(0.11, 0.17, 0.30),
                SIMD3(0.72, 0.68, 0.64),
            ]),
            blurredBackdropImage: nil
        )
        let editorialPalette = FoliaThemePalette.extract(from: editorialAssets)
        precondition(editorialPalette.meshColors[0].z > editorialPalette.meshColors[0].x, "Editorial navy+beige cover should favor clean navy/blue family, got \(editorialPalette.meshColors[0])")

        print("FoliaLyricsCoreChecks PASSED (\(doc.lines.count) lines, \(FoliaMode.allCases.count) modes, \(path.count) diorama frames, \(arcItems.count) pendolo items)")
    }
}
