import Foundation

nonisolated struct FoliaGrapheme: Hashable, Sendable {
    let text: String
    let startTime: TimeInterval
    let endTime: TimeInterval
    let wordIndex: Int
    let isWhitespace: Bool
}

nonisolated struct FoliaWord: Identifiable, Hashable, Sendable {
    let id: String
    let index: Int
    let text: String
    let startTime: TimeInterval
    let endTime: TimeInterval
    let graphemes: [FoliaGrapheme]
    let isCJK: Bool
    let isReadable: Bool

    var duration: TimeInterval {
        max(endTime - startTime, 0.05)
    }

    nonisolated init(
        id: String,
        index: Int,
        text: String,
        startTime: TimeInterval,
        endTime: TimeInterval,
        graphemes: [FoliaGrapheme],
        isCJK: Bool
    ) {
        self.id = id
        self.index = index
        self.text = text
        self.startTime = startTime
        self.endTime = endTime
        self.graphemes = graphemes
        self.isCJK = isCJK
        self.isReadable = text.contains { $0.isLetter || $0.isNumber }
    }
}

nonisolated struct FoliaLine: Identifiable, Hashable, Sendable {
    let id: String
    let index: Int
    let startTime: TimeInterval
    let endTime: TimeInterval
    let renderEndTime: TimeInterval
    let text: String
    let translation: String?
    let romanization: String?
    let words: [FoliaWord]
    let graphemes: [FoliaGrapheme]
    let isSyllableSynced: Bool
    let isChorus: Bool
    let isInterlude: Bool
    let seed: UInt64
    let hasReadableText: Bool
    let wordRevealMode: WordRevealMode
    let wordLookahead: TimeInterval

    var duration: TimeInterval {
        max(endTime - startTime, 0.12)
    }

    var hasTranslation: Bool {
        guard let translation else { return false }
        return translation.contains { $0.isLetter || $0.isNumber }
    }

    var hasRomanization: Bool {
        guard let romanization else { return false }
        return romanization.contains { $0.isLetter || $0.isNumber }
    }

    nonisolated enum WordRevealMode: Sendable {
        case normal
        case fast
        case instant
    }

    nonisolated init(
        id: String,
        index: Int,
        startTime: TimeInterval,
        endTime: TimeInterval,
        renderEndTime: TimeInterval,
        text: String,
        translation: String?,
        romanization: String?,
        words: [FoliaWord],
        graphemes: [FoliaGrapheme],
        isSyllableSynced: Bool,
        isChorus: Bool,
        isInterlude: Bool,
        seed: UInt64
    ) {
        self.id = id
        self.index = index
        self.startTime = startTime
        self.endTime = endTime
        self.renderEndTime = renderEndTime
        self.text = text
        self.translation = translation
        self.romanization = romanization
        self.words = words
        self.graphemes = graphemes
        self.isSyllableSynced = isSyllableSynced
        self.isChorus = isChorus
        self.isInterlude = isInterlude
        self.seed = seed
        self.hasReadableText = text.contains { $0.isLetter || $0.isNumber }

        var nonWhitespaceCount = 0
        for g in graphemes where !g.isWhitespace {
            nonWhitespaceCount += 1
        }
        let dur = max(endTime - startTime, 0.12)
        let avgCharDuration = dur / Double(max(nonWhitespaceCount, 1))
        if avgCharDuration < 0.075 {
            self.wordRevealMode = .instant
            self.wordLookahead = 0.03
        } else if avgCharDuration < 0.145 {
            self.wordRevealMode = .fast
            self.wordLookahead = 0.08
        } else {
            self.wordRevealMode = .normal
            self.wordLookahead = 0.14
        }
    }
}

