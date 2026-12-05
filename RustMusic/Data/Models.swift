import Foundation

// Les modèles de l'API de RustMusic Server. Décodage tolérant (voir `KeyedDecodingContainer.v`) :
// un champ manquant ou nul prend la valeur par défaut, comme dans l'app Android.
//
// Ce fichier : l'enveloppe des réponses, la bibliothèque et l'écoute. Les autres domaines ont
// leur fichier : `AuthModels` (serveur, session), `PlaylistModels`, `FolderModels`,
// `SettingsModels`, `MixRuleModels` (vos mix), `NetworkPlayerModels` (lecteurs du réseau).

/// Enveloppe de toutes les réponses JSON : `{ valid, data, errors }`.
nonisolated struct Envelope<T: Decodable & Sendable>: Decodable, Sendable {
    var valid: Bool
    var data: T?
    var errors: [String: String]

    enum CodingKeys: String, CodingKey { case valid, data, errors }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        valid = c.v(.valid, false)
        data = c.o(.data)
        if let map = try? c.decodeIfPresent([String: String].self, forKey: .errors) {
            errors = map
        } else if let map = try? c.decodeIfPresent([String: JSONValue].self, forKey: .errors) {
            errors = map.compactMapValues { $0.stringValue ?? $0.arrayValue?.first?.stringValue }
        } else {
            errors = [:]
        }
    }
}

/// Corps vide (`POST` sans données).
nonisolated struct EmptyBody: Encodable, Sendable {}

// MARK: - Bibliothèque

nonisolated struct Library: Codable, Sendable, Hashable, Identifiable {
    var id: Int64
    var name: String
    var description: String?
    var totalTracks: Int64 = 0
    var totalAlbums: Int64 = 0
    var totalArtists: Int64 = 0
    var isDefault: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, name, description, totalTracks = "total_tracks", totalAlbums = "total_albums"
        case totalArtists = "total_artists", isDefault = "is_default"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.int64(.id) ?? 0; name = c.v(.name, ""); description = c.o(.description)
        totalTracks = c.int64(.totalTracks) ?? 0; totalAlbums = c.int64(.totalAlbums) ?? 0
        totalArtists = c.int64(.totalArtists) ?? 0; isDefault = c.v(.isDefault, false)
    }
}

nonisolated struct Track: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var path: String
    var title: String
    var `extension`: String?
    var isAvailable: Bool = true
    var artistId: String?
    var albumId: String?
    var artist: String?
    var album: String?
    var albumArtist: String?
    var year: String?
    var genre: String?
    var trackNumber: Int?
    var discNumber: Int = 1
    var duration: Double?
    var bitrate: Int?
    var bitsPerSample: Int?
    var sampleRate: Int?
    var channels: Int?
    var audioFormat: String?
    var thumbnailPath: String?
    var playCount: Int64 = 0
    var rating: Double?
    var favorite: Bool = false
    var fileSize: Int64?
    /// Les tags bruts du fichier (JSON en texte) : label, date de sortie… Jamais gardés dans la file.
    var tags: String?
    /// Bibliothèque du morceau : absente des listes du serveur, renseignée par l'application.
    var libraryId: Int64?

    enum CodingKeys: String, CodingKey {
        case id, path, title, `extension`, isAvailable = "is_available", artistId = "artist_id", albumId = "album_id"
        case artist, album, albumArtist = "album_artist", year, genre, trackNumber = "track_number"
        case discNumber = "disc_number", duration, bitrate, bitsPerSample = "bits_per_sample"
        case sampleRate = "sample_rate", channels, audioFormat = "audio_format", thumbnailPath = "thumbnail_path"
        case playCount = "play_count", rating, favorite, fileSize = "file_size", tags, libraryId = "library_id"
    }

    init(
        id: String, path: String, title: String, extension: String? = nil, isAvailable: Bool = true,
        artistId: String? = nil, albumId: String? = nil, artist: String? = nil, album: String? = nil,
        albumArtist: String? = nil, year: String? = nil, genre: String? = nil, trackNumber: Int? = nil,
        discNumber: Int = 1, duration: Double? = nil, bitrate: Int? = nil, bitsPerSample: Int? = nil,
        sampleRate: Int? = nil, channels: Int? = nil, audioFormat: String? = nil, thumbnailPath: String? = nil,
        playCount: Int64 = 0, rating: Double? = nil, favorite: Bool = false, fileSize: Int64? = nil,
        tags: String? = nil, libraryId: Int64? = nil
    ) {
        self.id = id; self.path = path; self.title = title; self.extension = `extension`; self.isAvailable = isAvailable
        self.artistId = artistId; self.albumId = albumId; self.artist = artist; self.album = album
        self.albumArtist = albumArtist; self.year = year; self.genre = genre; self.trackNumber = trackNumber
        self.discNumber = discNumber; self.duration = duration; self.bitrate = bitrate; self.bitsPerSample = bitsPerSample
        self.sampleRate = sampleRate; self.channels = channels; self.audioFormat = audioFormat; self.thumbnailPath = thumbnailPath
        self.playCount = playCount; self.rating = rating; self.favorite = favorite; self.fileSize = fileSize
        self.tags = tags; self.libraryId = libraryId
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id) ?? ""
        path = c.v(.path, "")
        title = c.v(.title, "")
        `extension` = c.o(.extension)
        isAvailable = c.v(.isAvailable, true)
        artistId = c.string(.artistId); albumId = c.string(.albumId)
        artist = c.o(.artist); album = c.o(.album); albumArtist = c.o(.albumArtist)
        year = c.string(.year); genre = c.o(.genre)
        trackNumber = c.int(.trackNumber); discNumber = c.int(.discNumber) ?? 1
        duration = c.double(.duration); bitrate = c.int(.bitrate); bitsPerSample = c.int(.bitsPerSample)
        sampleRate = c.int(.sampleRate); channels = c.int(.channels); audioFormat = c.o(.audioFormat)
        thumbnailPath = c.o(.thumbnailPath); playCount = c.int64(.playCount) ?? 0; rating = c.double(.rating)
        favorite = c.v(.favorite, false); fileSize = c.int64(.fileSize); tags = c.o(.tags); libraryId = c.int64(.libraryId)
    }
}

