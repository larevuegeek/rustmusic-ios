@testable import RustMusic

/// Des morceaux minimaux pour les tests de lecture : seuls l'identifiant, le chemin et le titre sont requis.
enum PlaybackFixtures {
    static func track(
        _ id: String,
        path: String? = nil,
        title: String? = nil,
        artist: String? = nil,
        duration: Double? = nil,
        thumbnail: String? = nil,
        tags: String? = nil
    ) -> Track {
        Track(id: id, path: path ?? "/music/\(id).flac", title: title ?? "Titre \(id)", artist: artist,
              duration: duration, thumbnailPath: thumbnail, tags: tags)
    }

    static func tracks(_ n: Int, prefix: String = "t") -> [Track] {
        (0 ..< n).map { track("\(prefix)\($0)") }
    }
}
