import SwiftUI

/// 群唱 (Cappella): Group-chat lyric bubbles with alternating speakers, pastel avatars,
/// progressive grapheme typing reveal, reaction stickers, and timestamps.
struct FoliaCappellaVisualizer: View {
    let input: FoliaVisualizerInput

    @State private var cache = ConversationCache()

    private enum MessageKind {
        case title(String)
        case lyric(FoliaLine)
        case emoji(String, TimeInterval)
    }

    private struct ChatMessage {
        let id: Int
        let kind: MessageKind
        let isRight: Bool
        let avatarIndex: Int
        let startTime: TimeInterval
        let endTime: TimeInterval
    }

    private struct CacheKey: Equatable {
        let songID: Int
        let lineCount: Int
        let showEmo: Bool
    }

    private final class ConversationCache {
        var key: CacheKey?
        var messages: [ChatMessage] = []
    }

    private var avatarColors: [SIMD3<Double>] {
        [
            SIMD3(0.95, 0.58, 0.65),
            SIMD3(0.56, 0.78, 0.98),
            SIMD3(0.62, 0.88, 0.72),
            SIMD3(0.96, 0.78, 0.52),
            SIMD3(0.76, 0.64, 0.98),
            SIMD3(0.54, 0.88, 0.88),
        ]
    }

    private var avatarGlyphs: [String] { ["♪", "♫", "✦", "◌", "◈", "✧"] }
    private var emojiPool: [String] { ["✨", "🎵", "💫", "🌙", "🫧", "🌸", "⭐️", "🎶"] }

