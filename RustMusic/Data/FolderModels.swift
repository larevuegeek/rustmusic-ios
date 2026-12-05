import Foundation

// MARK: - Dossiers

/// Un dossier importé dans la bibliothèque (`api/libraries/{id}/dirs`).
nonisolated struct LibraryDir: Decodable, Sendable, Hashable {
    var id: String
    var path: String
    var name: String
    var totalFiles: Int64
    enum CodingKeys: String, CodingKey { case id, path, name, totalFiles = "total_files" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id) ?? ""; path = c.v(.path, ""); name = c.v(.name, ""); totalFiles = c.int64(.totalFiles) ?? 0
    }
}

/// Pochettes et qualité de ce que contient un sous-dossier.
nonisolated struct FolderPreview: Decodable, Sendable, Hashable {
    var covers: [String] = []
    var trackCount: Int64 = 0
    var albumCount: Int64 = 0
    var bestFormat: String?
    var bestBits: Int?
    var bestRate: Int?

    enum CodingKeys: String, CodingKey {
        case covers, trackCount = "track_count", albumCount = "album_count", bestFormat = "best_format"
        case bestBits = "best_bits", bestRate = "best_rate"
    }

    init(covers: [String] = [], trackCount: Int64 = 0, albumCount: Int64 = 0, bestFormat: String? = nil, bestBits: Int? = nil, bestRate: Int? = nil) {
        self.covers = covers; self.trackCount = trackCount; self.albumCount = albumCount
        self.bestFormat = bestFormat; self.bestBits = bestBits; self.bestRate = bestRate
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        covers = c.v(.covers, []); trackCount = c.int64(.trackCount) ?? 0; albumCount = c.int64(.albumCount) ?? 0
        bestFormat = c.o(.bestFormat); bestBits = c.int(.bestBits); bestRate = c.int(.bestRate)
    }
}

/// Une entrée d'un dossier : sous-dossier ou fichier audio (`api/libraries/{id}/folders`).
nonisolated struct DirEntry: Decodable, Sendable, Hashable, Identifiable {
    var name: String
    var path: String
    var isDir: Bool = false
    var title: String?
    var artist: String?
    var duration: Double?
    var thumbnailPath: String?
    var trackId: String?
    var preview: FolderPreview?
    var id: String { path }

    enum CodingKeys: String, CodingKey {
        case name, path, isDir = "is_dir", title, artist, duration, thumbnailPath = "thumbnail_path", trackId = "track_id", preview
    }

    init(name: String, path: String, isDir: Bool = false, preview: FolderPreview? = nil) {
        self.name = name; self.path = path; self.isDir = isDir; self.preview = preview
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.v(.name, ""); path = c.v(.path, ""); isDir = c.v(.isDir, false); title = c.o(.title)
        artist = c.o(.artist); duration = c.double(.duration); thumbnailPath = c.o(.thumbnailPath)
        trackId = c.string(.trackId); preview = c.o(.preview)
    }
}

/// Le contenu d'un dossier tel que l'écran le montre : sous-dossiers, puis morceaux de la bibliothèque.
nonisolated struct FolderView: Sendable, Hashable {
    var libraryId: Int64
    /// Les dossiers importés : le point de départ du fil d'Ariane.
    var roots: [String]
    var path: String?
    var folders: [DirEntry]
    var tracks: [Track]
}