nonisolated struct FoliaLyricDocument: Equatable, Sendable {
    let songID: Int
    let songTitle: String
    let artistName: String
    let duration: TimeInterval
    let lines: [FoliaLine]
    let seed: UInt64

    var isEmpty: Bool { lines.isEmpty }

    init(
        songID: Int,
        songTitle: String,
        artistName: String,
        lines sourceLines: [LyricLine],
        duration: TimeInterval
    ) {
        self.songID = songID
        self.songTitle = songTitle
        self.artistName = artistName
        self.duration = max(duration, sourceLines.last?.time ?? 0)
        self.seed = FoliaDeterministicRandom.hash("\(songID):\(songTitle):\(artistName)")

        let normalizedCounts = Self.computeNormalizedLineCounts(sourceLines)

        var built: [FoliaLine] = []
        built.reserveCapacity(sourceLines.count)

        for (index, line) in sourceLines.enumerated() {
            let trimmedText = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let nextStart: TimeInterval
            if index + 1 < sourceLines.count {
                nextStart = max(sourceLines[index + 1].time, line.time + 0.12)
            } else if let explicitDuration = line.duration, explicitDuration > 0 {
                nextStart = line.time + explicitDuration
            } else {
                nextStart = max(self.duration, line.time + 3.8)
            }

            let authoredEnd: TimeInterval
            if let lastSyllable = line.syllables.last {
                authoredEnd = max(lastSyllable.endTime, line.time + 0.12)
            } else if let explicitDuration = line.duration, explicitDuration > 0 {
                authoredEnd = max(line.time + explicitDuration, line.time + 0.12)
            } else {
                authoredEnd = min(nextStart, line.time + 5.2)
            }

            let endTime = max(authoredEnd, line.time + 0.12)
            let renderEndTime = max(endTime, min(nextStart, endTime + 1.4))
            let isInterlude = Self.isInterludeText(trimmedText)
            let normalized = Self.normalizeForChorusCheck(trimmedText)
            let isChorus = !isInterlude && normalized.count >= 4 && (normalizedCounts[normalized] ?? 0) >= 2

            let (words, graphemes) = Self.buildWordsAndGraphemes(
                line: line,
                trimmedText: trimmedText,
                lineIndex: index,
                lineStart: line.time,
                lineEnd: endTime
            )

            let lineSeed = FoliaDeterministicRandom.combine(
                self.seed,
                FoliaDeterministicRandom.hash("\(index):\(line.time.bitPattern):\(trimmedText)")
            )

            let trimmedTranslation = line.translation?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedTranslation = (trimmedTranslation?.isEmpty == false) ? trimmedTranslation : nil
            let trimmedRomanization = line.romanization?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedRomanization = (trimmedRomanization?.isEmpty == false) ? trimmedRomanization : nil

            built.append(
                FoliaLine(
                    id: "\(songID)-\(index)-\(line.time.bitPattern)",
                    index: index,
                    startTime: line.time,
                    endTime: endTime,
                    renderEndTime: renderEndTime,
                    text: trimmedText,
                    translation: resolvedTranslation,
                    romanization: resolvedRomanization,
                    words: words,
                    graphemes: graphemes,
                    isSyllableSynced: !line.syllables.isEmpty,
                    isChorus: isChorus,
                    isInterlude: isInterlude,
                    seed: lineSeed
                )
            )
        }

        self.lines = built
    }

    static func empty(songID: Int = 0, songTitle: String = "", artistName: String = "") -> FoliaLyricDocument {
        FoliaLyricDocument(songID: songID, songTitle: songTitle, artistName: artistName, lines: [], duration: 0)
    }

    static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let v = scalar.value
            return (0x4E00...0x9FFF).contains(v)
                || (0x3400...0x4DBF).contains(v)
                || (0x3040...0x30FF).contains(v)
                || (0xAC00...0xD7AF).contains(v)
        }
    }

    static func isInterludeText(_ text: String) -> Bool {
        guard !text.isEmpty else { return true }
        return !text.contains { $0.isLetter || $0.isNumber }
    }

    private static func normalizeForChorusCheck(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func computeNormalizedLineCounts(_ lines: [LyricLine]) -> [String: Int] {
        var counts: [String: Int] = [:]
        for line in lines {
            let key = normalizeForChorusCheck(line.text)
            if key.count >= 4 {
                counts[key, default: 0] += 1
            }
        }
        return counts
    }

    private static func isStickyPunctuation(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 2 else { return false }
        let trailing: Set<Character> = [",", ".", "!", "?", ";", ":", "，", "。", "！", "？", "；", "：", "、", "…", "~", "～", ")", "）", "]", "】", "\"", "”", "'", "’"]
        return trimmed.allSatisfy { trailing.contains($0) }
    }

    private static func isWordJoinChar(_ char: Character?) -> Bool {
        guard let char else { return false }
        return char.isLetter || char.isNumber || char == "'" || char == "’"
    }

    private static func reinsertWhitespaceFromLineText(
        syllables: [LyricSyllable],
        trimmedText: String
    ) -> [LyricSyllable] {
        let textChars = Array(trimmedText)
        var textIdx = 0
        var updated: [LyricSyllable] = []
        updated.reserveCapacity(syllables.count)

        for syllable in syllables {
            for ch in syllable.text where !ch.isWhitespace {
                guard textIdx < textChars.count, textChars[textIdx] == ch else {
                    return syllables
                }
                textIdx += 1
            }

            var trailingSpace = false
            while textIdx < textChars.count, textChars[textIdx].isWhitespace {
                trailingSpace = true
                textIdx += 1
            }

            if trailingSpace && textIdx < textChars.count {
                updated.append(
                    LyricSyllable(
                        text: syllable.text + " ",
                        startTime: syllable.startTime,
                        endTime: syllable.endTime
                    )
                )
            } else {
                updated.append(syllable)
            }
        }

        return textIdx == textChars.count ? updated : syllables
    }

    private static func buildWordsAndGraphemes(
        line: LyricLine,
        trimmedText: String,
        lineIndex: Int,
        lineStart: TimeInterval,
        lineEnd: TimeInterval
    ) -> ([FoliaWord], [FoliaGrapheme]) {
        guard !trimmedText.isEmpty else { return ([], []) }

        typealias RawChunk = (
            text: String,
            start: TimeInterval,
            end: TimeInterval,
            hasPrecedingWhitespace: Bool,
            hasTrailingWhitespace: Bool
        )

        let rawChunks: [RawChunk]

        if !line.syllables.isEmpty {
            let syllablesHaveWhitespace = line.syllables.contains {
                $0.text.contains(where: \.isWhitespace)
            }
            let sourceSyllables = (!syllablesHaveWhitespace && trimmedText.contains(where: \.isWhitespace))
                ? reinsertWhitespaceFromLineText(syllables: line.syllables, trimmedText: trimmedText)
                : line.syllables

            // Merge sticky trailing punctuation and adjacent Latin syllables into natural words.
            var merged: [(text: String, start: TimeInterval, end: TimeInterval)] = []
            for syllable in sourceSyllables {
                let text = syllable.text
                guard !text.isEmpty else { continue }
                let sStart = max(syllable.startTime, lineStart)
                let sEnd = max(syllable.endTime, sStart + 0.04)
                let trimmedPiece = text.trimmingCharacters(in: .whitespacesAndNewlines)

                if isStickyPunctuation(text), !merged.isEmpty, text.first?.isWhitespace != true {
                    let prev = merged.removeLast()
                    merged.append((prev.text + text, prev.start, max(prev.end, sEnd)))
                } else if !merged.isEmpty,
                          !trimmedPiece.isEmpty,
                          text.first?.isWhitespace != true,
                          !trimmedPiece.contains(where: \.isWhitespace),
                          merged[merged.count - 1].text.last?.isWhitespace != true,
                          !containsCJK(text),
                          !containsCJK(merged[merged.count - 1].text),
                          merged[merged.count - 1].text.count < 16 {
                    // Combine Latin syllables (including trailing-space final syllables and contractions) into words.
                    let prev = merged.removeLast()
                    if sStart - prev.end <= 0.16 && isWordJoinChar(prev.text.last) && isWordJoinChar(text.first) {
                        merged.append((prev.text + text, prev.start, max(prev.end, sEnd)))
                    } else {
                        merged.append(prev)
                        merged.append((text, sStart, sEnd))
                    }
                } else {
                    merged.append((text, sStart, sEnd))
                }
            }
            rawChunks = merged.map { chunk in
                (
                    text: chunk.text,
                    start: chunk.start,
                    end: chunk.end,
                    hasPrecedingWhitespace: chunk.text.first?.isWhitespace == true,
                    hasTrailingWhitespace: chunk.text.last?.isWhitespace == true
                )
            }
        } else {
            let tokens = segmentPlainTextWithSpacing(trimmedText)
            let weights = tokens.map { token -> Double in
                let trimmed = token.text.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { return 0.1 }
                return containsCJK(trimmed) ? Double(max(trimmed.count, 1)) * 1.15 : Double(max(trimmed.count, 1)) * 0.62
            }
            let totalWeight = max(weights.reduce(0, +), 0.1)
            let span = max(lineEnd - lineStart, 0.12)
            var cursor = lineStart
            rawChunks = zip(tokens, weights).map { token, weight in
                let chunkDuration = span * (weight / totalWeight)
                let chunk: RawChunk = (
                    text: token.text,
                    start: cursor,
                    end: cursor + max(chunkDuration, 0.03),
                    hasPrecedingWhitespace: token.hasPrecedingWhitespace,
                    hasTrailingWhitespace: false
                )
                cursor += chunkDuration
                return chunk
            }
        }

        var words: [FoliaWord] = []
        var allGraphemes: [FoliaGrapheme] = []
        var pendingSpace: (start: TimeInterval, end: TimeInterval)? = nil
        words.reserveCapacity(rawChunks.count)

        for (wordIndex, chunk) in rawChunks.enumerated() {
            let display = chunk.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if display.isEmpty {
                if !words.isEmpty {
                    if let existing = pendingSpace {
                        pendingSpace = (min(existing.start, chunk.start), max(existing.end, chunk.end))
                    } else {
                        pendingSpace = (chunk.start, max(chunk.end, chunk.start))
                    }
                }
                continue
            }

            if !words.isEmpty && (pendingSpace != nil || chunk.hasPrecedingWhitespace) {
                let prevEnd = words[words.count - 1].endTime
                let rawStart = pendingSpace?.start ?? prevEnd
                let spaceStart = min(rawStart, chunk.start)
                let spaceEnd = max(spaceStart, min(pendingSpace?.end ?? chunk.start, chunk.start))
                allGraphemes.append(
                    FoliaGrapheme(
                        text: " ",
                        startTime: spaceStart,
                        endTime: spaceEnd,
                        wordIndex: words.count,
                        isWhitespace: true
                    )
                )
                pendingSpace = nil
            }

            let chars = Array(display)
            let chunkDuration = max(chunk.end - chunk.start, 0.04)
            let perChar = chunkDuration / Double(max(chars.count, 1))
            var wordGraphemes: [FoliaGrapheme] = []
            wordGraphemes.reserveCapacity(chars.count)

            for (charOffset, char) in chars.enumerated() {
                let gStart = chunk.start + Double(charOffset) * perChar
                let gEnd = gStart + perChar
                let str = String(char)
                let grapheme = FoliaGrapheme(
                    text: str,
                    startTime: gStart,
                    endTime: gEnd,
                    wordIndex: words.count,
                    isWhitespace: char.isWhitespace
                )
                wordGraphemes.append(grapheme)
                allGraphemes.append(grapheme)
            }

            words.append(
                FoliaWord(
                    id: "\(lineIndex)-\(wordIndex)-\(display)",
                    index: words.count,
                    text: display,
                    startTime: chunk.start,
                    endTime: max(chunk.end, chunk.start + 0.04),
                    graphemes: wordGraphemes,
                    isCJK: containsCJK(display)
                )
            )

            if chunk.hasTrailingWhitespace {
                pendingSpace = (start: chunk.end, end: chunk.end)
            }
        }

        return (words, allGraphemes)
    }

    /// Segments plain LRC lines into natural word chunks for Latin or 1-2 char semantic units for CJK.
    static func segmentPlainText(_ text: String) -> [String] {
        segmentPlainTextWithSpacing(text).map(\.text)
    }

    private static func segmentPlainTextWithSpacing(_ text: String) -> [(text: String, hasPrecedingWhitespace: Bool)] {
        let chars = Array(text)
        var result: [(text: String, hasPrecedingWhitespace: Bool)] = []
        var current = ""
        var currentIsCJK = false
        var sawWhitespace = false
        var currentHasPrecedingWhitespace = false

        func beginCurrentIfNeeded() {
            if current.isEmpty {
                currentHasPrecedingWhitespace = sawWhitespace && !result.isEmpty
                sawWhitespace = false
            }
        }

        func flush() {
            let trimmed = current.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty {
                result.append((trimmed, currentHasPrecedingWhitespace))
            }
            current = ""
            currentHasPrecedingWhitespace = false
        }

        for idx in chars.indices {
            let char = chars[idx]
            if char.isWhitespace {
                flush()
                sawWhitespace = true
                continue
            }

            // Opening quotation mark or leading apostrophe (e.g. "what", 'cause) starts a new token.
            let isQuoteOrApostrophe = char == "\"" || char == "'" || char == "’" || char == "“" || char == "‘"
            if isQuoteOrApostrophe && current.isEmpty && (sawWhitespace || result.isEmpty) {
                beginCurrentIfNeeded()
                current.append(char)
                currentIsCJK = false
                continue
            }

            // Intra-word apostrophe (e.g. We've, don't, it's, rock'n'roll) stays inside the word.
            if (char == "'" || char == "’"),
               !current.isEmpty,
               !currentIsCJK,
               idx + 1 < chars.count,
               (chars[idx + 1].isLetter || chars[idx + 1].isNumber) {
                current.append(char)
                continue
            }

            let str = String(char)
            if isStickyPunctuation(str), !result.isEmpty || !current.isEmpty {
                if !current.isEmpty {
                    current.append(char)
                    flush()
                } else if let last = result.popLast() {
                    result.append((last.text + str, last.hasPrecedingWhitespace))
                }
                continue
            }

            let charIsCJK = containsCJK(str)
            if charIsCJK {
                if !current.isEmpty && !currentIsCJK {
                    flush()
                }
                beginCurrentIfNeeded()
                current.append(char)
                currentIsCJK = true
                if current.count >= 2 {
                    flush()
                }
            } else {
                if !current.isEmpty && currentIsCJK {
                    flush()
                }
                beginCurrentIfNeeded()
                current.append(char)
                currentIsCJK = false
            }
        }
        flush()
        return result.isEmpty ? [(text, false)] : result
    }
}

