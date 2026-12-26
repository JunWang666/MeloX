import Foundation

extension NeteaseAPI {
    func intelligenceModeSongs(
        seedSongID: Int,
        playlistID: Int
    ) async throws -> [Song] {
        try await intelligenceModePlaylist(
            seedSongID: seedSongID,
            playlistID: playlistID
        ).songs
    }

    func intelligenceModePlaylist(
        seedSongID: Int,
        playlistID: Int
    ) async throws -> IntelligenceModePlaylist {
        // Mirrors @neteaseapireborn/api/module/playmode_intelligence_list.js.
        let response: IntelligenceModeResponse = try await client.eapi(
            "/api/playmode/intelligence/list",
            data: [
                "songId": seedSongID,
                "type": "fromPlayOne",
                "playlistId": playlistID,
                "startMusicId": seedSongID,
                "count": 1,
            ],
            authenticated: true
        )
        try validate(
            responseCode: response.code,
            message: response.message
        )

        var songIDs: [Int] = []
        var originsBySongID: [Int: HeartModeTrackOrigin] = [:]
        for item in response.data where item.id > 0 {
            songIDs.append(item.id)
            if let recommended = item.recommended {
                originsBySongID[item.id] = recommended ? .recommended : .liked
            }
        }
        guard !songIDs.isEmpty else {
            throw IntelligenceModeError.emptyRecommendations
        }

        let songs = try await songDetails(ids: songIDs)
        var songsByID: [Int: Song] = [:]
        for song in songs {
            songsByID[song.id] = song
        }
        let orderedSongs = songIDs.compactMap { songsByID[$0] }
        guard !orderedSongs.isEmpty else {
            throw IntelligenceModeError.emptyRecommendations
        }
        return IntelligenceModePlaylist(
            songs: orderedSongs,
            originsBySongID: originsBySongID
        )
    }
}

private enum IntelligenceModeError: LocalizedError {
    case emptyRecommendations

    var errorDescription: String? {
        L10n.string("ui.error.heart_mode.no_playable_song")
    }
}
