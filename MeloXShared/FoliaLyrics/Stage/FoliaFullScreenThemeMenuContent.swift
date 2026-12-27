import SwiftUI

private enum FullScreenLyricsTheme: Hashable {
    case skyline
    case folia(FoliaMode)
}

struct FoliaFullScreenThemeMenuContent: View {
    let isSkylineSelected: Bool
    let supportsSkyline: Bool
    let selectedFoliaMode: FoliaMode
    let selectedBackgroundStyle: FoliaBackgroundStyle
    let onSelectSkyline: (() -> Void)?
    let onSelectFoliaMode: (FoliaMode) -> Void
    let onSelectBackground: (FoliaBackgroundStyle) -> Void

    private var themeSelection: Binding<FullScreenLyricsTheme> {
        Binding(
            get: {
                if supportsSkyline && isSkylineSelected {
                    return .skyline
                }
                return .folia(selectedFoliaMode)
            },
            set: { newTheme in
                switch newTheme {
                case .skyline:
                    onSelectSkyline?()
                case .folia(let mode):
                    onSelectFoliaMode(mode)
                }
            }
        )
    }

    var body: some View {
        Picker("ui.fullscreen_lyrics.switch_theme", selection: themeSelection) {
            if supportsSkyline, onSelectSkyline != nil {
                Label(
                    FullScreenLyricsStyle.skyline.title,
                    systemImage: FullScreenLyricsStyle.skyline.systemImage
                )
                .tag(FullScreenLyricsTheme.skyline)
            }

            ForEach(FoliaMode.allCases) { mode in
                Label(
                    "\(mode.title) · \(mode.englishName)",
                    systemImage: mode.systemImage
                )
                .tag(FullScreenLyricsTheme.folia(mode))
            }
        }
        .pickerStyle(.inline)

        if !isSkylineSelected {
            Divider()

            Menu {
                Picker(
                    "ui.folia.settings.background",
                    selection: Binding(
                        get: { selectedBackgroundStyle },
                        set: { onSelectBackground($0) }
                    )
                ) {
                    ForEach(FoliaBackgroundStyle.allCases) { bg in
                        Label(bg.title, systemImage: bg.systemImage)
                            .tag(bg)
                    }
                }
            } label: {
                Label(
                    "ui.folia.settings.background",
                    systemImage: selectedBackgroundStyle.systemImage
                )
            }
        }
    }
}
