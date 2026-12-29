import CoreGraphics
import CoreText
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// 浮名 (Fume): Full-song editorial/article typographic world with a critically-damped
/// virtual camera tracking the active printing grapheme and continuously splicing
/// the upcoming song directly below behind an inline crisp cover divider.
struct FoliaFumeVisualizer: View {
    let input: FoliaVisualizerInput

    @State private var camera = CameraState()

    struct Metrics: Equatable {
        let baseSize: Double
        let maxWorldWidth: Double
        let dividerWidth: Double
        let coverSize: Double
        let dividerTopGap: Double
        let dividerHeight: Double
        let dividerBottomGap: Double
        let emptySectionHeight: Double
        let focusX: Double

        static let marginX: Double = -26
    }

    struct DividerFrame: Equatable {
        let topY: Double
        let centerY: Double
        let bottomY: Double
        let width: Double
        let coverSize: Double
        let focusX: Double
    }

    struct PreviousTrackSnapshot {
        let document: FoliaLyricDocument
        let coverImage: CGImage?
        let palette: FoliaThemePalette
    }

    struct LayoutKey: Equatable {
        let songID: Int
        let lineCount: Int
        let upcomingSongID: Int?
        let upcomingLineCount: Int
        let widthBucket: Int
        let heightBucket: Int
        let fontScaleBucket: Int
        let prefersSerif: Bool
    }

    struct PrintingUnit: Equatable {
        let startX: Double
        let endX: Double
        let startTime: TimeInterval
        let endTime: TimeInterval
        let isCJK: Bool
    }

    struct VisualRow: Equatable {
        let text: String
        let width: Double
        let yOffset: Double
        let startTime: TimeInterval
        let endTime: TimeInterval
        let units: [PrintingUnit]
    }

    struct ArticleBlock {
        let line: FoliaLine
        let x: Double
        let y: Double
        let width: Double
        let height: Double
        let fontSize: Double
        let lineHeight: Double
        let isHero: Bool
        let indexLabel: String
        let alignment: Alignment
        let rows: [VisualRow]

        enum Alignment {
            case leading, center, trailing
        }
    }

    struct SectionLayout {
        let songID: Int
        let blocks: [ArticleBlock]
        let contentHeight: Double
        let bounds: CGRect
    }

    struct StreamLayout {
        let metrics: Metrics
        let currentSection: SectionLayout
        let leadingDivider: DividerFrame
        let previousSection: SectionLayout?
        let previousOriginY: Double?
        let previousDivider: DividerFrame?
        let upcomingDivider: DividerFrame?
        let upcomingSection: SectionLayout?
        let upcomingOriginY: Double?
        let railTopY: Double
        let railBottomY: Double
    }

    final class CameraState {
        var x: Double = 0
        var y: Double = 0
        var scale: Double = 1.0
        var vx: Double = 0
        var vy: Double = 0
        var vScale: Double = 0
        var lastVisualTime: Double?
        var cachedKey: LayoutKey?
        var cachedStream: StreamLayout?
        var lastCurrentDocument: FoliaLyricDocument?
        var lastCurrentCoverImage: CGImage?
        var lastCurrentPalette: FoliaThemePalette?
        var cachedUpcomingSongID: Int?
        var cachedUpcomingOriginY: Double?
        var previousTrack: PreviousTrackSnapshot?
    }

    // MARK: - Pure Geometry Helpers (shared with unit tests)

    static func computeMetrics(size: CGSize, fontScale: Double) -> Metrics {
        let baseSize = Double(min(max(min(size.width, size.height) * 0.056, 22), 40)) * fontScale
        let isNarrow = size.width < 600
        let maxWorldWidth: Double
        if isNarrow {
            maxWorldWidth = max(Double(size.width) - 86, 196)
        } else {
            maxWorldWidth = max(Double(size.width) * 0.72, 220)
        }
        let dividerWidth = min(maxWorldWidth, 560)
        let coverSize = isNarrow
            ? min(max(baseSize * 2.55, 68), 88)
            : min(max(baseSize * 2.75, 76), 108)
        let dividerTopGap = max(baseSize * 1.9, 56)
        let dividerHeight = coverSize + 36
        let dividerBottomGap = max(baseSize * 1.15, 34)
        let emptySectionHeight = max(baseSize * 1.5, 44)
        let visualContentLeft = Metrics.marginX - 24
        let focusX = isNarrow
            ? (visualContentLeft + dividerWidth) * 0.5
            : dividerWidth * 0.48
        return Metrics(
            baseSize: baseSize,
            maxWorldWidth: maxWorldWidth,
            dividerWidth: dividerWidth,
            coverSize: coverSize,
            dividerTopGap: dividerTopGap,
            dividerHeight: dividerHeight,
            dividerBottomGap: dividerBottomGap,
            emptySectionHeight: emptySectionHeight,
            focusX: focusX
        )
    }

    static func makeLeadingDivider(forOriginY originY: Double, metrics: Metrics) -> DividerFrame {
        let bottomY = originY - metrics.dividerBottomGap
        let topY = bottomY - metrics.dividerHeight
        return DividerFrame(
            topY: topY,
            centerY: topY + metrics.dividerHeight * 0.5,
            bottomY: bottomY,
            width: metrics.dividerWidth,
            coverSize: metrics.coverSize,
            focusX: metrics.focusX
        )
    }

    static func makeUpcomingDivider(afterContentHeight contentHeight: Double, metrics: Metrics) -> DividerFrame {
        let topY = contentHeight + metrics.dividerTopGap
        return DividerFrame(
            topY: topY,
            centerY: topY + metrics.dividerHeight * 0.5,
            bottomY: topY + metrics.dividerHeight,
            width: metrics.dividerWidth,
            coverSize: metrics.coverSize,
            focusX: metrics.focusX
        )
    }

    static func upcomingOriginY(afterContentHeight contentHeight: Double, metrics: Metrics) -> Double {
        contentHeight + metrics.dividerTopGap + metrics.dividerHeight + metrics.dividerBottomGap
    }

    /// Recomputes `camera.y` in the new track's local frame so every world coordinate stays
    /// pixel-identical across a natural track advance when already near the divider.
    static func rebasedCameraY(
        oldCameraY: Double,
        oldUpcomingOriginY: Double,
        maxSeamlessDistance: Double = 900,
        manualJumpApproach: Double = 360
    ) -> (y: Double, shouldResetVelocity: Bool) {
        let distanceToUpcoming = oldUpcomingOriginY - oldCameraY
        if distanceToUpcoming <= maxSeamlessDistance {
            return (oldCameraY - oldUpcomingOriginY, false)
        }
        return (-min(max(distanceToUpcoming, 0), manualJumpApproach), true)
    }

    private static func makeCTFont(size: Double, isHero: Bool, prefersSerif: Bool) -> CTFont {
        let fontSize = CGFloat(max(size, 6))
        #if canImport(UIKit)
        let weight: UIFont.Weight = isHero ? .heavy : .semibold
        let base = UIFont.systemFont(ofSize: fontSize, weight: weight)
        if prefersSerif, let desc = base.fontDescriptor.withDesign(.serif) {
            return UIFont(descriptor: desc, size: fontSize) as CTFont
        }
        return base as CTFont
        #elseif canImport(AppKit)
        let weight: NSFont.Weight = isHero ? .heavy : .semibold
        let base = NSFont.systemFont(ofSize: fontSize, weight: weight)
        if prefersSerif, let desc = base.fontDescriptor.withDesign(.serif) {
            return (NSFont(descriptor: desc, size: fontSize) ?? base) as CTFont
        }
        return base as CTFont
        #else
        return CTFontCreateUIFontForLanguage(.system, fontSize, nil)!
        #endif
    }

