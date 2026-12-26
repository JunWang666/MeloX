import Foundation

struct Song: Codable, Equatable {
    let id: Int
}

@main
struct HeartModeOriginChecks {
    static func main() throws {
        let json = """
        {
          "code": 200,
          "message": null,
          "data": [
            { "id": 101, "recommended": false },
            { "id": 202, "recommended": true },
            { "id": 303 }
          ]
        }
        """
        let response = try JSONDecoder().decode(
            IntelligenceModeResponse.self,
            from: Data(json.utf8)
        )
        precondition(response.code == 200)
        precondition(response.data.count == 3)
        precondition(response.data[0].id == 101 && response.data[0].recommended == false)
        precondition(response.data[1].id == 202 && response.data[1].recommended == true)
        precondition(response.data[2].id == 303 && response.data[2].recommended == nil)

        var origins: [Int: HeartModeTrackOrigin] = [:]
        for item in response.data where item.id > 0 {
            if let recommended = item.recommended {
                origins[item.id] = recommended ? .recommended : .liked
            }
        }
        precondition(origins[101] == .liked)
        precondition(origins[202] == .recommended)
        precondition(origins[303] == nil)

        // Codable round-trip
        let encoded = try JSONEncoder().encode([HeartModeTrackOrigin.liked, .recommended])
        let decoded = try JSONDecoder().decode([HeartModeTrackOrigin].self, from: encoded)
        precondition(decoded == [.liked, .recommended])

        // Fallback resolution matching PlayerStore.heartModeTrackOrigin
        func resolve(songID: Int, isActive: Bool, isInLikedLibrary: Bool) -> HeartModeTrackOrigin? {
            guard isActive else { return nil }
            return origins[songID] ?? (isInLikedLibrary ? .liked : .recommended)
        }
        precondition(resolve(songID: 101, isActive: false, isInLikedLibrary: true) == nil)
        precondition(resolve(songID: 101, isActive: true, isInLikedLibrary: false) == .liked)
        precondition(resolve(songID: 202, isActive: true, isInLikedLibrary: true) == .recommended)
        precondition(resolve(songID: 303, isActive: true, isInLikedLibrary: true) == .liked)
        precondition(resolve(songID: 303, isActive: true, isInLikedLibrary: false) == .recommended)

        print("PASS: Heart mode origin decoding, round-trip, and fallback checks.")
    }
}
