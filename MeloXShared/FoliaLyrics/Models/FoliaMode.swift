import Foundation

nonisolated enum FoliaMode: String, CaseIterable, Identifiable, Sendable {
    case luminous
    case fume
    case mindscape
    case partita
    case tilt
    case pendolo
    case claddagh
    case diorama

    var id: String { rawValue }

    var title: String {
        switch self {
        case .luminous: L10n.string("ui.folia.mode.luminous")
        case .fume: L10n.string("ui.folia.mode.fume")
        case .mindscape: L10n.string("ui.folia.mode.mindscape")
        case .partita: L10n.string("ui.folia.mode.partita")
        case .tilt: L10n.string("ui.folia.mode.tilt")
        case .pendolo: L10n.string("ui.folia.mode.pendolo")
        case .claddagh: L10n.string("ui.folia.mode.claddagh")
        case .diorama: L10n.string("ui.folia.mode.diorama")
        }
    }

    var englishName: String {
        switch self {
        case .luminous: "Luminous"
        case .fume: "Fume"
        case .mindscape: "Mindscape"
        case .partita: "Partita"
        case .tilt: "Tilt"
        case .pendolo: "Pendolo"
        case .claddagh: "Claddagh"
        case .diorama: "Diorama"
        }
    }

    var description: String {
        switch self {
        case .luminous: L10n.string("ui.folia.mode.luminous.detail")
        case .fume: L10n.string("ui.folia.mode.fume.detail")
        case .mindscape: L10n.string("ui.folia.mode.mindscape.detail")
        case .partita: L10n.string("ui.folia.mode.partita.detail")
        case .tilt: L10n.string("ui.folia.mode.tilt.detail")
        case .pendolo: L10n.string("ui.folia.mode.pendolo.detail")
        case .claddagh: L10n.string("ui.folia.mode.claddagh.detail")
        case .diorama: L10n.string("ui.folia.mode.diorama.detail")
        }
    }

    var systemImage: String {
        switch self {
        case .luminous: "sparkles"
        case .fume: "doc.richtext"
        case .mindscape: "sun.max"
        case .partita: "text.alignright"
        case .tilt: "italic"
        case .pendolo: "clock"
        case .claddagh: "circle.dotted"
        case .diorama: "cube.transparent"
        }
    }

    var defaultBackgroundStyle: FoliaBackgroundStyle {
        switch self {
        case .luminous, .partita, .tilt, .claddagh:
            .latent
        case .fume, .mindscape:
            .fluidGeometric
        case .pendolo:
            .softArtwork
        case .diorama:
            .pureDark
        }
    }
}
