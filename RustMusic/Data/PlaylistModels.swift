import Foundation

// MARK: - Playlists

nonisolated struct Playlist: Codable, Sendable, Hashable, Identifiable {
    var id: Int64
    var name: String
    var description: String?
    var color: String = "#10b981"
    var icon: String = ""
    var cover: String?
    var trackCount: Int64 = 0
    var duration: Int64 = 0
    var isSmart: Bool = false
    var isMix: Bool = false
    var pinned: Bool = true

    enum CodingKeys: String, CodingKey {
        case id, name, description, color, icon, cover, trackCount = "track_count", duration
        case isSmart = "is_smart", isMix = "is_mix", pinned
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.int64(.id) ?? 0; name = c.v(.name, ""); description = c.o(.description)
        color = c.v(.color, "#10b981"); icon = c.v(.icon, ""); cover = c.o(.cover)
        trackCount = c.int64(.trackCount) ?? 0; duration = c.int64(.duration) ?? 0
        isSmart = c.v(.isSmart, false); isMix = c.v(.isMix, false); pinned = c.v(.pinned, true)
    }
}

/// Une entrée de playlist : son identifiant sert à la retirer.
nonisolated struct PlaylistItem: Decodable, Sendable {
    var itemId: Int64
    var sortIndex: Int64
    var trackId: String?
    var path: String?

    enum CodingKeys: String, CodingKey { case itemId = "playlist_item_id", sortIndex = "sort_index", trackId = "library_track_id", path }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        itemId = c.int64(.itemId) ?? 0; sortIndex = c.int64(.sortIndex) ?? 0; trackId = c.string(.trackId); path = c.o(.path)
    }
}

nonisolated struct PlaylistUpdate: Encodable, Sendable { var name: String; var description: String?; var color: String; var icon: String }
nonisolated struct PinnedRequest: Encodable, Sendable { var pinned: Bool }

nonisolated struct CollectionCovers: Decodable, Sendable {
    var key: String
    var covers: [String]
    enum CodingKeys: String, CodingKey { case key, covers }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = c.v(.key, ""); covers = c.v(.covers, [])
    }
}

nonisolated struct PlaylistTrackRequest: Encodable, Sendable {
    var trackId: String?
    var path: String?
    enum CodingKeys: String, CodingKey { case trackId = "track_id", path }
}

nonisolated struct PlaylistRequest: Encodable, Sendable { var name: String; var description: String?; var color: String; var icon: String }