nonisolated struct FoliaRuntimeState: Sendable {
    let activeIndex: Int?
    let activeLine: FoliaLine?
    let recentCompletedLine: FoliaLine?
    let heldLine: FoliaLine?
    let upcomingLines: [FoliaLine]
    let interludeProgress: Double?

    var displayLine: FoliaLine? {
        activeLine ?? recentCompletedLine ?? heldLine
    }

    var isInterlude: Bool {
        activeLine == nil && recentCompletedLine == nil
    }

    static let empty = FoliaRuntimeState(
        activeIndex: nil,
        activeLine: nil,
        recentCompletedLine: nil,
        heldLine: nil,
        upcomingLines: [],
        interludeProgress: nil
    )

    static func resolve(document: FoliaLyricDocument, at time: TimeInterval) -> FoliaRuntimeState {
        let lines = document.lines
        guard !lines.isEmpty else { return .empty }

        // Before the first line starts.
        if time < lines[0].startTime {
            let firstStart = lines[0].startTime
            let interludeProgress = firstStart >= 3.0
                ? FoliaDeterministicRandom.clamped(time / firstStart, to: 0...1)
                : nil
            let upcoming = Array(lines.lazy.filter(\.hasReadableText).prefix(2))
            return FoliaRuntimeState(
                activeIndex: nil,
                activeLine: nil,
                recentCompletedLine: nil,
                heldLine: nil,
                upcomingLines: upcoming,
                interludeProgress: interludeProgress
            )
        }

        // Binary search for last line whose startTime <= time.
        var low = 0
        var high = lines.count - 1
        var candidate = 0
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].startTime <= time {
                candidate = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }

        let current = lines[candidate]
        let isWithinCurrent = time <= current.renderEndTime || (candidate + 1 < lines.count && time < lines[candidate + 1].startTime && (lines[candidate + 1].startTime - current.endTime) < 3.5)

        let nextStartIndex = candidate + 1
        var upcoming: [FoliaLine] = []
        if nextStartIndex < lines.count {
            for idx in nextStartIndex..<lines.count where lines[idx].hasReadableText {
                upcoming.append(lines[idx])
                if upcoming.count == 2 { break }
            }
        }

        if isWithinCurrent {
            return FoliaRuntimeState(
                activeIndex: candidate,
                activeLine: current,
                recentCompletedLine: nil,
                heldLine: nil,
                upcomingLines: upcoming,
                interludeProgress: nil
            )
        }

        // Interlude gap between lines or outro.
        let recent = (time - current.endTime) <= 1.4 && current.hasReadableText ? current : nil
        let held = (0...candidate).reversed().first { lines[$0].hasReadableText }.map { lines[$0] }
        var interludeProgress: Double?
        if nextStartIndex < lines.count {
            let gap = lines[nextStartIndex].startTime - current.endTime
            if gap >= 3.0 {
                interludeProgress = FoliaDeterministicRandom.clamped((time - current.endTime) / gap, to: 0...1)
            }
        }

        return FoliaRuntimeState(
            activeIndex: candidate,
            activeLine: nil,
            recentCompletedLine: recent,
            heldLine: held,
            upcomingLines: upcoming,
            interludeProgress: interludeProgress
        )
    }
}