    private static func makeCTLine(text: String, font: CTFont) -> CTLine {
        let attr = NSAttributedString(
            string: text,
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]
        )
        return CTLineCreateWithAttributedString(attr)
    }

    private static func measureCTWidth(text: String, font: CTFont) -> Double {
        guard !text.isEmpty else { return 0 }
        let line = makeCTLine(text: text, font: font)
        return max(0, Double(CTLineGetTypographicBounds(line, nil, nil, nil)))
    }

    private static func wrapUTF16Ranges(
        text: String,
        font: CTFont,
        maxWidth: Double
    ) -> [Range<Int>] {
        guard !text.isEmpty else { return [] }
        let attr = NSAttributedString(
            string: text,
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]
        )
        let typesetter = CTTypesetterCreateWithAttributedString(attr)
        let totalLength = attr.length
        let safeMaxWidth = max(maxWidth, 1)
        var ranges: [Range<Int>] = []
        var offset = 0
        while offset < totalLength {
            var count = CTTypesetterSuggestLineBreak(typesetter, offset, safeMaxWidth)
            if count <= 0 {
                count = 1
            }
            let end = min(offset + count, totalLength)
            ranges.append(offset..<end)
            offset = end
        }
        return ranges
    }

    private static func isCJKOrFullwidthUnit(_ text: String) -> Bool {
        if FoliaLyricDocument.containsCJK(text) {
            return true
        }
        return text.unicodeScalars.contains { scalar in
            let v = scalar.value
            return (0x3000...0x303F).contains(v) || (0xFF00...0xFFEF).contains(v)
        }
    }

    private static func trimmedGraphemes(
        from sourceGraphemes: [FoliaGrapheme],
        utf16Ranges: [Range<Int>],
        matching utf16Range: Range<Int>
    ) -> [FoliaGrapheme] {
        var slice: [FoliaGrapheme] = []
        for idx in sourceGraphemes.indices {
            let gRange = utf16Ranges[idx]
            if gRange.lowerBound < utf16Range.upperBound && gRange.upperBound > utf16Range.lowerBound {
                slice.append(sourceGraphemes[idx])
            }
        }
        while let first = slice.first, first.isWhitespace {
            slice.removeFirst()
        }
        while let last = slice.last, last.isWhitespace {
            slice.removeLast()
        }
        return slice
    }

    private static func buildVisualRow(
        graphemes: [FoliaGrapheme],
        fallbackText: String,
        lineStart: TimeInterval,
        lineEnd: TimeInterval,
        font: CTFont
    ) -> (text: String, width: Double, startTime: TimeInterval, endTime: TimeInterval, units: [PrintingUnit]) {
        guard !graphemes.isEmpty else {
            let width = measureCTWidth(text: fallbackText, font: font)
            return (fallbackText, width, lineStart, lineEnd, [])
        }

        let rowText = graphemes.map(\.text).joined()
        let ctLine = makeCTLine(text: rowText, font: font)
        let rowWidth = max(0, Double(CTLineGetTypographicBounds(ctLine, nil, nil, nil)))

        var localUTF16Ranges: [Range<Int>] = []
        localUTF16Ranges.reserveCapacity(graphemes.count)
        var cursor = 0
        for g in graphemes {
            let len = g.text.utf16.count
            localUTF16Ranges.append(cursor..<(cursor + len))
            cursor += len
        }

        var units: [PrintingUnit] = []
        var prevUnitStart = -Double.infinity
        var idx = 0
        while idx < graphemes.count {
            let g = graphemes[idx]
            if g.isWhitespace {
                idx += 1
                continue
            }

            let unitIsCJK = isCJKOrFullwidthUnit(g.text)
            let startIdx = idx
            var endIdx = idx

            if !unitIsCJK {
                while endIdx + 1 < graphemes.count {
                    let next = graphemes[endIdx + 1]
                    if next.isWhitespace || isCJKOrFullwidthUnit(next.text) {
                        break
                    }
                    endIdx += 1
                }
            }

            let utf16Start = localUTF16Ranges[startIdx].lowerBound
            let utf16End = localUTF16Ranges[endIdx].upperBound
            let rawStartX = Double(CTLineGetOffsetForStringIndex(ctLine, utf16Start, nil))
            let rawEndX = Double(CTLineGetOffsetForStringIndex(ctLine, utf16End, nil))
            let startX = min(rawStartX, rawEndX)
            let endX = max(rawStartX, rawEndX)

            let rawStartTime = graphemes[startIdx].startTime
            let rawEndTime = graphemes[endIdx].endTime
            let startTime = max(rawStartTime, prevUnitStart)
            let endTime = max(rawEndTime, startTime + 0.04)
            prevUnitStart = startTime

            units.append(
                PrintingUnit(
                    startX: startX,
                    endX: max(endX, startX),
                    startTime: startTime,
                    endTime: endTime,
                    isCJK: unitIsCJK
                )
            )
            idx = endIdx + 1
        }

        let rowStart = units.first?.startTime ?? graphemes.first?.startTime ?? lineStart
        let rowEnd = units.last?.endTime ?? graphemes.last?.endTime ?? lineEnd
        return (rowText, rowWidth, rowStart, max(rowEnd, rowStart + 0.04), units)
    }

    static func buildSectionLayout(
        document: FoliaLyricDocument,
        metrics: Metrics,
        fontScale: Double,
        prefersSerif: Bool,
        trailingBlockLimit: Int? = nil
    ) -> SectionLayout {
        let allLines = document.lines
        let startIdx: Int
        if let trailingBlockLimit, allLines.count > trailingBlockLimit {
            startIdx = allLines.count - trailingBlockLimit
        } else {
            startIdx = 0
        }

        guard startIdx < allLines.count else {
            return SectionLayout(
                songID: document.songID,
                blocks: [],
                contentHeight: metrics.emptySectionHeight,
                bounds: CGRect(x: 0, y: 0, width: metrics.dividerWidth, height: metrics.emptySectionHeight)
            )
        }

        let baseSize = metrics.baseSize
        let maxWorldWidth = metrics.maxWorldWidth
        let minWrapFontSize = max(baseSize * 0.52, 13.0)
        var blocks: [ArticleBlock] = []
        blocks.reserveCapacity(allLines.count - startIdx)

        var cursorY: Double = 0
        var minX = Double.infinity
        var maxX = -Double.infinity
        var minY = Double.infinity
        var maxY = -Double.infinity

        for idx in startIdx..<allLines.count {
            let line = allLines[idx]
            let isHero = line.isChorus || (line.text.count <= 8 && line.hasReadableText)
            let targetFontSize = isHero ? baseSize * 1.32 : baseSize
            let sourceGraphemes = line.graphemes
            let sourceText = sourceGraphemes.isEmpty ? line.text : sourceGraphemes.map(\.text).joined()

            var sourceUTF16Ranges: [Range<Int>] = []
            sourceUTF16Ranges.reserveCapacity(sourceGraphemes.count)
            var utf16Cursor = 0
            for g in sourceGraphemes {
                let len = g.text.utf16.count
                sourceUTF16Ranges.append(utf16Cursor..<(utf16Cursor + len))
                utf16Cursor += len
            }

            let targetCTFont = makeCTFont(size: targetFontSize, isHero: isHero, prefersSerif: prefersSerif)
            let singleLineWidth = measureCTWidth(text: sourceText, font: targetCTFont)

            var fontSize = targetFontSize
            var ctFont = targetCTFont
            var rowGraphemeSlices: [[FoliaGrapheme]]

            if singleLineWidth <= maxWorldWidth || sourceText.isEmpty {
                rowGraphemeSlices = sourceGraphemes.isEmpty ? [] : [sourceGraphemes]
            } else if maxWorldWidth / max(singleLineWidth, 1) >= 0.84 {
                fontSize = targetFontSize * (maxWorldWidth / singleLineWidth)
                ctFont = makeCTFont(size: fontSize, isHero: isHero, prefersSerif: prefersSerif)
                rowGraphemeSlices = sourceGraphemes.isEmpty ? [] : [sourceGraphemes]
            } else {
                fontSize = isHero ? baseSize * 1.18 : baseSize
                ctFont = makeCTFont(size: fontSize, isHero: isHero, prefersSerif: prefersSerif)
                var chosenRanges = wrapUTF16Ranges(text: sourceText, font: ctFont, maxWidth: maxWorldWidth)

                // If greedy wrapping exceeds 4 rows, shrink iteratively down to floor.
                while chosenRanges.count > 4 && fontSize > minWrapFontSize {
                    let nextSize = max(fontSize * 0.90, minWrapFontSize)
                    if abs(nextSize - fontSize) < 0.01 { break }
                    fontSize = nextSize
                    ctFont = makeCTFont(size: fontSize, isHero: isHero, prefersSerif: prefersSerif)
                    chosenRanges = wrapUTF16Ranges(text: sourceText, font: ctFont, maxWidth: maxWorldWidth)
                }

                // Balanced wrapping to avoid orphan last words when row count is 2...4.
                let rowCount = chosenRanges.count
                if (2...4).contains(rowCount) {
                    let fullWidth = measureCTWidth(text: sourceText, font: ctFont)
                    let factors = [1.08, 1.16, 1.24, 1.32]
                    for factor in factors {
                        let candidateWidth = min(ceil(fullWidth / Double(rowCount) * factor), maxWorldWidth)
                        if candidateWidth >= maxWorldWidth - 1 { continue }
                        let candidateRanges = wrapUTF16Ranges(text: sourceText, font: ctFont, maxWidth: candidateWidth)
                        guard candidateRanges.count <= rowCount else { continue }
                        let allFit = candidateRanges.allSatisfy { range in
                            let slice = trimmedGraphemes(from: sourceGraphemes, utf16Ranges: sourceUTF16Ranges, matching: range)
                            let text = slice.isEmpty ? "" : slice.map(\.text).joined()
                            return measureCTWidth(text: text, font: ctFont) <= maxWorldWidth + 0.5
                        }
                        if allFit {
                            chosenRanges = candidateRanges
                            break
                        }
                    }
                }

                rowGraphemeSlices = chosenRanges.compactMap { range in
                    let slice = trimmedGraphemes(from: sourceGraphemes, utf16Ranges: sourceUTF16Ranges, matching: range)
                    return slice.isEmpty ? nil : slice
                }
            }

            if rowGraphemeSlices.isEmpty && !sourceGraphemes.isEmpty {
                rowGraphemeSlices = [sourceGraphemes]
            }

            var builtRawRows = rowGraphemeSlices.map { slice in
                buildVisualRow(
                    graphemes: slice,
                    fallbackText: sourceText,
                    lineStart: line.startTime,
                    lineEnd: line.endTime,
                    font: ctFont
                )
            }
            if builtRawRows.isEmpty {
                builtRawRows = [
                    buildVisualRow(
                        graphemes: [],
                        fallbackText: sourceText,
                        lineStart: line.startTime,
                        lineEnd: line.endTime,
                        font: ctFont
                    )
                ]
            }

            // Ensure no unbreakable token/row exceeds maxWorldWidth.
            let maxMeasuredRowW = builtRawRows.map(\.width).max() ?? 0
            if maxMeasuredRowW > maxWorldWidth && maxMeasuredRowW > 1 {
                fontSize *= maxWorldWidth / maxMeasuredRowW
                ctFont = makeCTFont(size: fontSize, isHero: isHero, prefersSerif: prefersSerif)
                if rowGraphemeSlices.isEmpty {
                    builtRawRows = [
                        buildVisualRow(
                            graphemes: [],
                            fallbackText: sourceText,
                            lineStart: line.startTime,
                            lineEnd: line.endTime,
                            font: ctFont
                        )
                    ]
                } else {
                    builtRawRows = rowGraphemeSlices.map { slice in
                        buildVisualRow(
                            graphemes: slice,
                            fallbackText: sourceText,
                            lineStart: line.startTime,
                            lineEnd: line.endTime,
                            font: ctFont
                        )
                    }
                }
            }

            let lineHeight = fontSize * 1.48
            let rowPitch = fontSize * 1.40
            let totalRowsSpan = Double(max(builtRawRows.count - 1, 0)) * rowPitch
            let rows: [VisualRow] = builtRawRows.enumerated().map { rIdx, raw in
                let yOffset = -totalRowsSpan * 0.5 + Double(rIdx) * rowPitch
                return VisualRow(
                    text: raw.text,
                    width: raw.width,
                    yOffset: yOffset,
                    startTime: raw.startTime,
                    endTime: raw.endTime,
                    units: raw.units
                )
            }

            let width = max(rows.map(\.width).max() ?? 0, fontSize)
            let height = lineHeight + totalRowsSpan

            let alignSeed = FoliaDeterministicRandom.unit(line.seed ^ 0x4B)
            let alignment: ArticleBlock.Alignment = isHero
                ? .center
                : (alignSeed < 0.62 ? .leading : (alignSeed < 0.86 ? .center : .trailing))

            let centerX: Double
            switch alignment {
            case .leading:
                centerX = width * 0.5
            case .center:
                centerX = max(maxWorldWidth * 0.45, width * 0.5)
            case .trailing:
                centerX = max(maxWorldWidth * 0.86 - width * 0.5, width * 0.5)
            }

            let blockY = cursorY + height * 0.5
            blocks.append(
                ArticleBlock(
                    line: line,
                    x: centerX,
                    y: blockY,
                    width: width,
                    height: height,
                    fontSize: fontSize,
                    lineHeight: lineHeight,
                    isHero: isHero,
                    indexLabel: String(format: "%02d", idx + 1),
                    alignment: alignment,
                    rows: rows
                )
            )

            minX = min(minX, centerX - width * 0.5)
            maxX = max(maxX, centerX + width * 0.5)
            minY = min(minY, blockY - height * 0.5)
            maxY = max(maxY, blockY + height * 0.5)

            let isLast = idx + 1 == allLines.count
            if isLast {
                cursorY += height
            } else {
                let sectionGap = (allLines[idx + 1].startTime - line.endTime > 2.4) ? lineHeight * 0.85 : 0
                cursorY += height + (isHero ? 26 : 16) + sectionGap
            }
        }

        let contentHeight = max(cursorY, metrics.emptySectionHeight)
        let bounds = minX.isFinite
            ? CGRect(x: minX, y: minY, width: max(maxX - minX, 1), height: max(maxY - minY, 1))
            : CGRect(x: 0, y: 0, width: metrics.dividerWidth, height: contentHeight)
        return SectionLayout(
            songID: document.songID,
            blocks: blocks,
            contentHeight: contentHeight,
            bounds: bounds
        )
    }

    static func buildStreamLayout(
        currentDocument: FoliaLyricDocument,
        previousDocument: FoliaLyricDocument?,
        upcomingDocument: FoliaLyricDocument?,
        size: CGSize,
        fontScale: Double,
        prefersSerif: Bool
    ) -> StreamLayout {
        let metrics = computeMetrics(size: size, fontScale: fontScale)
        let currentSection = buildSectionLayout(
            document: currentDocument,
            metrics: metrics,
            fontScale: fontScale,
            prefersSerif: prefersSerif
        )
        let leadingDivider = makeLeadingDivider(forOriginY: 0, metrics: metrics)

        let previousSection: SectionLayout?
        let previousOriginY: Double?
        let previousDivider: DividerFrame?
        if let previousDocument, previousDocument.songID != currentDocument.songID {
            let section = buildSectionLayout(
                document: previousDocument,
                metrics: metrics,
                fontScale: fontScale,
                prefersSerif: prefersSerif,
                trailingBlockLimit: 14
            )
            let prevBottomY = leadingDivider.topY - metrics.dividerTopGap
            let originY = prevBottomY - section.contentHeight
            previousSection = section
            previousOriginY = originY
            previousDivider = makeLeadingDivider(forOriginY: originY, metrics: metrics)
        } else {
            previousSection = nil
            previousOriginY = nil
            previousDivider = nil
        }

        let upcomingDivider: DividerFrame?
        let upcomingSection: SectionLayout?
        let nextOriginY: Double?
        if let upcomingDocument, upcomingDocument.songID != currentDocument.songID {
            upcomingDivider = makeUpcomingDivider(afterContentHeight: currentSection.contentHeight, metrics: metrics)
            let originY = upcomingOriginY(afterContentHeight: currentSection.contentHeight, metrics: metrics)
            upcomingSection = buildSectionLayout(
                document: upcomingDocument,
                metrics: metrics,
                fontScale: fontScale,
                prefersSerif: prefersSerif
            )
            nextOriginY = originY
        } else {
            upcomingDivider = nil
            upcomingSection = nil
            nextOriginY = nil
        }

        let railTopY = (previousDivider?.topY ?? previousOriginY ?? leadingDivider.topY) - 40
        let railBottomY: Double
        if let upcomingSection, let nextOriginY {
            railBottomY = nextOriginY + upcomingSection.contentHeight + 40
        } else if let upcomingDivider {
            railBottomY = upcomingDivider.bottomY + 40
        } else {
            railBottomY = currentSection.contentHeight + 40
        }

        return StreamLayout(
            metrics: metrics,
            currentSection: currentSection,
            leadingDivider: leadingDivider,
            previousSection: previousSection,
            previousOriginY: previousOriginY,
            previousDivider: previousDivider,
            upcomingDivider: upcomingDivider,
            upcomingSection: upcomingSection,
            upcomingOriginY: nextOriginY,
            railTopY: railTopY,
            railBottomY: railBottomY
        )
    }

    // MARK: - View Body

    var body: some View {
        Canvas { context, size in
            guard size.width > 20, size.height > 20 else { return }
            let hasCurrentMetadata = !input.document.songTitle.isEmpty || input.artworkURL != nil || input.crispCoverImage != nil
            guard !input.document.lines.isEmpty || hasCurrentMetadata else { return }

            let stream = resolveStreamLayout(size: size)
            let playTime = input.playbackTime
            let upcoming = input.upcomingChapter
            let upcomingPalette = upcoming?.palette ?? input.palette
            let upcomingDoc = upcoming?.document
            let incomingTime = upcoming?.estimatedIncomingPlaybackTime
            let autoMixProgress = upcoming?.autoMixProgress

            let currentBlocks = stream.currentSection.blocks
            let firstReadableBlock = currentBlocks.first(where: { $0.line.hasReadableText })
            let lastReadableIndex = currentBlocks.lastIndex(where: { $0.line.hasReadableText })
            let lastReadableBlock = lastReadableIndex.map { currentBlocks[$0] }
            let hasFinishedLastLine: Bool = {
                guard let lastReadableBlock else { return true }
                return playTime >= lastReadableBlock.line.endTime + 0.35
            }()

            let upcomingFirstReadableStart = stream.upcomingSection?.blocks.first(where: { $0.line.hasReadableText })?.line.startTime
            let incomingVocalsActive: Bool = {
                guard stream.upcomingSection != nil,
                      !(stream.upcomingSection?.blocks.isEmpty ?? true),
                      let incomingTime,
                      let upcomingFirstReadableStart else {
                    return false
                }
                return incomingTime >= upcomingFirstReadableStart - 0.35
                    && (hasFinishedLastLine || (autoMixProgress ?? 0) >= 0.42)
            }()

            let upcomingRuntime: FoliaRuntimeState? = {
                guard incomingVocalsActive, let upcomingDoc, let incomingTime else { return nil }
                return FoliaRuntimeState.resolve(document: upcomingDoc, at: incomingTime)
            }()

            let targetX: Double
            let targetY: Double
            let targetScale: Double
            let smoothTime: Double
            let isOverview: Bool
            var leadingEmphasis: Double = 0.25
            var upcomingEmphasis: Double = 0.22
            let isNarrow = size.width < 600

            if incomingVocalsActive,
               let upcomingSection = stream.upcomingSection,
               let upcomingOriginY = stream.upcomingOriginY,
               let incomingTime {
                isOverview = false
                let activeIdx = min(max(upcomingRuntime?.activeIndex ?? 0, 0), upcomingSection.blocks.count - 1)
                let block = upcomingSection.blocks[activeIdx]
                let target = cameraTarget(
                    for: block,
                    originY: upcomingOriginY,
                    playTime: incomingTime,
                    size: size,
                    metrics: stream.metrics,
                    audioBeatPulse: input.audio.beatPulse
                )
                targetScale = target.scale
                targetX = target.x
                targetY = target.y
                smoothTime = 0.40 / input.intensity.cameraExcursionScale
                upcomingEmphasis = 0.90
            } else if currentBlocks.isEmpty {
                isOverview = false
                if let upcomingDivider = stream.upcomingDivider, (autoMixProgress ?? 0) >= 0.50 {
                    targetScale = isNarrow ? 0.98 : 1.02
                    targetX = upcomingDivider.focusX
                    targetY = upcomingDivider.centerY + 24
                    smoothTime = 0.72
                    upcomingEmphasis = 1.0
                } else {
                    targetScale = isNarrow ? 0.98 : 1.04
                    targetX = stream.leadingDivider.focusX
                    targetY = stream.leadingDivider.centerY + 22
                    smoothTime = 0.55
                    leadingEmphasis = 0.95
                }
            } else if let upcomingDivider = stream.upcomingDivider,
                      let lastReadableBlock,
                      hasFinishedLastLine || ((autoMixProgress ?? 0) >= 0.30 && playTime >= lastReadableBlock.line.startTime + lastReadableBlock.line.duration * 0.65) {
                isOverview = false
                targetScale = isNarrow ? 0.98 : 1.02
                targetX = upcomingDivider.focusX
                targetY = upcomingDivider.centerY + 26
                smoothTime = 0.72
                upcomingEmphasis = 1.0
            } else if stream.upcomingDivider == nil,
                      let lastReadableBlock,
                      playTime >= lastReadableBlock.line.startTime + lastReadableBlock.line.duration * 0.55 {
                isOverview = true
                targetX = Double(stream.currentSection.bounds.midX)
                targetY = Double(stream.currentSection.bounds.midY)
                let fitX = Double(size.width * 0.80) / max(Double(stream.currentSection.bounds.width), 1)
                let fitY = Double(size.height * 0.72) / max(Double(stream.currentSection.bounds.height), 1)
                targetScale = FoliaDeterministicRandom.clamped(min(fitX, fitY), to: 0.24...1.0)
                smoothTime = 0.85
            } else if let firstReadableBlock, playTime < firstReadableBlock.line.startTime {
                isOverview = false
                let untilFirst = firstReadableBlock.line.startTime - playTime
                if untilFirst > 1.6 {
                    targetScale = isNarrow ? 0.98 : 1.02
                    targetX = stream.leadingDivider.focusX
                    targetY = stream.leadingDivider.centerY + 26
                    smoothTime = 0.58
                    leadingEmphasis = 0.98
                } else {
                    let target = cameraTarget(
                        for: firstReadableBlock,
                        originY: 0,
                        playTime: firstReadableBlock.line.startTime,
                        size: size,
                        metrics: stream.metrics,
                        audioBeatPulse: 0
                    )
                    targetScale = target.scale
                    targetX = target.x
                    targetY = target.y
                    smoothTime = 0.48
                    leadingEmphasis = 0.65
                }
            } else {
                isOverview = false
                let activeIdx = min(max(input.runtime.activeIndex ?? 0, 0), currentBlocks.count - 1)
                let block = currentBlocks[activeIdx]
                let target = cameraTarget(
                    for: block,
                    originY: 0,
                    playTime: playTime,
                    size: size,
                    metrics: stream.metrics,
                    audioBeatPulse: input.audio.beatPulse
                )
                var baseTargetY = target.y

                if input.runtime.isInterlude,
                   activeIdx + 1 < currentBlocks.count,
                   let progress = input.runtime.interludeProgress,
                   progress > 0.65 {
                    let driftT = FoliaDeterministicRandom.easeInOutCubic((progress - 0.65) / 0.35) * 0.35
                    baseTargetY += (currentBlocks[activeIdx + 1].y - block.y) * driftT
                }

                targetScale = target.scale
                targetX = target.x
                targetY = baseTargetY
                smoothTime = 0.34 / input.intensity.cameraExcursionScale
                if activeIdx == 0 {
                    leadingEmphasis = 0.62
                }
                if activeIdx + 1 >= currentBlocks.count, stream.upcomingDivider != nil {
                    upcomingEmphasis = 0.65
                }
            }

            let dt: Double
            if let last = camera.lastVisualTime {
                dt = max(0, min(input.visualTime - last, 0.12))
            } else {
                dt = 0
            }
            camera.lastVisualTime = input.visualTime

            if input.reduceMotion || dt == 0 {
                camera.x = targetX
                camera.y = targetY
                camera.scale = targetScale
                camera.vx = 0
                camera.vy = 0
                camera.vScale = 0
            } else {
                camera.x = FoliaDeterministicRandom.smoothDamp(current: camera.x, target: targetX, velocity: &camera.vx, smoothTime: smoothTime, deltaTime: dt)
                camera.y = FoliaDeterministicRandom.smoothDamp(current: camera.y, target: targetY, velocity: &camera.vy, smoothTime: smoothTime, deltaTime: dt)
                camera.scale = FoliaDeterministicRandom.smoothDamp(current: camera.scale, target: targetScale, velocity: &camera.vScale, smoothTime: smoothTime * 1.25, deltaTime: dt)
            }

            var worldCtx = context
            worldCtx.translateBy(x: size.width * 0.5, y: size.height * 0.46)
            worldCtx.scaleBy(x: camera.scale, y: camera.scale)
            worldCtx.translateBy(x: -camera.x, y: -camera.y)

            let invScale = 1.0 / max(camera.scale, 0.1)
            let halfH = Double(size.height) * 0.72 * invScale
            let minVisY = camera.y - halfH
            let maxVisY = camera.y + halfH

            // Continuous architectural left margin rail spanning previous -> current -> upcoming.
            let marginX = Metrics.marginX
            var railPath = Path()
            railPath.move(to: CGPoint(x: marginX, y: stream.railTopY))
            railPath.addLine(to: CGPoint(x: marginX, y: stream.railBottomY))
            worldCtx.stroke(railPath, with: .color(input.palette.secondaryTextColor.opacity(0.14)), lineWidth: 1)

            // 1. Previous track tail (archived smoothly above leading divider after advance)
            if let prevSnapshot = camera.previousTrack,
               let prevSection = stream.previousSection,
               let prevOriginY = stream.previousOriginY {
                if let prevDivider = stream.previousDivider {
                    drawDivider(
                        in: &worldCtx,
                        frame: prevDivider,
                        metrics: stream.metrics,
                        title: prevSnapshot.document.songTitle,
                        artist: prevSnapshot.document.artistName,
                        coverImage: prevSnapshot.coverImage,
                        palette: prevSnapshot.palette,
                        eyebrow: L10n.string("ui.player.now_playing"),
                        autoMixProgress: nil,
                        emphasis: 0.14,
                        minVisY: minVisY,
                        maxVisY: maxVisY
                    )
                }
                drawArchivedBlocks(
                    in: &worldCtx,
                    blocks: prevSection.blocks,
                    originY: prevOriginY,
                    palette: prevSnapshot.palette,
                    marginX: marginX,
                    minVisY: minVisY,
                    maxVisY: maxVisY
                )
            }

            // 2. Leading cover divider for current track
            drawDivider(
                in: &worldCtx,
                frame: stream.leadingDivider,
                metrics: stream.metrics,
                title: input.document.songTitle,
                artist: input.document.artistName,
                coverImage: input.crispCoverImage,
                palette: input.palette,
                eyebrow: L10n.string("ui.player.now_playing"),
                autoMixProgress: nil,
                emphasis: leadingEmphasis,
                minVisY: minVisY,
                maxVisY: maxVisY
            )

            // 3. Current track lyrics (or editorial breathing indicator when empty)
            if currentBlocks.isEmpty {
                drawEmptySectionIndicator(
                    in: &worldCtx,
                    metrics: stream.metrics,
                    originY: 0,
                    palette: input.palette,
                    message: input.unavailableMessage,
                    minVisY: minVisY,
                    maxVisY: maxVisY
                )
            } else {
                drawSongBlocks(
                    in: &worldCtx,
                    blocks: currentBlocks,
                    originY: 0,
                    playTime: playTime,
                    activeIndex: input.runtime.activeIndex,
                    palette: input.palette,
                    isOverview: isOverview,
                    isUpcomingPreview: false,
                    marginX: marginX,
                    minVisY: minVisY,
                    maxVisY: maxVisY
                )
            }

            // 4. Inline upcoming cover divider + spliced next-song lyrics
            if let upcomingDoc,
               let upcomingDivider = stream.upcomingDivider,
               let upcomingSection = stream.upcomingSection,
               let upcomingOriginY = stream.upcomingOriginY {
                let isAutoMix = autoMixProgress != nil
                drawDivider(
                    in: &worldCtx,
                    frame: upcomingDivider,
                    metrics: stream.metrics,
                    title: upcomingDoc.songTitle,
                    artist: upcomingDoc.artistName,
                    coverImage: upcoming?.crispCoverImage,
                    palette: upcomingPalette,
                    eyebrow: L10n.string(isAutoMix ? "ui.player.mixing" : "ui.player.up_next"),
                    autoMixProgress: autoMixProgress,
                    emphasis: upcomingEmphasis,
                    minVisY: minVisY,
                    maxVisY: maxVisY
                )

                if upcomingSection.blocks.isEmpty {
                    drawEmptySectionIndicator(
                        in: &worldCtx,
                        metrics: stream.metrics,
                        originY: upcomingOriginY,
                        palette: upcomingPalette,
                        message: nil,
                        minVisY: minVisY,
                        maxVisY: maxVisY
                    )
                } else {
                    drawSongBlocks(
                        in: &worldCtx,
                        blocks: upcomingSection.blocks,
                        originY: upcomingOriginY,
                        playTime: incomingVocalsActive ? (incomingTime ?? -1) : -1,
                        activeIndex: incomingVocalsActive ? upcomingRuntime?.activeIndex : nil,
                        palette: upcomingPalette,
                        isOverview: false,
                        isUpcomingPreview: !incomingVocalsActive,
                        marginX: marginX,
                        minVisY: minVisY,
                        maxVisY: maxVisY
                    )
                }
            }
        }
    }

    // MARK: - Stream Cache & Seamless Rebase

    private func cameraTarget(
        for block: ArticleBlock,
        originY: Double,
        playTime: TimeInterval,
        size: CGSize,
        metrics: Metrics,
        audioBeatPulse: Double
    ) -> (x: Double, y: Double, scale: Double) {
        let isNarrow = size.width < 600
        let activeRow = block.rows.last(where: { playTime >= $0.startTime - 0.08 }) ?? block.rows.first
        let rowStartTime = activeRow?.startTime ?? block.line.startTime
        let rowDuration = max((activeRow?.endTime ?? block.line.endTime) - rowStartTime, 0.2)
        let printedProgress = FoliaDeterministicRandom.clamped((playTime - rowStartTime) / rowDuration, to: 0...1)

        let rowWidth = activeRow?.width ?? block.width
        let rowLeft = activeRow.map { rowLeftX(for: $0, in: block) } ?? (block.x - block.width * 0.5)
        let rowCenterX = rowLeft + rowWidth * 0.5
        let rawTargetX: Double
        if block.alignment == .center {
            rawTargetX = rowCenterX + (printedProgress - 0.5) * rowWidth * 0.28
        } else if isNarrow {
            rawTargetX = rowLeft + rowWidth * printedProgress * 0.62 + rowWidth * 0.16
        } else {
            rawTargetX = max(
                metrics.dividerWidth * 0.48,
                rowLeft + rowWidth * printedProgress * 0.62 + rowWidth * 0.16
            )
        }
        let targetY = originY + block.y + (activeRow?.yOffset ?? 0) * 0.45

        let baseTargetScale: Double
        if isNarrow {
            baseTargetScale = block.isHero ? 1.03 : 0.98
        } else if block.rows.count > 1 {
            baseTargetScale = block.isHero ? 1.08 : 1.02
        } else {
            baseTargetScale = block.isHero ? 1.14 : 1.05
        }
        let desiredScale = baseTargetScale * (1.0 + audioBeatPulse * 0.022)
        let neededWidth = max(max(block.x + block.width * 0.5, metrics.dividerWidth) + 22 - (Metrics.marginX - 24), 120)
        let maxFitScale = (Double(size.width) - (isNarrow ? 20 : 40)) / neededWidth
        let scale = min(desiredScale, max(maxFitScale, 0.92))

        let visibleHalfW = Double(size.width) * 0.5 / max(scale, 0.2)
        let leftBound = min(Metrics.marginX - 24, block.x - block.width * 0.5 - 14)
        let rightBound = max(block.x + block.width * 0.5 + 20, metrics.dividerWidth + 14)
        let minCenterX = rightBound - visibleHalfW
        let maxCenterX = leftBound + visibleHalfW
        let targetX: Double
        if minCenterX <= maxCenterX {
            targetX = FoliaDeterministicRandom.clamped(rawTargetX, to: minCenterX...maxCenterX)
        } else {
            let blockLeftClamp = block.x - block.width * 0.5 + visibleHalfW - 14
            let blockRightClamp = block.x + block.width * 0.5 - visibleHalfW + 14
            if blockLeftClamp <= blockRightClamp {
                targetX = FoliaDeterministicRandom.clamped(rawTargetX, to: blockLeftClamp...blockRightClamp)
            } else {
                targetX = block.x
            }
        }

        return (targetX, targetY, scale)
    }

    private func resolveStreamLayout(size: CGSize) -> StreamLayout {
        let upcomingDoc = input.upcomingChapter?.document
        let key = LayoutKey(
            songID: input.document.songID,
            lineCount: input.document.lines.count,
            upcomingSongID: upcomingDoc?.songID,
            upcomingLineCount: upcomingDoc?.lines.count ?? 0,
            widthBucket: Int((size.width / 40).rounded()),
            heightBucket: Int((size.height / 60).rounded()),
            fontScaleBucket: Int((input.fontScale * 20).rounded()),
            prefersSerif: input.prefersSerif
        )

        if camera.cachedKey == key, let existing = camera.cachedStream {
            camera.lastCurrentDocument = input.document
            if let cover = input.crispCoverImage {
                camera.lastCurrentCoverImage = cover
            }
            camera.lastCurrentPalette = input.palette
            return existing
        }

        let previousSongID = camera.cachedKey?.songID
        let songChanged = previousSongID != nil && previousSongID != key.songID

        if songChanged {
            if let prevDoc = camera.lastCurrentDocument,
               prevDoc.songID != input.document.songID,
               camera.cachedUpcomingSongID == key.songID,
               let prevUpcomingOriginY = camera.cachedUpcomingOriginY {
                // Natural advance into the already-spliced upcoming chapter: rebase without a jump.
                camera.previousTrack = PreviousTrackSnapshot(
                    document: prevDoc,
                    coverImage: camera.lastCurrentCoverImage,
                    palette: camera.lastCurrentPalette ?? input.palette
                )
                let rebased = Self.rebasedCameraY(
                    oldCameraY: camera.y,
                    oldUpcomingOriginY: prevUpcomingOriginY
                )
                camera.y = rebased.y
                if rebased.shouldResetVelocity {
                    camera.vy = 0
                }
            } else {
                // Unrelated jump (e.g., picked a song from queue/search).
                camera.previousTrack = nil
                camera.lastVisualTime = nil
            }
        }

        let built = Self.buildStreamLayout(
            currentDocument: input.document,
            previousDocument: camera.previousTrack?.document,
            upcomingDocument: upcomingDoc,
            size: size,
            fontScale: input.fontScale,
            prefersSerif: input.prefersSerif
        )

        if camera.cachedKey == nil || (songChanged && camera.previousTrack == nil) {
            let firstReadable = built.currentSection.blocks.first(where: { $0.line.hasReadableText })
            if input.playbackTime < (firstReadable?.line.startTime ?? .infinity) - 1.6 || firstReadable == nil {
                camera.x = built.leadingDivider.focusX
                camera.y = built.leadingDivider.centerY + 26
                camera.scale = size.width < 600 ? 0.98 : 1.02
            } else if let firstReadable {
                let target = cameraTarget(
                    for: firstReadable,
                    originY: 0,
                    playTime: input.playbackTime,
                    size: size,
                    metrics: built.metrics,
                    audioBeatPulse: 0
                )
                camera.x = target.x
                camera.y = target.y
                camera.scale = target.scale
            }
            camera.vx = 0
            camera.vy = 0
            camera.vScale = 0
            camera.lastVisualTime = nil
        }

        camera.cachedKey = key
        camera.cachedStream = built
        camera.cachedUpcomingSongID = upcomingDoc?.songID
        camera.cachedUpcomingOriginY = built.upcomingOriginY
        camera.lastCurrentDocument = input.document
        camera.lastCurrentCoverImage = input.crispCoverImage
        camera.lastCurrentPalette = input.palette
        return built
    }

    // MARK: - Drawing Helpers

    private func drawDivider(
        in worldCtx: inout GraphicsContext,
        frame: DividerFrame,
        metrics: Metrics,
        title: String,
        artist: String,
        coverImage: CGImage?,
        palette: FoliaThemePalette,
        eyebrow: String,
        autoMixProgress: Double?,
        emphasis: Double,
        minVisY: Double,
        maxVisY: Double
    ) {
        guard frame.bottomY >= minVisY - 40 && frame.topY <= maxVisY + 40 else { return }

        let marginX = Metrics.marginX
        let clampedEmphasis = FoliaDeterministicRandom.clamped(emphasis, to: 0.1...1.0)
        let lineEndX = frame.width
        let accentSegmentEndX = min(marginX + 120, lineEndX)

        // Top & bottom editorial hairlines
        var hairlines = Path()
        hairlines.move(to: CGPoint(x: marginX, y: frame.topY))
        hairlines.addLine(to: CGPoint(x: lineEndX, y: frame.topY))
        hairlines.move(to: CGPoint(x: marginX, y: frame.bottomY))
        hairlines.addLine(to: CGPoint(x: lineEndX, y: frame.bottomY))
        worldCtx.stroke(hairlines, with: .color(palette.secondaryTextColor.opacity(0.14 + clampedEmphasis * 0.08)), lineWidth: 1)

        var accentRule = Path()
        accentRule.move(to: CGPoint(x: marginX, y: frame.topY))
        accentRule.addLine(to: CGPoint(x: accentSegmentEndX, y: frame.topY))
        worldCtx.stroke(accentRule, with: .color(palette.accentColor.opacity(0.28 + clampedEmphasis * 0.56)), lineWidth: 1.5)

        // Editorial diamond marker on the left architectural rail
        let diamondHalf: CGFloat = 4.0
        var diamond = Path()
        let dc = CGPoint(x: marginX, y: frame.centerY)
        diamond.move(to: CGPoint(x: dc.x, y: dc.y - diamondHalf))
        diamond.addLine(to: CGPoint(x: dc.x + diamondHalf, y: dc.y))
        diamond.addLine(to: CGPoint(x: dc.x, y: dc.y + diamondHalf))
        diamond.addLine(to: CGPoint(x: dc.x - diamondHalf, y: dc.y))
        diamond.closeSubpath()
        worldCtx.drawLayer { layer in
            if input.glowIntensity > 0.05 && clampedEmphasis > 0.4 {
                layer.addFilter(.shadow(color: palette.glowColor.opacity(0.65 * clampedEmphasis * input.glowIntensity), radius: 7))
            }
            layer.fill(diamond, with: .color(palette.accentColor.opacity(0.45 + clampedEmphasis * 0.52)))
        }

        // Crisp rounded-square cover art (aspect-fill)
        let coverRect = CGRect(
            x: 0,
            y: frame.centerY - frame.coverSize * 0.5,
            width: frame.coverSize,
            height: frame.coverSize
        )
        let coverRadius = min(max(frame.coverSize * 0.14, 10), 16)
        let coverShape = Path(roundedRect: coverRect, cornerRadius: coverRadius, style: .continuous)

        worldCtx.drawLayer { shadowLayer in
            shadowLayer.addFilter(.shadow(color: .black.opacity(0.44), radius: 14, x: 0, y: 8))
            if input.glowIntensity > 0.05 {
                shadowLayer.addFilter(.shadow(color: palette.glowColor.opacity(0.20 + clampedEmphasis * 0.24), radius: 22))
            }
            shadowLayer.fill(coverShape, with: .color(palette.backgroundColor.opacity(0.92)))
        }

        if let coverImage, coverImage.width > 0, coverImage.height > 0 {
            var imgCtx = worldCtx
            imgCtx.clip(to: coverShape)
            let imgW = Double(coverImage.width)
            let imgH = Double(coverImage.height)
            let fillScale = max(Double(coverRect.width) / imgW, Double(coverRect.height) / imgH)
            let drawW = imgW * fillScale
            let drawH = imgH * fillScale
            let drawRect = CGRect(
                x: Double(coverRect.midX) - drawW * 0.5,
                y: Double(coverRect.midY) - drawH * 0.5,
                width: drawW,
                height: drawH
            )
            imgCtx.draw(Image(decorative: coverImage, scale: 1.0), in: drawRect)
        } else {
            worldCtx.fill(coverShape, with: .color(palette.accentColor.opacity(0.22)))
            let note = worldCtx.resolve(
                Image(systemName: "music.note")
                    .symbolRenderingMode(.monochrome)
            )
            let iconSize = frame.coverSize * 0.34
            let iconRect = CGRect(
                x: Double(coverRect.midX) - iconSize * 0.5,
                y: Double(coverRect.midY) - iconSize * 0.5,
                width: iconSize,
                height: iconSize
            )
            var iconCtx = worldCtx
            iconCtx.opacity = 0.72
            iconCtx.draw(note, in: iconRect)
        }

        worldCtx.stroke(coverShape, with: .color(.white.opacity(0.18 + clampedEmphasis * 0.08)), lineWidth: 0.9)

        // Text column: eyebrow (+ AutoMix capsule progress bar), wrapped title, single-line artist
        let textX = frame.coverSize + 18
        let maxTextW = max(frame.width - textX, 96)
        let eyebrowFont = Font.system(size: 10.5, weight: .semibold, design: .monospaced)
        let eyebrowText = worldCtx.resolve(
            Text(verbatim: eyebrow)
                .font(eyebrowFont)
                .foregroundColor(palette.accentColor.opacity(0.68 + clampedEmphasis * 0.30))
        )
        let eyebrowSize = eyebrowText.measure(in: CGSize(width: maxTextW, height: 18))

        let titleFontSize = min(max(metrics.baseSize * 0.80, 17), 30)
        let titleFont = FoliaTypography.font(size: CGFloat(titleFontSize), weight: .bold, serif: input.prefersSerif)
        let displayTitle = title.isEmpty ? "—" : title
        let titleText = worldCtx.resolve(
            Text(verbatim: displayTitle)
                .font(titleFont)
                .foregroundColor(palette.primaryTextColor.opacity(0.62 + clampedEmphasis * 0.36))
        )
        let maxTitleH = titleFontSize * 2.55
        let measuredTitleSize = titleText.measure(in: CGSize(width: maxTextW, height: 400))
        let drawTitleH = min(Double(measuredTitleSize.height), maxTitleH)

        let artistFontSize = min(max(metrics.baseSize * 0.45, 12), 17)
        let artistFont = FoliaTypography.font(size: CGFloat(artistFontSize), weight: .medium, serif: input.prefersSerif)
        let hasArtist = !artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let artistText = hasArtist
            ? worldCtx.resolve(
                Text(verbatim: artist)
                    .font(artistFont)
                    .foregroundColor(palette.secondaryTextColor.opacity(0.48 + clampedEmphasis * 0.34))
            )
            : nil
        let artistLineH = artistFontSize * 1.38

        let eyebrowToTitleGap = 4.0
        let titleToArtistGap = hasArtist ? 4.0 : 0.0
        let totalTextH = Double(eyebrowSize.height) + eyebrowToTitleGap + drawTitleH + (hasArtist ? (titleToArtistGap + artistLineH) : 0)
        var cursorY = frame.centerY - totalTextH * 0.5

        worldCtx.draw(
            eyebrowText,
            in: CGRect(x: textX, y: cursorY, width: maxTextW, height: Double(eyebrowSize.height))
        )

        if let autoMixProgress {
            let barW = 68.0
            let barH = 3.2
            let barX = textX + Double(eyebrowSize.width) + 10
            if barX + barW <= textX + maxTextW {
                let barY = cursorY + (Double(eyebrowSize.height) - barH) * 0.5
                let trackRect = CGRect(x: barX, y: barY, width: barW, height: barH)
                worldCtx.fill(Path(roundedRect: trackRect, cornerRadius: barH * 0.5), with: .color(.white.opacity(0.18)))
                let clamped = FoliaDeterministicRandom.clamped(autoMixProgress, to: 0...1)
                let fillW = max(barH, barW * clamped)
                let fillRect = CGRect(x: barX, y: barY, width: fillW, height: barH)
                worldCtx.fill(Path(roundedRect: fillRect, cornerRadius: barH * 0.5), with: .color(palette.accentColor.opacity(0.92)))
            }
        }

        cursorY += Double(eyebrowSize.height) + eyebrowToTitleGap

        let titleRect = CGRect(x: textX, y: cursorY, width: maxTextW, height: drawTitleH)
        worldCtx.drawLayer { textLayer in
            textLayer.clip(to: Path(titleRect))
            textLayer.draw(titleText, in: CGRect(x: textX, y: cursorY, width: maxTextW, height: max(Double(measuredTitleSize.height), drawTitleH)))
        }

        if let artistText {
            cursorY += drawTitleH + titleToArtistGap
            let artistRect = CGRect(x: textX, y: cursorY, width: maxTextW, height: artistLineH)
            worldCtx.drawLayer { artistLayer in
                artistLayer.clip(to: Path(artistRect))
                artistLayer.draw(artistText, in: artistRect)
            }
        }
    }

    private func drawEmptySectionIndicator(
        in worldCtx: inout GraphicsContext,
        metrics: Metrics,
        originY: Double,
        palette: FoliaThemePalette,
        message: String?,
        minVisY: Double,
        maxVisY: Double
    ) {
        let centerY = originY + metrics.emptySectionHeight * 0.45
        guard centerY + 30 >= minVisY && centerY - 30 <= maxVisY else { return }

        let dotSpacing = 12.0
        for idx in 0..<3 {
            let phase = input.reduceMotion ? 0.6 : (sin(input.visualTime * 2.2 - Double(idx) * 0.8) * 0.5 + 0.5)
            let r = 3.2 + phase * 1.4
            let cx = 6.0 + Double(idx) * dotSpacing
            let rect = CGRect(x: cx - r, y: centerY - r, width: r * 2, height: r * 2)
            worldCtx.fill(Path(ellipseIn: rect), with: .color(palette.accentColor.opacity(0.30 + phase * 0.62)))
        }

        if let message, !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let text = worldCtx.resolve(
                Text(verbatim: message)
                    .font(FoliaTypography.font(size: 13, weight: .medium, serif: input.prefersSerif))
                    .foregroundColor(palette.secondaryTextColor.opacity(0.54))
            )
            worldCtx.draw(text, at: CGPoint(x: 48, y: centerY), anchor: .leading)
        }
    }

    private func rowLeftX(for row: VisualRow, in block: ArticleBlock) -> Double {
        switch block.alignment {
        case .leading:
            return block.x - block.width * 0.5
        case .center:
            return block.x - row.width * 0.5
        case .trailing:
            return block.x + block.width * 0.5 - row.width
        }
    }

    private func drawArchivedBlocks(
        in worldCtx: inout GraphicsContext,
        blocks: [ArticleBlock],
        originY: Double,
        palette: FoliaThemePalette,
        marginX: Double,
        minVisY: Double,
        maxVisY: Double
    ) {
        for block in blocks {
            let worldY = originY + block.y
            guard worldY + block.height >= minVisY && worldY - block.height <= maxVisY else { continue }

            let stampY = worldY + (block.rows.first?.yOffset ?? 0)
            let stampText = Text(verbatim: block.indexLabel)
                .font(Font.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(palette.secondaryTextColor.opacity(0.16))
            worldCtx.draw(worldCtx.resolve(stampText), at: CGPoint(x: marginX - 10, y: stampY), anchor: .trailing)

            let font = FoliaTypography.font(
                size: CGFloat(block.fontSize),
                weight: block.isHero ? .heavy : .semibold,
                serif: input.prefersSerif
            )
            for row in block.rows {
                let resolved = worldCtx.resolve(
                    Text(verbatim: row.text)
                        .font(font)
                        .foregroundColor(palette.primaryTextColor.opacity(0.24))
                )
                worldCtx.draw(resolved, at: CGPoint(x: rowLeftX(for: row, in: block), y: worldY + row.yOffset), anchor: .leading)
            }
        }
    }

    private func drawSongBlocks(
        in worldCtx: inout GraphicsContext,
        blocks: [ArticleBlock],
        originY: Double,
        playTime: TimeInterval,
        activeIndex: Int?,
        palette: FoliaThemePalette,
        isOverview: Bool,
        isUpcomingPreview: Bool,
        marginX: Double,
        minVisY: Double,
        maxVisY: Double
    ) {
        for (idx, block) in blocks.enumerated() {
            let worldY = originY + block.y
            guard worldY + block.height >= minVisY && worldY - block.height <= maxVisY else { continue }

            let line = block.line
            let isPast = !isUpcomingPreview && playTime > line.endTime
            let isActive = !isUpcomingPreview && idx == activeIndex && playTime >= line.startTime - 0.15 && playTime <= line.renderEndTime

            let stampY = worldY + (block.rows.first?.yOffset ?? 0)
            let stampOpacity = isActive ? 0.82 : (isUpcomingPreview ? (idx < 3 ? 0.30 : 0.18) : 0.24)
            let stampColor = (isActive ? palette.accentColor : palette.secondaryTextColor).opacity(stampOpacity)
            let stampText = Text(verbatim: block.indexLabel)
                .font(Font.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(stampColor)
            worldCtx.draw(worldCtx.resolve(stampText), at: CGPoint(x: marginX - 10, y: stampY), anchor: .trailing)

            if block.isHero {
                let sepY = worldY - block.height * 0.5 - block.lineHeight * 0.22
                var sep = Path()
                sep.move(to: CGPoint(x: marginX, y: sepY))
                sep.addLine(to: CGPoint(x: marginX + 120, y: sepY))
                worldCtx.stroke(sep, with: .color(palette.accentColor.opacity(isActive ? 0.55 : 0.18)), lineWidth: 1)
            }

            let font = FoliaTypography.font(
                size: CGFloat(block.fontSize),
                weight: block.isHero ? .heavy : .semibold,
                serif: input.prefersSerif
            )

            if isOverview {
                let alpha = line.hasReadableText ? 0.68 : 0.2
                for row in block.rows {
                    let resolved = worldCtx.resolve(Text(verbatim: row.text).font(font).foregroundColor(palette.primaryTextColor.opacity(alpha)))
                    worldCtx.draw(resolved, at: CGPoint(x: rowLeftX(for: row, in: block), y: worldY + row.yOffset), anchor: .leading)
                }
                continue
            }

            if isPast {
                let since = playTime - line.endTime
                let held = max(0.18, 0.58 - min(since / 14.0, 0.40))
                for row in block.rows {
                    let resolved = worldCtx.resolve(Text(verbatim: row.text).font(font).foregroundColor(palette.primaryTextColor.opacity(held)))
                    worldCtx.draw(resolved, at: CGPoint(x: rowLeftX(for: row, in: block), y: worldY + row.yOffset), anchor: .leading)
                }
                continue
            }

            if !isActive {
                let futureAlpha = isUpcomingPreview ? (idx < 3 ? 0.28 : 0.16) : 0.14
                for row in block.rows {
                    let resolved = worldCtx.resolve(Text(verbatim: row.text).font(font).foregroundColor(palette.secondaryTextColor.opacity(futureAlpha)))
                    worldCtx.draw(resolved, at: CGPoint(x: rowLeftX(for: row, in: block), y: worldY + row.yOffset), anchor: .leading)
                }
                continue
            }

            // Active block: render native full-row Text with disjoint clip bands for zero kerning/width jump.
            for row in block.rows {
                drawActiveRow(
                    in: &worldCtx,
                    row: row,
                    block: block,
                    rowY: worldY + row.yOffset,
                    font: font,
                    playTime: playTime,
                    palette: palette
                )
            }
        }
    }

    private func drawActiveRow(
        in worldCtx: inout GraphicsContext,
        row: VisualRow,
        block: ArticleBlock,
        rowY: Double,
        font: Font,
        playTime: TimeInterval,
        palette: FoliaThemePalette
    ) {
        let rowLeft = rowLeftX(for: row, in: block)
        let drawPoint = CGPoint(x: rowLeft, y: rowY)
        let primaryResolved = worldCtx.resolve(Text(verbatim: row.text).font(font).foregroundColor(palette.primaryTextColor))
        let accentResolved = worldCtx.resolve(Text(verbatim: row.text).font(font).foregroundColor(palette.accentColor))
        let dimResolved = worldCtx.resolve(Text(verbatim: row.text).font(font).foregroundColor(palette.secondaryTextColor.opacity(0.16)))

        let units = row.units
        guard !units.isEmpty else {
            let revealed = playTime >= row.startTime - 0.04
            worldCtx.draw(revealed ? primaryResolved : dimResolved, at: drawPoint, anchor: .leading)
            return
        }

        var lastRevealedIdx: Int?
        var printingIndices: [Int] = []
        for idx in units.indices {
            let unit = units[idx]
            let revealed = playTime >= unit.startTime - 0.04
            if revealed {
                lastRevealedIdx = idx
            }
            let isPrinting: Bool
            if unit.isCJK {
                isPrinting = revealed && playTime <= max(unit.endTime + 0.16, unit.startTime + 0.22)
            } else {
                isPrinting = revealed && playTime <= max(unit.endTime + 0.08, unit.startTime + 0.18)
            }
            if isPrinting {
                printingIndices.append(idx)
            }
        }

        guard let lastRevealed = lastRevealedIdx else {
            worldCtx.draw(dimResolved, at: drawPoint, anchor: .leading)
            return
        }

        if printingIndices.isEmpty && lastRevealed == units.count - 1 {
            worldCtx.draw(primaryResolved, at: drawPoint, anchor: .leading)
            return
        }

        let measuredW = Double(primaryResolved.measure(in: CGSize(width: 100_000, height: 1000)).width)
        let xScale = (row.width > 0.5 && measuredW > 0.5) ? (measuredW / row.width) : 1.0
        let drawRowWidth = max(row.width, measuredW)

        func leftBoundaryX(before i: Int) -> Double {
            if i <= 0 { return -12 }
            return 0.5 * (units[i - 1].endX + units[i].startX) * xScale
        }

        func rightBoundaryX(after i: Int) -> Double {
            if i >= units.count - 1 { return drawRowWidth + 12 }
            return 0.5 * (units[i].endX + units[i + 1].startX) * xScale
        }

        let clipTop = rowY - block.lineHeight * 0.65
        let clipHeight = block.lineHeight * 1.30

        func clipBand(from localStartX: Double, to localEndX: Double) -> Path {
            let width = max(localEndX - localStartX, 0)
            return Path(CGRect(x: rowLeft + localStartX, y: clipTop, width: width, height: clipHeight))
        }

        guard let pStart = printingIndices.first, let pEnd = printingIndices.last else {
            let splitX = rightBoundaryX(after: lastRevealed)
            worldCtx.drawLayer { layer in
                layer.clip(to: clipBand(from: -12, to: splitX))
                layer.draw(primaryResolved, at: drawPoint, anchor: .leading)
            }
            worldCtx.drawLayer { layer in
                layer.clip(to: clipBand(from: splitX, to: drawRowWidth + 12))
                layer.draw(dimResolved, at: drawPoint, anchor: .leading)
            }
            return
        }

        let printLeftX = leftBoundaryX(before: pStart)
        let printRightX = rightBoundaryX(after: pEnd)
        let printBand = clipBand(from: printLeftX, to: printRightX)

        if pStart > 0 {
            worldCtx.drawLayer { layer in
                layer.clip(to: clipBand(from: -12, to: printLeftX))
                layer.draw(primaryResolved, at: drawPoint, anchor: .leading)
            }
        }

        if input.glowIntensity > 0.05 {
            worldCtx.drawLayer { glowLayer in
                glowLayer.addFilter(.shadow(
                    color: palette.glowColor.opacity(min(0.85 * input.glowIntensity, 0.92)),
                    radius: CGFloat(block.fontSize * 0.24)
                ))
                glowLayer.drawLayer { inner in
                    inner.clip(to: printBand)
                    inner.draw(accentResolved, at: drawPoint, anchor: .leading)
                }
            }
        }

        worldCtx.drawLayer { layer in
            layer.clip(to: printBand)
            layer.draw(accentResolved, at: drawPoint, anchor: .leading)
        }

        let dotY = rowY + block.fontSize * 0.66
        for pIdx in printingIndices where units[pIdx].isCJK {
            let midX = rowLeft + 0.5 * (units[pIdx].startX + units[pIdx].endX) * xScale
            let dotRect = CGRect(x: midX - 2.2, y: dotY - 2.2, width: 4.4, height: 4.4)
            worldCtx.fill(Path(ellipseIn: dotRect), with: .color(palette.accentColor.opacity(0.85)))
        }
        if !units[pEnd].isCJK {
            let midX = rowLeft + 0.5 * (units[pEnd].startX + units[pEnd].endX) * xScale
            let dotRect = CGRect(x: midX - 2.2, y: dotY - 2.2, width: 4.4, height: 4.4)
            worldCtx.fill(Path(ellipseIn: dotRect), with: .color(palette.accentColor.opacity(0.85)))
        }

        if pEnd < units.count - 1 {
            if lastRevealed > pEnd {
                let revealedRightX = rightBoundaryX(after: lastRevealed)
                worldCtx.drawLayer { layer in
                    layer.clip(to: clipBand(from: printRightX, to: revealedRightX))
                    layer.draw(primaryResolved, at: drawPoint, anchor: .leading)
                }
                if lastRevealed < units.count - 1 {
                    worldCtx.drawLayer { layer in
                        layer.clip(to: clipBand(from: revealedRightX, to: drawRowWidth + 12))
                        layer.draw(dimResolved, at: drawPoint, anchor: .leading)
                    }
                }
            } else {
                worldCtx.drawLayer { layer in
                    layer.clip(to: clipBand(from: printRightX, to: drawRowWidth + 12))
                    layer.draw(dimResolved, at: drawPoint, anchor: .leading)
                }
            }
        }
    }
}
