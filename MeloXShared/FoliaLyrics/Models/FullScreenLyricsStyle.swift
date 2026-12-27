import Foundation

enum FullScreenLyricsStyle: String, CaseIterable, Identifiable {
    case skyline
    case folia

    var id: String { rawValue }

    var title: String {
        switch self {
        case .skyline: L10n.string("ui.fullscreen_lyrics.style.skyline")
        case .folia: L10n.string("ui.fullscreen_lyrics.style.folia")
        }
    }

    var systemImage: String {
        switch self {
        case .skyline: "rectangle.landscape.rotate"
        case .folia: "sparkles.rectangle.stack"
        }
    }

    var description: String {
        switch self {
        case .skyline: L10n.string("ui.fullscreen_lyrics.style.skyline.detail")
        case .folia: L10n.string("ui.fullscreen_lyrics.style.folia.detail")
        }
    }

    func toggled() -> FullScreenLyricsStyle {
        self == .skyline ? .folia : .skyline
    }
}