nonisolated struct FoliaAudioEnergy: Equatable, Sendable {
    let power: Double
    let bass: Double
    let mid: Double
    let high: Double
    let beatPulse: Double

    static let zero = FoliaAudioEnergy(power: 0, bass: 0, mid: 0, high: 0, beatPulse: 0)

    static func sample(
        playbackTime: TimeInterval,
        isPlaying: Bool,
        spectrumLow: Float,
        spectrumMid: Float,
        spectrumHigh: Float,
        spectrumOverall: Float,
        beatPulse: Double,
        activeLine: FoliaLine?
    ) -> FoliaAudioEnergy {
        guard isPlaying else { return .zero }

        let clampedBeat = FoliaDeterministicRandom.clamped(beatPulse, to: 0...1)
        let hasSpectrum = spectrumOverall > 0.001 || spectrumLow > 0.001 || spectrumMid > 0.001 || spectrumHigh > 0.001

        if hasSpectrum {
            let bass = FoliaDeterministicRandom.clamped(Double(spectrumLow) * 1.15 + clampedBeat * 0.35, to: 0...1)
            let mid = FoliaDeterministicRandom.clamped(Double(spectrumMid) * 1.1, to: 0...1)
            let high = FoliaDeterministicRandom.clamped(Double(spectrumHigh) * 1.2, to: 0...1)
            let power = FoliaDeterministicRandom.clamped(Double(spectrumOverall) * 1.1 + clampedBeat * 0.28, to: 0...1)
            return FoliaAudioEnergy(power: power, bass: bass, mid: mid, high: high, beatPulse: clampedBeat)
        }

        // Synthesize a gentle, musical cadence wave on macOS (or when spectrum isn't active).
        let chorusBoost = (activeLine?.isChorus == true) ? 0.16 : 0.0
        let t = max(playbackTime, 0)
        let slowBreath = (sin(t * 1.35) * 0.5 + 0.5) * 0.22
        let midGroove = (sin(t * 3.1 + 0.7) * 0.5 + 0.5) * 0.18
        let hiShimmer = (sin(t * 6.4 + 1.9) * 0.5 + 0.5) * 0.14
        let bass = FoliaDeterministicRandom.clamped(slowBreath + clampedBeat * 0.65 + chorusBoost, to: 0...1)
        let mid = FoliaDeterministicRandom.clamped(midGroove + clampedBeat * 0.38 + chorusBoost * 0.7, to: 0...1)
        let high = FoliaDeterministicRandom.clamped(hiShimmer + clampedBeat * 0.25 + chorusBoost * 0.4, to: 0...1)
        let power = FoliaDeterministicRandom.clamped(bass * 0.45 + mid * 0.35 + high * 0.20, to: 0...1)
        return FoliaAudioEnergy(power: power, bass: bass, mid: mid, high: high, beatPulse: clampedBeat)
    }
}
