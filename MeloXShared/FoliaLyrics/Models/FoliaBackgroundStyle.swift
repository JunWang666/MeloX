import Foundation

nonisolated enum FoliaBackgroundStyle: String, CaseIterable, Identifiable, Sendable {
    case latent
    case fluidGeometric
    case softArtwork
    case pureDark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .latent: L10n.string("ui.folia.background.latent")
        case .fluidGeometric: L10n.string("ui.folia.background.fluid_geometric")
        case .softArtwork: L10n.string("ui.folia.background.soft_artwork")
        case .pureDark: L10n.string("ui.folia.background.pure_dark")
        }
    }

    var description: String {
        switch self {
        case .latent: L10n.string("ui.folia.background.latent.detail")
        case .fluidGeometric: L10n.string("ui.folia.background.fluid_geometric.detail")
        case .softArtwork: L10n.string("ui.folia.background.soft_artwork.detail")
        case .pureDark: L10n.string("ui.folia.background.pure_dark.detail")
        }
    }

    var systemImage: String {
        switch self {
        case .latent: "water.waves"
        case .fluidGeometric: "circle.hexagongrid"
        case .softArtwork: "photo.artframe"
        case .pureDark: "moon.stars"
        }
    }

    func next() -> FoliaBackgroundStyle {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self) else { return .latent }
        return all[(index + 1) % all.count]
    }
}