    var body: some View {
        Canvas { context, size in
            guard size.width > 10, size.height > 10 else { return }
            let key = CacheKey(
                songID: input.document.songID,
                lineCount: input.document.lines.count,
                showEmo: input.cappellaShowsEmoMessages
            )
            if cache.key != key {
                cache.key = key
                cache.messages = buildMessages()
            }
            guard !cache.messages.isEmpty else { return }

            let playTime = input.playbackTime
            let visibleLimit = max(5, min(9, Int(size.height / 92)))
            var currentIdx = 0
            for (i, m) in cache.messages.enumerated() where m.startTime <= playTime + 0.08 {
                currentIdx = i
            }

            let startIdx = max(0, currentIdx - visibleLimit + 1)
            let window = Array(cache.messages[startIdx...currentIdx])

            let maxPanelW = min(size.width - 36, 760)
            let originX = (size.width - maxPanelW) * 0.5
            let fontScale = CGFloat(input.fontScale)
            let baseFontSize = min(max(size.width * 0.022, 16), 24) * fontScale
            let avatarSize: CGFloat = min(max(baseFontSize * 1.9, 34), 46)
            let bubblePadX: CGFloat = 16
            let bubblePadY: CGFloat = 11
            let maxBubbleTextW = maxPanelW * 0.68 - bubblePadX * 2 - avatarSize

            // First pass: measure visible heights to anchor bottom comfortably above subtitles.
            struct MeasuredRow {
                let msg: ChatMessage
                let displayText: String
                let lines: [String]
                let bubbleW: CGFloat
                let bubbleH: CGFloat
                let rowH: CGFloat
                let fontSize: CGFloat
                let isActive: Bool
                let isPassed: Bool
                let alpha: Double
                let progress: Double
            }

            var measured: [MeasuredRow] = []
            measured.reserveCapacity(window.count)

            for (offset, msg) in window.enumerated() {
                let isLatest = (startIdx + offset) == currentIdx
                let isActive = isLatest && playTime <= max(msg.endTime + 0.6, msg.startTime + 0.5)
                let isPassed = !isActive && playTime > msg.startTime
                let elapsed = max(0, playTime - msg.startTime)
                let ageFade: Double = isActive ? 1.0 : max(0.30, 0.86 - Double(window.count - 1 - offset) * 0.12)
                let enterAlpha = isLatest ? min(1.0, elapsed * 5.5) : 1.0
                let alpha = ageFade * enterAlpha

                switch msg.kind {
                case .title(let title):
                    let fs = baseFontSize * 0.90
                    let wrapped = wrapText(title, fontSize: fs, maxWidth: maxBubbleTextW)
                    let textW = wrapped.map { FoliaTextMetrics.estimatedWidth(of: $0, fontSize: fs) }.max() ?? fs
                    let bw = textW + bubblePadX * 2
                    let bh = CGFloat(wrapped.count) * fs * 1.38 + bubblePadY * 2
                    measured.append(MeasuredRow(msg: msg, displayText: title, lines: wrapped, bubbleW: bw, bubbleH: bh, rowH: max(bh, avatarSize), fontSize: fs, isActive: isActive, isPassed: isPassed, alpha: alpha, progress: 1.0))

                case .emoji(let emo, _):
                    let sizePx = isActive ? baseFontSize * 2.35 : baseFontSize * 1.85
                    measured.append(MeasuredRow(msg: msg, displayText: emo, lines: [emo], bubbleW: sizePx + 8, bubbleH: sizePx + 8, rowH: max(sizePx + 10, avatarSize), fontSize: sizePx, isActive: isActive, isPassed: isPassed, alpha: alpha, progress: 1.0))

                case .lyric(let line):
                    let fs = isActive ? baseFontSize * 1.12 : baseFontSize * 0.94
                    let visibleText: String
                    let progress: Double
                    if isActive && !line.graphemes.isEmpty {
                        var buf = ""
                        var count = 0
                        for g in line.graphemes {
                            if playTime >= g.startTime - 0.05 {
                                buf += g.text
                                count += 1
                            }
                        }
                        visibleText = buf.isEmpty ? String(line.text.prefix(1)) : buf
                        progress = Double(count) / Double(max(line.graphemes.count, 1))
                    } else {
                        visibleText = line.text
                        progress = 1.0
                    }

                    let wrapped = wrapText(visibleText, fontSize: fs, maxWidth: maxBubbleTextW)
                    let textW = wrapped.map { FoliaTextMetrics.estimatedWidth(of: $0, fontSize: fs) }.max() ?? fs * 1.5
                    let bw = min(maxBubbleTextW + bubblePadX * 2, max(fs * 2.2, textW + bubblePadX * 2))
                    let bh = CGFloat(wrapped.count) * fs * 1.40 + bubblePadY * 2
                    measured.append(MeasuredRow(msg: msg, displayText: visibleText, lines: wrapped, bubbleW: bw, bubbleH: bh, rowH: max(bh, avatarSize), fontSize: fs, isActive: isActive, isPassed: isPassed, alpha: alpha, progress: progress))
                }
            }

            let spacing: CGFloat = 15
            let totalH = measured.reduce(CGFloat(0)) { $0 + $1.rowH } + spacing * CGFloat(max(measured.count - 1, 0))
            let bottomAnchor = size.height - 134
            let topClamp: CGFloat = 86
            var cursorY = max(topClamp, bottomAnchor - totalH)

            let accent = input.palette.accentColor
            let primary = input.palette.primaryTextColor

            for row in measured {
                let isRight = row.msg.isRight
                let slideIn = row.isActive && !input.reduceMotion ? CGFloat(max(0, 1.0 - (playTime - row.msg.startTime) * 4.8)) * 18 : 0
                let rowY = cursorY + slideIn

                var rowCtx = context
                rowCtx.opacity = row.alpha

                // Avatar circle
                let avX = isRight ? (originX + maxPanelW - avatarSize) : originX
                let avY = rowY + row.rowH - avatarSize
                let avRect = CGRect(x: avX, y: avY, width: avatarSize, height: avatarSize)
                let avRGB = avatarColors[row.msg.avatarIndex % avatarColors.count]
                let blendedAv = FoliaTypography.mixRGB(avRGB, input.palette.accent, t: 0.25)
                rowCtx.fill(Path(ellipseIn: avRect), with: .color(Color(foliaRGB: blendedAv, opacity: 0.90)))
                rowCtx.stroke(Path(ellipseIn: avRect), with: .color(.white.opacity(0.24)), lineWidth: 1.0)
                let glyph = avatarGlyphs[row.msg.avatarIndex % avatarGlyphs.count]
                let resolvedAv = rowCtx.resolve(Text(verbatim: glyph).font(.system(size: avatarSize * 0.44, weight: .bold)).foregroundColor(.white))
                rowCtx.draw(resolvedAv, at: CGPoint(x: avRect.midX, y: avRect.midY), anchor: .center)

                // Bubble or Emoji
                let gap: CGFloat = 10
                let bx = isRight ? (avX - gap - row.bubbleW) : (avX + avatarSize + gap)
                let by = rowY + row.rowH - row.bubbleH
                let bubbleRect = CGRect(x: bx, y: by, width: row.bubbleW, height: row.bubbleH)

                if case .emoji(let emo, _) = row.msg.kind {
                    let wiggle = input.reduceMotion ? 0 : sin(input.visualTime * 3.0 + Double(row.msg.id)) * 2.4
                    var eCtx = rowCtx
                    eCtx.translateBy(x: bubbleRect.midX, y: bubbleRect.midY)
                    eCtx.rotate(by: .degrees(wiggle))
                    let resolvedEmo = eCtx.resolve(Text(verbatim: emo).font(.system(size: row.fontSize)))
                    eCtx.draw(resolvedEmo, at: .zero, anchor: .center)
                } else {
                    let bubbleShape = bubblePath(in: bubbleRect, isRight: isRight, radius: 18)
                    let fillColor: Color = row.isActive
                        ? (isRight ? accent.opacity(0.28) : Color.white.opacity(0.16))
                        : Color.white.opacity(0.085)
                    rowCtx.fill(bubbleShape, with: .color(fillColor))

                    if row.isActive {
                        rowCtx.stroke(
                            bubbleShape,
                            with: .color(accent.opacity(0.58 + input.audio.beatPulse * 0.25)),
                            lineWidth: 1.25
                        )
                    } else {
                        rowCtx.stroke(bubbleShape, with: .color(.white.opacity(0.12)), lineWidth: 0.75)
                    }

                    let font = FoliaTypography.font(
                        size: row.fontSize,
                        weight: row.isActive ? .semibold : .medium,
                        serif: input.prefersSerif
                    )
                    let textStartX = bubbleRect.minX + bubblePadX
                    var ty = bubbleRect.minY + bubblePadY + row.fontSize * 0.70
                    for lineStr in row.lines {
                        let resolved = rowCtx.resolve(Text(verbatim: lineStr).font(font).foregroundColor(primary))
                        rowCtx.draw(resolved, at: CGPoint(x: textStartX, y: ty), anchor: .leading)
                        ty += row.fontSize * 1.40
                    }
                }

                // Timestamp after completion
                if row.isPassed || (row.progress >= 0.99 && playTime >= row.msg.endTime - 0.1) {
                    let stamp = formatTime(row.msg.startTime)
                    let resolvedStamp = rowCtx.resolve(
                        Text(verbatim: stamp)
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundColor(.white.opacity(0.42))
                    )
                    let sx = isRight ? (bubbleRect.minX - 8) : (bubbleRect.maxX + 8)
                    rowCtx.draw(resolvedStamp, at: CGPoint(x: sx, y: bubbleRect.maxY - 6), anchor: isRight ? .bottomTrailing : .bottomLeading)
                }

                cursorY += row.rowH + spacing
            }
        }
    }

