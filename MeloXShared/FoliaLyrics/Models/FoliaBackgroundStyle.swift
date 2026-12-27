import Foundation

nonisolated enum FoliaNomandEffect: String, CaseIterable, Identifiable, Sendable {
    case flutedGlass
    case halftoneDots
    case dithering
    case lensDistortion

    var id: String { rawValue }

    var title: String {
        switch self {
        case .flutedGlass: L10n.string("ui.folia.settings.nomand.fluted_glass")
        case .halftoneDots: L10n.string("ui.folia.settings.nomand.halftone_dots")
        case .dithering: L10n.string("ui.folia.settings.nomand.dithering")
        case .lensDistortion: L10n.string("ui.folia.settings.nomand.lens_distortion")
        }
    }

    var shaderIndex: Float {
        switch self {
        case .flutedGlass: 0
        case .halftoneDots: 1
        case .dithering: 2
        case .lensDistortion: 3
        }
    }
}

nonisolated enum FoliaBackgroundStyle: String, CaseIterable, Identifiable, Sendable {
    case latent
    case fluidGeometric
    case softArtwork
    case pureDark
    case monet
    case nomand
    case sora

    var id: String { rawValue }

    var title: String {
        switch self {
        case .latent: L10n.string("ui.folia.background.latent")
        case .fluidGeometric: L10n.string("ui.folia.background.fluid_geometric")
        case .softArtwork: L10n.string("ui.folia.background.soft_artwork")
        case .pureDark: L10n.string("ui.folia.background.pure_dark")
        case .monet: L10n.string("ui.folia.background.monet")
        case .nomand: L10n.string("ui.folia.background.nomand")
        case .sora: L10n.string("ui.folia.background.sora")
        }
    }

    var description: String {
        switch self {
        case .latent: L10n.string("ui.folia.background.latent.detail")
        case .fluidGeometric: L10n.string("ui.folia.background.fluid_geometric.detail")
        case .softArtwork: L10n.string("ui.folia.background.soft_artwork.detail")
        case .pureDark: L10n.string("ui.folia.background.pure_dark.detail")
        case .monet: L10n.string("ui.folia.background.monet.detail")
        case .nomand: L10n.string("ui.folia.background.nomand.detail")
        case .sora: L10n.string("ui.folia.background.sora.detail")
        }
    }

    var systemImage: String {
        switch self {
        case .latent: "water.waves"
        case .fluidGeometric: "circle.hexagongrid"
        case .softArtwork: "photo.artframe"
        case .pureDark: "moon.stars"
        case .monet: "paintpalette"
        case .nomand: "square.grid.3x3.topleft.filled"
        case .sora: "sparkle"
        }
    }

    func next() -> FoliaBackgroundStyle {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self) else { return .latent }
        return all[(index + 1) % all.count]
    }
}
