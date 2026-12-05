import Foundation

// MARK: - Réglages : sécurité, suivi d'écoute, statistiques

/// Un appareil connecté au compte (`api/auth/sessions`).
nonisolated struct DeviceSession: Decodable, Sendable, Hashable, Identifiable {
    var id: String
    var clientType: String?
    var clientName: String?
    var browser: String?
    var os: String?
    var deviceType: String?
    var createdAt: String?
    var lastUsedAt: String?
    var current: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, clientType = "client_type", clientName = "client_name", browser, os, deviceType = "device_type"
        case createdAt = "created_at", lastUsedAt = "last_used_at", current
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id) ?? ""; clientType = c.o(.clientType); clientName = c.o(.clientName); browser = c.o(.browser)
        os = c.o(.os); deviceType = c.o(.deviceType); createdAt = c.o(.createdAt); lastUsedAt = c.o(.lastUsedAt)
        current = c.v(.current, false)
    }
}

nonisolated struct TwoFactorStatus: Decodable, Sendable, Hashable {
    var enabled: Bool
    var recoveryCodesLeft: Int
    enum CodingKeys: String, CodingKey { case enabled, recoveryCodesLeft = "recovery_codes_left" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = c.v(.enabled, false); recoveryCodesLeft = c.int(.recoveryCodesLeft) ?? 0
    }
}

/// Un service de suivi d'écoute relié.
nonisolated struct ScrobbleAccount: Decodable, Sendable, Hashable {
    var userName: String
    var nowPlaying: Bool
    var pending: Int64
    var ownKey: Bool
    enum CodingKeys: String, CodingKey { case userName = "user_name", nowPlaying = "now_playing", pending, ownKey = "own_key" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        userName = c.v(.userName, ""); nowPlaying = c.v(.nowPlaying, false); pending = c.int64(.pending) ?? 0; ownKey = c.v(.ownKey, false)
    }
}

nonisolated struct ScrobbleState: Decodable, Sendable, Hashable {
    var listenbrainz: ScrobbleAccount?
    var lastfm: ScrobbleAccount?
    var lastfmBuiltinKey: Bool
    enum CodingKeys: String, CodingKey { case listenbrainz, lastfm, lastfmBuiltinKey = "lastfm_builtin_key" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        listenbrainz = c.o(.listenbrainz); lastfm = c.o(.lastfm); lastfmBuiltinKey = c.v(.lastfmBuiltinKey, false)
    }
}

nonisolated struct NameCount: Decodable, Sendable, Hashable {
    var name: String
    var count: Int64
    enum CodingKeys: String, CodingKey { case name, count }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.v(.name, ""); count = c.int64(.count) ?? 0
    }
}

nonisolated struct LibraryStats: Decodable, Sendable, Hashable {
    var totalTracks: Int64
    var totalAlbums: Int64
    var totalArtists: Int64
    var totalGenres: Int64
    var totalDurationSec: Double
    var totalSizeBytes: Int64
    var totalPlayCount: Int64
    var formats: [NameCount]

    enum CodingKeys: String, CodingKey {
        case totalTracks = "total_tracks", totalAlbums = "total_albums", totalArtists = "total_artists"
        case totalGenres = "total_genres", totalDurationSec = "total_duration_sec", totalSizeBytes = "total_size_bytes"
        case totalPlayCount = "total_play_count", formats
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        totalTracks = c.int64(.totalTracks) ?? 0; totalAlbums = c.int64(.totalAlbums) ?? 0
        totalArtists = c.int64(.totalArtists) ?? 0; totalGenres = c.int64(.totalGenres) ?? 0
        totalDurationSec = c.double(.totalDurationSec) ?? 0; totalSizeBytes = c.int64(.totalSizeBytes) ?? 0
        totalPlayCount = c.int64(.totalPlayCount) ?? 0; formats = c.v(.formats, [])
    }
}

nonisolated struct TokenRequest: Encodable, Sendable { var token: String }
nonisolated struct ToggleRequest: Encodable, Sendable { var on: Bool }
nonisolated struct ListenRequest: Encodable, Sendable {
    var path: String
    var listenedAt: Int64
    enum CodingKeys: String, CodingKey { case path, listenedAt = "listened_at" }
}
nonisolated struct ChangePasswordRequest: Encodable, Sendable {
    var currentPassword: String
    var password: String
    enum CodingKeys: String, CodingKey { case currentPassword = "current_password", password }
}
nonisolated struct LastfmBeginRequest: Encodable, Sendable {
    var apiKey: String?
    var apiSecret: String?
    enum CodingKeys: String, CodingKey { case apiKey = "api_key", apiSecret = "api_secret" }
}
