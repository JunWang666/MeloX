import SwiftUI

/// 静止 (Still): Ultra-serene low-power lyric display showing previous, current, and next line
/// over a calm radial vignette backdrop with zero distracting particles.
struct FoliaStillVisualizer: View {
    let input: FoliaVisualizerInput

    var body: some View {
        let activeIdx = input.runtime.activeIndex ?? input.runtime.recentCompletedLine?.index ?? 0
        let scale = CGFloat(input.fontScale)
        let currentSize = 38 * scale
        let sideSize = 26 * scale
        let subCurrentSize = 21 * scale
        let subSideSize = 17 * scale

        ZStack {
            input.palette.backgroundColor

            RadialGradient(
                colors: [
                    .clear,
                    Color.black.opacity(0.65),
                ],
                center: .center,
                startRadius: 80,
                endRadius: 900
            )
            .ignoresSafeArea()

            VStack(spacing: 30) {
                ForEach(-1...1, id: \.self) { offset in
                    let idx = activeIdx + offset
                    let isCurrent = offset == 0
                    if idx >= 0 && idx < input.document.lines.count {
                        let line = input.document.lines[idx]
                        VStack(spacing: isCurrent ? 10 : 6) {
                            if !line.text.isEmpty {
                                Text(verbatim: line.text)
                                    .font(FoliaTypography.font(size: isCurrent ? currentSize : sideSize, weight: isCurrent ? .bold : .semibold, serif: input.prefersSerif))
                                    .foregroundStyle(input.palette.primaryTextColor.opacity(isCurrent ? 1.0 : 0.30))
                                    .multilineTextAlignment(.center)
                                    .lineLimit(isCurrent ? 3 : 2)
                                    .shadow(color: .black.opacity(0.32), radius: isCurrent ? 10 : 4, y: 3)
                            }
                            if let trans = line.translation ?? line.romanization, !trans.isEmpty {
                                Text(verbatim: trans)
                                    .font(FoliaTypography.font(size: isCurrent ? subCurrentSize : subSideSize, weight: isCurrent ? .medium : .regular, serif: input.prefersSerif))
                                    .foregroundStyle(input.palette.secondaryTextColor.opacity(isCurrent ? 0.78 : 0.26))
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                            }
                        }
                        .frame(maxWidth: 820)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            input.onSeek(line.startTime)
                        }
                    } else {
                        Color.clear.frame(height: 64)
                    }
                }
            }
            .padding(.horizontal, 40)
            .padding(.bottom, 48)
            .animation(input.reduceMotion ? nil : .easeInOut(duration: 0.36), value: activeIdx)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