nonisolated struct PaginatedTracks: Decodable, Sendable {
    var tracks: [Track]
    var total: Int64

    enum CodingKeys: String, CodingKey { case tracks, total }

    init(tracks: [Track], total: Int64) { self.tracks = tracks; self.total = total }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tracks = c.v(.tracks, []); total = c.int64(.total) ?? 0
    }
}

nonisolated struct Album: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var libraryId: Int64
    var title: String
    var albumType: String = "album"
    var artistId: String?
    var artist: String = ""
    var year: Int?
    var genre: String?
    var coverUrl: String?
    var thumbnailPath: String?
    var totalTracks: Int64 = 0
    var totalDuration: Double = 0
    var participation: Bool = false
    var maxBits: Int64?
    var maxSampleRate: Int64?
    var notes: String?
    var createdAt: String?

    var cover: String? { coverUrl ?? thumbnailPath }

    enum CodingKeys: String, CodingKey {
        case id, libraryId = "library_id", title, albumType = "album_type", artistId = "artist_id", artist, year, genre
        case coverUrl = "cover_url", thumbnailPath = "thumbnail_path", totalTracks = "total_tracks"
        case totalDuration = "total_duration", participation, maxBits = "max_bits", maxSampleRate = "max_sample_rate"
        case notes, createdAt = "created_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id) ?? ""; libraryId = c.int64(.libraryId) ?? 0; title = c.v(.title, "")
        albumType = c.v(.albumType, "album"); artistId = c.string(.artistId); artist = c.v(.artist, "")
        year = c.int(.year); genre = c.o(.genre); coverUrl = c.o(.coverUrl); thumbnailPath = c.o(.thumbnailPath)
        totalTracks = c.int64(.totalTracks) ?? 0; totalDuration = c.double(.totalDuration) ?? 0
        participation = c.v(.participation, false); maxBits = c.int64(.maxBits); maxSampleRate = c.int64(.maxSampleRate)
        notes = c.o(.notes); createdAt = c.o(.createdAt)
    }
}

nonisolated struct Artist: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var name: String
    var totalAlbums: Int64 = 0
    var totalTracks: Int64 = 0
    var totalDuration: Double = 0
    var thumbnailPath: String?

    enum CodingKeys: String, CodingKey {
        case id, name, totalAlbums = "total_albums", totalTracks = "total_tracks"
        case totalDuration = "total_duration", thumbnailPath = "thumbnail_path"
    }

    init(id: String, name: String, totalAlbums: Int64 = 0, totalTracks: Int64 = 0, totalDuration: Double = 0, thumbnailPath: String? = nil) {
        self.id = id; self.name = name; self.totalAlbums = totalAlbums; self.totalTracks = totalTracks
        self.totalDuration = totalDuration; self.thumbnailPath = thumbnailPath
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id) ?? ""; name = c.v(.name, ""); totalAlbums = c.int64(.totalAlbums) ?? 0
        totalTracks = c.int64(.totalTracks) ?? 0; totalDuration = c.double(.totalDuration) ?? 0
        thumbnailPath = c.o(.thumbnailPath)
    }
}

