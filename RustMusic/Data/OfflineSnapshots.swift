import Foundation

/// Le morceau en cours d'une file gardée, son index dans cette file et sa position.
nonisolated struct PlaybackPoint: Codable, Sendable, Hashable {
    var path: String
    var index: Int
    var positionMs: Int64
}

nonisolated struct LocalResume: Sendable {
    var tracks: [Track]
    var index: Int
    var positionMs: Int64
}

/// Ce qu'on garde au plus d'une file de lecture.
nonisolated let maxSavedQueue = 500

/// La part d'une file de `size` titres à garder : `max` titres autour de `index`, un peu de ce qui
/// est passé et surtout la suite, pour que le morceau en cours y soit toujours.
nonisolated func queueWindow(size: Int, index: Int, max: Int = maxSavedQueue) -> Range<Int> {
    if size <= max { return 0..<size }
    let from = Swift.min(Swift.max(index - max / 5, 0), size - max)
    return from..<(from + max)
}

/// Où reprendre dans la file gardée : à l'index noté s'il désigne toujours le même morceau, sinon
/// au premier morceau du même chemin ; rien si le morceau n'est plus dans la file.
nonisolated func resumeFrom(queue: [Track], point: PlaybackPoint) -> LocalResume? {
    let index: Int
    if queue.indices.contains(point.index), queue[point.index].path == point.path {
        index = point.index
    } else if let i = queue.firstIndex(where: { $0.path == point.path }) {
        index = i
    } else {
        return nil
    }
    let window = queueWindow(size: queue.count, index: index)
    return LocalResume(tracks: Array(queue[window]), index: index - window.lowerBound, positionMs: point.positionMs)
}

/// Copies locales pour le hors ligne : les derniers « écoutés récemment » et la file de lecture,
/// par profil.
nonisolated final class OfflineSnapshots: Sendable {
    private let dir: URL
    private let store: SessionStore

    init(dir: URL, store: SessionStore) {
        self.dir = dir
        self.store = store
    }

    /// Le fichier `name` d'un profil (par défaut, celui de la session).
    private func file(_ name: String, profil: Int64? = nil) -> URL {
        dir.appendingPathComponent("\(profil ?? store.current.profilId ?? 0)-\(name).json")
    }

    private func save<T: Encodable>(_ name: String, _ value: T, profil: Int64? = nil) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? AppJSON.encode(value) { try? data.write(to: file(name, profil: profil), options: .atomic) }
    }

    private func load<T: Decodable>(_ name: String, _ type: T.Type) -> T? {
        guard let data = try? Data(contentsOf: file(name)) else { return nil }
        return try? AppJSON.decode(type, from: data)
    }

    /// La file de lecture, gardée à chaque changement pour la reprendre sans réseau.
    func saveQueue(_ tracks: [Track]) { save("queue", tracks.prefix(maxSavedQueue).map(\.forQueue)) }

    func queue() -> [Track] { load("queue", [Track].self) ?? [] }

    /// Le morceau en cours de cette file et sa position.
    func savePlaybackPoint(_ point: PlaybackPoint) { save("point", point) }

    /// La dernière écoute gardée, ou nil (rien de gardé, ou morceau sorti de la file).
    func localResume() -> LocalResume? {
        guard let point = load("point", PlaybackPoint.self) else { return nil }
        return resumeFrom(queue: queue(), point: point)
    }

    /// `profil` : celui qui a demandé la liste (un changement de profil a pu passer depuis).
    func saveRecent(_ recent: [RecentFile], profil: Int64?) { save("recent", recent, profil: profil) }

    func recent() -> [RecentFile] { load("recent", [RecentFile].self) ?? [] }
}