    private func buildMessages() -> [ChatMessage] {
        var result: [ChatMessage] = []
        let seed = input.document.seed
        var idCounter = 0

        if !input.document.songTitle.isEmpty {
            let label = input.document.artistName.isEmpty
                ? input.document.songTitle
                : "\(input.document.songTitle) — \(input.document.artistName)"
            result.append(ChatMessage(id: idCounter, kind: .title(label), isRight: false, avatarIndex: 0, startTime: 0, endTime: 0.4))
            idCounter += 1
        }

        var lastSide = false
        var streak = 0
        for (idx, line) in input.document.lines.enumerated() where !line.isInterlude && !line.text.isEmpty {
            let s = FoliaDeterministicRandom.combine(seed, UInt64(idx &* 2654435761))
            let switchSide = streak >= 2 || FoliaDeterministicRandom.unit(s ^ 0x11) > 0.46
            if switchSide {
                lastSide.toggle()
                streak = 1
            } else {
                streak += 1
            }
            let avIdx = lastSide ? (Int(FoliaDeterministicRandom.unit(s ^ 0x22) * 3) + 3) : Int(FoliaDeterministicRandom.unit(s ^ 0x22) * 3)
            result.append(ChatMessage(id: idCounter, kind: .lyric(line), isRight: lastSide, avatarIndex: avIdx, startTime: line.startTime, endTime: line.endTime))
            idCounter += 1

            if input.cappellaShowsEmoMessages && (line.isChorus || idx % 5 == 4) {
                let emo = emojiPool[Int(FoliaDeterministicRandom.unit(s ^ 0x33) * Double(emojiPool.count)) % emojiPool.count]
                let emoTime = line.endTime + 0.08
                let nextStart = idx + 1 < input.document.lines.count ? input.document.lines[idx + 1].startTime : emoTime + 2.0
                if nextStart - emoTime > 0.45 {
                    result.append(ChatMessage(id: idCounter, kind: .emoji(emo, emoTime), isRight: !lastSide, avatarIndex: (avIdx + 1) % 6, startTime: emoTime, endTime: emoTime + 0.5))
                    idCounter += 1
                }
            }
        }
        return result
    }

    private func wrapText(_ text: String, fontSize: CGFloat, maxWidth: CGFloat) -> [String] {
        guard !text.isEmpty else { return [""] }
        let fullW = FoliaTextMetrics.estimatedWidth(of: text, fontSize: fontSize)
        if fullW <= maxWidth { return [text] }
        var lines: [String] = []
        var current = ""
        for ch in text {
            let candidate = current + String(ch)
            if !current.isEmpty && FoliaTextMetrics.estimatedWidth(of: candidate, fontSize: fontSize) > maxWidth {
                lines.append(current)
                current = String(ch)
            } else {
                current = candidate
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }

    private func bubblePath(in rect: CGRect, isRight: Bool, radius: CGFloat) -> Path {
        let r = min(radius, min(rect.width, rect.height) * 0.45)
        let tail: CGFloat = 5
        let tl = r
        let tr = r
        let br = isRight ? tail : r
        let bl = isRight ? r : tail
        return Path { p in
            p.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
            p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY + tr), radius: tr)
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
            p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX - br, y: rect.maxY), radius: br)
            p.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
            p.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY - bl), radius: bl)
            p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
            p.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.minX + tl, y: rect.minY), radius: tl)
            p.closeSubpath()
        }
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