nonisolated struct Genre: Codable, Sendable, Hashable, Identifiable {
    var name: String
    var totalAlbums: Int64 = 0
    var totalTracks: Int64 = 0
    var covers: [String] = []
    var topArtists: [String] = []
    var id: String { name }

    enum CodingKeys: String, CodingKey { case name, totalAlbums = "total_albums", totalTracks = "total_tracks", covers, topArtists = "top_artists" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.v(.name, ""); totalAlbums = c.int64(.totalAlbums) ?? 0; totalTracks = c.int64(.totalTracks) ?? 0
        covers = c.v(.covers, []); topArtists = c.v(.topArtists, [])
    }
}

nonisolated struct GenreMix: Codable, Sendable, Hashable, Identifiable {
    var name: String
    var tracks: Int64 = 0
    var artists: Int64 = 0
    var id: String { name }

    enum CodingKeys: String, CodingKey { case name = "nom", tracks = "titres", artists = "artistes" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.v(.name, ""); tracks = c.int64(.tracks) ?? 0; artists = c.int64(.artists) ?? 0
    }
}

nonisolated struct LibraryPin: Codable, Sendable, Hashable, Identifiable {
    var kind: String
    var id: String
    var title: String
    var subtitle: String?
    var cover: String?

    enum CodingKeys: String, CodingKey { case kind, id, title, subtitle, cover }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = c.v(.kind, ""); id = c.string(.id) ?? ""; title = c.v(.title, ""); subtitle = c.o(.subtitle); cover = c.o(.cover)
    }
}

nonisolated struct SearchResult: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var type: String
    var title: String
    var subtitle: String?
    var thumbnailPath: String?
    var path: String?
    var libraryId: Int64?

    enum CodingKeys: String, CodingKey {
        case id, type = "result_type", title, subtitle, thumbnailPath = "thumbnail_path", path, libraryId = "library_id"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id) ?? ""; type = c.v(.type, ""); title = c.v(.title, ""); subtitle = c.o(.subtitle)
        thumbnailPath = c.o(.thumbnailPath); path = c.o(.path); libraryId = c.int64(.libraryId)
    }
}

nonisolated struct ArtistFetchRequest: Encodable, Sendable {
    var name: String
    var libraryId: Int64?
    enum CodingKeys: String, CodingKey { case name, libraryId = "library_id" }
}

// MARK: - Écoute, tags, paroles

nonisolated struct RecentFile: Codable, Sendable, Hashable {
    var id: Int64
    var path: String
    var lastPlayedAt: String?
    var lastPosition: Double = 0
    var title: String?
    var artist: String?
    var album: String?
    var duration: Double?
    var thumbnailPath: String?

    enum CodingKeys: String, CodingKey {
        case id, path, lastPlayedAt = "last_played_at", lastPosition = "last_position", title, artist, album, duration
        case thumbnailPath = "thumbnail_path"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.int64(.id) ?? 0; path = c.v(.path, ""); lastPlayedAt = c.o(.lastPlayedAt)
        lastPosition = c.double(.lastPosition) ?? 0; title = c.o(.title); artist = c.o(.artist); album = c.o(.album)
        duration = c.double(.duration); thumbnailPath = c.o(.thumbnailPath)
    }
}

nonisolated struct PathRequest: Encodable, Sendable { var path: String }
nonisolated struct PathsRequest: Encodable, Sendable { var paths: [String] }

/// Les tags éditables d'un fichier (`api/tags`).
nonisolated struct FileTagFields: Decodable, Sendable, Hashable {
    var albumArtist: String?
    var composer: String?
    var comment: String?
    var year: String?
    var totalTracks: Int?
    var totalDiscs: Int?

    enum CodingKeys: String, CodingKey { case albumArtist = "album_artist", composer, comment, year, totalTracks = "total_tracks", totalDiscs = "total_discs" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        albumArtist = c.o(.albumArtist); composer = c.o(.composer); comment = c.o(.comment)
        year = c.string(.year); totalTracks = c.int(.totalTracks); totalDiscs = c.int(.totalDiscs)
    }
}

/// Le fichier lui-même (`api/libraries/file-tags`).
nonisolated struct FileInfo: Decodable, Sendable, Hashable {
    var filename: String?
    var size: Int64?
    enum CodingKeys: String, CodingKey { case filename, size }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        filename = c.o(.filename); size = c.int64(.size)
    }
}

/// Tout ce que le panneau Infos sait d'un morceau en plus de la fiche du catalogue.
nonisolated struct TrackDetails: Sendable, Hashable {
    var tags: FileTagFields?
    var file: FileInfo?
}

nonisolated struct Lyrics: Decodable, Sendable, Hashable {
    var trackId: String?
    var plain: String?
    var synced: String?
    var source: JSONValue?
    enum CodingKeys: String, CodingKey { case trackId = "track_id", plain, synced, source }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        trackId = c.string(.trackId); plain = c.o(.plain); synced = c.o(.synced); source = c.o(.source)
    }
}
