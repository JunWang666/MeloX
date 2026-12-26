import Foundation

enum HeartModeTrackOrigin: String, Codable, Hashable {
    case liked
    case recommended
}

struct IntelligenceModePlaylist {
    let songs: [Song]
    let originsBySongID: [Int: HeartModeTrackOrigin]
}

struct IntelligenceModeResponse: Decodable {
    let code: Int
    let data: [IntelligenceModeItem]
    let message: String?
}

struct IntelligenceModeItem: Decodable {
    let id: Int
    let recommended: Bool?
}
