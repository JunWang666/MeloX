import Foundation

nonisolated enum FoliaNebbiaScene: String, CaseIterable, Identifiable, Sendable {
    case rainyCity
    case aquarium

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rainyCity: L10n.string("ui.folia.settings.nebbia.rainy_city")
        case .aquarium: L10n.string("ui.folia.settings.nebbia.aquarium")
        }
    }
}

nonisolated enum FoliaTuneScene: String, CaseIterable, Identifiable, Sendable {
    case auto
    case flight
    case hills
    case room
    case snow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: L10n.string("ui.folia.settings.tune.scene_auto")
        case .flight: L10n.string("ui.folia.settings.tune.scene_flight")
        case .hills: L10n.string("ui.folia.settings.tune.scene_hills")
        case .room: L10n.string("ui.folia.settings.tune.scene_room")
        case .snow: L10n.string("ui.folia.settings.tune.scene_snow")
        }
    }

    func resolved(seed: UInt64) -> FoliaTuneScene {
        guard self == .auto else { return self }
        let options: [FoliaTuneScene] = [.flight, .hills, .room, .snow]
        return options[Int(seed % UInt64(options.count))]
    }
}

nonisolated enum FoliaMachiScene: String, CaseIterable, Identifiable, Sendable {
    case auto
    case konbini
    case station
    case kowloon

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: L10n.string("ui.folia.settings.machi.scene_auto")
        case .konbini: L10n.string("ui.folia.settings.machi.scene_konbini")
        case .station: L10n.string("ui.folia.settings.machi.scene_station")
        case .kowloon: L10n.string("ui.folia.settings.machi.scene_kowloon")
        }
    }

    func resolved(seed: UInt64) -> FoliaMachiScene {
        guard self == .auto else { return self }
        let options: [FoliaMachiScene] = [.konbini, .station, .kowloon]
        return options[Int(seed % UInt64(options.count))]
    }
}

nonisolated enum FoliaMode: String, CaseIterable, Identifiable, Sendable {
    case luminous
    case fume
    case mindscape
    case partita
    case tilt
    case pendolo
    case claddagh
    case diorama
    case monet
    case cappella
    case still
    case miro
    case sonnet
    case tempera
    case lumiere
    case nebbia
    case metaphor
    case hanabi
    case tune
    case machi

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
        case .monet: L10n.string("ui.folia.mode.monet")
        case .cappella: L10n.string("ui.folia.mode.cappella")
        case .still: L10n.string("ui.folia.mode.still")
        case .miro: L10n.string("ui.folia.mode.miro")
        case .sonnet: L10n.string("ui.folia.mode.sonnet")
        case .tempera: L10n.string("ui.folia.mode.tempera")
        case .lumiere: L10n.string("ui.folia.mode.lumiere")
        case .nebbia: L10n.string("ui.folia.mode.nebbia")
        case .metaphor: L10n.string("ui.folia.mode.metaphor")
        case .hanabi: L10n.string("ui.folia.mode.hanabi")
        case .tune: L10n.string("ui.folia.mode.tune")
        case .machi: L10n.string("ui.folia.mode.machi")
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
        case .monet: "Monet"
        case .cappella: "Cappella"
        case .still: "Still"
        case .miro: "Miro"
        case .sonnet: "Sonnet"
        case .tempera: "Tempera"
        case .lumiere: "Lumiere"
        case .nebbia: "Nebbia"
        case .metaphor: "Metaphor"
        case .hanabi: "Hanabi"
        case .tune: "Tune"
        case .machi: "Machi"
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
        case .monet: L10n.string("ui.folia.mode.monet.detail")
        case .cappella: L10n.string("ui.folia.mode.cappella.detail")
        case .still: L10n.string("ui.folia.mode.still.detail")
        case .miro: L10n.string("ui.folia.mode.miro.detail")
        case .sonnet: L10n.string("ui.folia.mode.sonnet.detail")
        case .tempera: L10n.string("ui.folia.mode.tempera.detail")
        case .lumiere: L10n.string("ui.folia.mode.lumiere.detail")
        case .nebbia: L10n.string("ui.folia.mode.nebbia.detail")
        case .metaphor: L10n.string("ui.folia.mode.metaphor.detail")
        case .hanabi: L10n.string("ui.folia.mode.hanabi.detail")
        case .tune: L10n.string("ui.folia.mode.tune.detail")
        case .machi: L10n.string("ui.folia.mode.machi.detail")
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
        case .monet: "rectangle.split.2x1"
        case .cappella: "bubble.left.and.bubble.right"
        case .still: "text.aligncenter"
        case .miro: "wind"
        case .sonnet: "newspaper"
        case .tempera: "square.on.square.intersection.dashed"
        case .lumiere: "flashlight.on.fill"
        case .nebbia: "cloud.rain"
        case .metaphor: "atom"
        case .hanabi: "fireworks"
        case .tune: "gamecontroller"
        case .machi: "building.2"
        }
    }

    var defaultBackgroundStyle: FoliaBackgroundStyle {
        switch self {
        case .luminous, .partita, .tilt, .claddagh, .cappella, .sonnet:
            .latent
        case .fume, .mindscape:
            .fluidGeometric
        case .pendolo:
            .softArtwork
        case .monet:
            .monet
        case .diorama, .still, .miro, .tempera, .lumiere, .nebbia, .metaphor, .hanabi, .tune, .machi:
            .pureDark
        }
    }

    var usesSharedBackdrop: Bool {
        switch self {
        case .still, .miro, .lumiere, .nebbia, .metaphor, .hanabi, .tune, .machi:
            false
        default:
            true
        }
    }

    var rendersOwnSubtitles: Bool {
        switch self {
        case .pendolo, .monet, .still, .miro:
            true
        default:
            false
        }
    }

    var rendersWithoutLyrics: Bool {
        switch self {
        case .monet, .miro, .lumiere, .nebbia, .metaphor, .hanabi, .tune, .machi:
            true
        default:
            false
        }
    }

    var rendersDuringInterlude: Bool {
        switch self {
        case .fume, .pendolo, .claddagh, .diorama, .still, .cappella, .monet, .miro, .lumiere, .nebbia, .metaphor, .hanabi, .tune, .machi:
            true
        default:
            false
        }
    }

    var supportsContinuousTrackStream: Bool {
        self == .fume
    }

    func next() -> FoliaMode {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self) else { return .luminous }
        return all[(index + 1) % all.count]
    }

    func previous() -> FoliaMode {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self) else { return .luminous }
        return all[(index - 1 + all.count) % all.count]
    }
}
