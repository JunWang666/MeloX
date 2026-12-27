import Foundation

nonisolated enum FoliaAnimationIntensity: String, CaseIterable, Identifiable, Sendable {
    case calm
    case normal
    case chaotic

    var id: String { rawValue }

    var title: String {
        switch self {
        case .calm: L10n.string("ui.folia.intensity.calm")
        case .normal: L10n.string("ui.folia.intensity.normal")
        case .chaotic: L10n.string("ui.folia.intensity.chaotic")
        }
    }

    var spreadScale: Double {
        switch self {
        case .calm: 0.25
        case .normal: 1.0
        case .chaotic: 1.65
        }
    }

    var rotationScale: Double {
        switch self {
        case .calm: 0.15
        case .normal: 1.0
        case .chaotic: 1.85
        }
    }

    var cameraExcursionScale: Double {
        switch self {
        case .calm: 0.6
        case .normal: 1.0
        case .chaotic: 1.35
        }
    }

    var floatDistance: Double {
        switch self {
        case .calm: 8
        case .normal: 13
        case .chaotic: 19
        }
    }

    var floatPeriod: Double {
        switch self {
        case .calm: 8.5
        case .normal: 7.0
        case .chaotic: 5.5
        }
    }
}
