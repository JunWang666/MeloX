import Foundation

nonisolated struct KaraokeVocalConfiguration: Equatable, Hashable, Sendable {
    static let defaultActiveVocalLevel: Float = 0.15

    var isEnabled: Bool = false
    var vocalLevel: Float = defaultActiveVocalLevel

    var clampedVocalLevel: Float {
        min(max(vocalLevel, 0), 1)
    }
}

nonisolated enum KaraokeVocalStatus: Equatable, Hashable, Sendable {
    case idle
    case preparing(progress: Double?)
    case active
    case unavailable

    var isPreparing: Bool {
        if case .preparing = self { return true }
        return false
    }

    var preparationProgress: Double? {
        if case .preparing(let progress) = self { return progress }
        return nil
    }
}

nonisolated struct KaraokeAudioSource: Equatable, Sendable {
    let url: URL
    let headers: [String: String]
    let formatHint: String?
    let cacheKey: String
    let folderAccess: LocalMusicFolderAccess?

    init(
        url: URL,
        headers: [String: String] = [:],
        formatHint: String? = nil,
        cacheKey: String,
        folderAccess: LocalMusicFolderAccess? = nil
    ) {
        self.url = url
        self.headers = headers
        self.formatHint = formatHint
        self.cacheKey = cacheKey
        self.folderAccess = folderAccess
    }

    static func cacheKey(
        songID: Int?,
        url: URL,
        format: String?,
        bitrate: Int?,
        qualityRawValue: String?
    ) -> String {
        if let songID {
            return "song:\(songID)|fmt:\(format ?? "")|br:\(bitrate ?? 0)|q:\(qualityRawValue ?? "")"
        }
        return url.absoluteString
    }
}
