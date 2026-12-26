import Foundation

struct Song: Codable, Equatable {
    let id: Int
}

enum L10n {
    static func string(_ key: String) -> String { key }
}

@main
struct QueueHistoryChecks {
    static func main() {
        var queue = PlaybackQueue()
        let songs = [Song(id: 1), Song(id: 2), Song(id: 3), Song(id: 4)]
        queue.replace(with: songs, startingAt: 0)

        precondition(queue.historyIndices(includesCurrent: false).isEmpty)
        precondition(queue.historyIndices(includesCurrent: true) == [0])

        _ = queue.move(by: 1, wraps: false)
        _ = queue.move(by: 1, wraps: false)
        precondition(queue.currentIndex == 2)
        precondition(queue.historyIndices(includesCurrent: false) == [0, 1])
        precondition(queue.historyIndices(includesCurrent: true) == [0, 1, 2])
        precondition(queue.upcomingIndices(wraps: false) == [3])

        queue.clearHistory()
        precondition(queue.songs.map(\.id) == [3, 4])
        precondition(queue.currentIndex == 0)
        precondition(queue.historyIndices(includesCurrent: false).isEmpty)
        precondition(queue.upcomingIndices(wraps: false) == [1])

        // Shuffled order history
        queue.replace(with: songs, startingAt: 2, shuffleOrder: [2, 0, 3, 1])
        _ = queue.move(by: 1, wraps: false) // pos 1 -> songIndex 0 (id 1)
        _ = queue.move(by: 1, wraps: false) // pos 2 -> songIndex 3 (id 4)
        precondition(queue.historyIndices(includesCurrent: false) == [2, 0])
        precondition(queue.currentSong?.id == 4)
        queue.clearHistory()
        precondition(queue.isShuffled)
        precondition(queue.currentSong?.id == 4)
        precondition(queue.historyIndices(includesCurrent: false).isEmpty)
        precondition(queue.upcomingIndices(wraps: false).map { queue.songs[$0].id } == [2])

        print("PASS: Queue history tracking and clearHistory checks (sequential & shuffled).")
    }
}
