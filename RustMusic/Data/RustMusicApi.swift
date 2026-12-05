import Foundation

/// Les routes de RustMusic Server utilisées par l'application (préfixe `/api`).
nonisolated extension ApiClient {

    // MARK: Session

    func login(_ body: LoginRequest) async throws -> Envelope<LoginData> { try await post("api/auth/login", body) }
    func verifyTwoFactor(_ body: TwoFactorRequest) async throws -> Envelope<LoginData> { try await post("api/auth/2fa/verify", body) }
    func claimPairing(_ body: PairingClaimRequest) async throws -> Envelope<LoginData> { try await post("api/auth/pairing/claim", body) }
    func logout(_ body: RefreshRequest) async throws -> Envelope<JSONValue> { try await post("api/auth/logout", body) }
    func me() async throws -> Envelope<MeResponse> { try await get("api/account/me") }

    // MARK: Bibliothèque

    func libraries() async throws -> Envelope<[Library]> { try await get("api/libraries") }

    func search(_ q: String, limit: Int = 40) async throws -> Envelope<[SearchResult]> {
        try await get("api/libraries/search", query: ["q": q, "limit": String(limit)])
    }

    func tracks(
        library: Int64, offset: Int, limit: Int, sortBy: String? = nil, sortDir: String? = nil,
        favorites: Bool? = nil, genre: String? = nil
    ) async throws -> Envelope<PaginatedTracks> {
        try await get("api/libraries/\(library)/tracks", query: [
            "offset": String(offset), "limit": String(limit), "sort_by": sortBy, "sort_dir": sortDir,
            "favorites": favorites.map { $0 ? "true" : "false" }, "genre": genre,
        ])
    }

    func track(library: Int64, id: String) async throws -> Envelope<Track> { try await get("api/libraries/\(library)/tracks/\(id)") }
    func albums(library: Int64) async throws -> Envelope<[Album]> { try await get("api/libraries/\(library)/albums") }
    func album(library: Int64, id: String) async throws -> Envelope<Album> { try await get("api/libraries/\(library)/albums/\(id)") }
    func albumTracks(library: Int64, id: String) async throws -> Envelope<[Track]> { try await get("api/libraries/\(library)/albums/\(id)/tracks") }
    func artists(library: Int64) async throws -> Envelope<[Artist]> { try await get("api/libraries/\(library)/artists") }
    func artist(library: Int64, id: String) async throws -> Envelope<Artist> { try await get("api/libraries/\(library)/artists/\(id)") }

    func artistTracks(library: Int64, id: String, limit: Int = 500, offset: Int = 0) async throws -> Envelope<PaginatedTracks> {
        try await get("api/libraries/\(library)/artist-tracks/\(id)", query: ["limit": String(limit), "offset": String(offset)])
    }

    func artistAlbums(library: Int64, id: String) async throws -> Envelope<[Album]> { try await get("api/libraries/\(library)/artist-albums/\(id)") }

    func fetchArtistPortrait(id: String, _ body: ArtistFetchRequest) async throws -> Envelope<JSONValue> {
        try await post("api/covers/artists/\(id)/fetch", body)
    }

    func pinArtist(library: Int64, id: String) async throws -> Envelope<JSONValue> { try await post("api/libraries/\(library)/pins/artists/\(id)") }
    func unpinArtist(library: Int64, id: String) async throws -> Envelope<JSONValue> { try await delete("api/libraries/\(library)/pins/artists/\(id)") }

    func similarArtists(library: Int64, id: String, limit: Int = 12) async throws -> Envelope<[Artist]> {
        try await get("api/libraries/\(library)/artist-similar/\(id)", query: ["limit": String(limit)])
    }

    func genres(library: Int64) async throws -> Envelope<[Genre]> { try await get("api/libraries/\(library)/genres") }
    func genreTracks(library: Int64, genre: String) async throws -> Envelope<[Track]> {
        try await get("api/libraries/\(library)/genre-tracks", query: ["genre": genre])
    }
    func mixGenres(library: Int64) async throws -> Envelope<[GenreMix]> { try await get("api/libraries/\(library)/mix-genres") }

    func mix(library: Int64, kind: String, genre: String? = nil, decade: Int? = nil, limit: Int = 60) async throws -> Envelope<[Track]> {
        try await get("api/libraries/\(library)/mix", query: [
            "kind": kind, "genre": genre, "decade": decade.map(String.init), "limit": String(limit),
        ])
    }

    func pins(library: Int64) async throws -> Envelope<[LibraryPin]> { try await get("api/libraries/\(library)/pins") }
    func collectionCovers() async throws -> Envelope<[CollectionCovers]> { try await get("api/libraries/sidebar/covers") }
    func markPlayed(_ body: PathRequest) async throws -> Envelope<JSONValue> { try await post("api/libraries/played", body) }

    // MARK: Playlists, favoris

    func playlists() async throws -> Envelope<[Playlist]> { try await get("api/playlists") }
    func playlist(_ id: Int64) async throws -> Envelope<Playlist> { try await get("api/playlists/\(id)") }
    func playlistTracks(_ id: Int64) async throws -> Envelope<[Track]> { try await get("api/playlists/\(id)/tracks") }
    func createPlaylist(_ body: PlaylistRequest) async throws -> Envelope<JSONValue> { try await post("api/playlists", body) }
    func addToPlaylist(_ id: Int64, _ body: PlaylistTrackRequest) async throws -> Envelope<JSONValue> { try await post("api/playlists/\(id)/tracks", body) }
    func playlistItems(_ id: Int64) async throws -> Envelope<[PlaylistItem]> { try await get("api/playlists/\(id)/items") }
    func deletePlaylistItem(_ itemId: Int64) async throws -> Envelope<JSONValue> { try await delete("api/playlists/items/\(itemId)") }
    func updatePlaylist(_ id: Int64, _ body: PlaylistUpdate) async throws -> Envelope<JSONValue> { try await put("api/playlists/\(id)", body) }
    func setPlaylistPinned(_ id: Int64, _ body: PinnedRequest) async throws -> Envelope<JSONValue> { try await put("api/playlists/\(id)/pinned", body) }
    func deletePlaylist(_ id: Int64) async throws -> Envelope<JSONValue> { try await delete("api/playlists/\(id)") }

    func smartVocabulary() async throws -> Envelope<SmartVocabulary> { try await get("api/playlists/smart/vocabulary") }
    func smartRules(_ id: Int64) async throws -> Envelope<SmartRules> { try await get("api/playlists/smart/\(id)/rules") }
    func smartCount(_ body: SmartRulesBody) async throws -> Envelope<Int64> { try await post("api/playlists/smart/count", body) }
    func smartPreview(_ body: SmartRulesBody) async throws -> Envelope<[SmartPreviewRow]> { try await post("api/playlists/smart/preview", body) }
    func createSmart(_ body: SmartPlaylistRequest) async throws -> Envelope<JSONValue> { try await post("api/playlists/smart", body) }
    func updateSmart(_ id: Int64, _ body: SmartPlaylistRequest) async throws -> Envelope<JSONValue> { try await put("api/playlists/smart/\(id)", body) }

    func likedTracks() async throws -> Envelope<[Track]> { try await get("api/playlists/liked/tracks") }
    func like(_ body: PathRequest) async throws -> Envelope<JSONValue> { try await post("api/playlists/liked", body) }
    func unlike(_ body: PathRequest) async throws -> Envelope<JSONValue> { try await post("api/playlists/liked/remove", body) }

    // MARK: Lecture

    func recent() async throws -> Envelope<[RecentFile]> { try await get("api/playback/recent") }
    func addRecent(_ body: PathRequest) async throws -> Envelope<JSONValue> { try await post("api/playback/recent", body) }
    func tracksByPaths(_ body: PathsRequest) async throws -> Envelope<[Track]> { try await post("api/playback/tracks", body) }
    func fileTags(path: String) async throws -> Envelope<FileTagFields> { try await get("api/tags", query: ["path": path]) }
    func fileInfo(path: String) async throws -> Envelope<FileInfo> { try await get("api/libraries/file-tags", query: ["path": path]) }
    func lyrics(path: String) async throws -> Envelope<Lyrics> { try await get("api/tags/lyrics", query: ["path": path]) }

    func libraryDirs(library: Int64) async throws -> Envelope<[LibraryDir]> { try await get("api/libraries/\(library)/dirs") }
    func folder(library: Int64, path: String) async throws -> Envelope<[DirEntry]> {
        try await get("api/libraries/\(library)/folders", query: ["path": path])
    }
    func folderTracks(library: Int64, path: String) async throws -> Envelope<[Track]> {
        try await get("api/libraries/\(library)/folder-tracks", query: ["path": path])
    }

    // MARK: Réglages : sécurité

    func sessions() async throws -> Envelope<[DeviceSession]> { try await get("api/auth/sessions") }
    func revokeSession(_ id: String) async throws -> Envelope<JSONValue> { try await delete("api/auth/sessions/\(id)") }
    func twoFactor() async throws -> Envelope<TwoFactorStatus> { try await get("api/auth/2fa") }
    func changePassword(_ body: ChangePasswordRequest) async throws -> Envelope<JSONValue> { try await put("api/auth/password", body) }

    // MARK: Réglages : suivi d'écoute

    func scrobbleState() async throws -> Envelope<ScrobbleState> { try await get("api/scrobble") }
    func listenbrainzConnect(_ body: TokenRequest) async throws -> Envelope<JSONValue> { try await put("api/scrobble/listenbrainz", body) }
    func listenbrainzDisconnect() async throws -> Envelope<JSONValue> { try await delete("api/scrobble/listenbrainz") }
    func listenbrainzNowPlaying(_ body: ToggleRequest) async throws -> Envelope<JSONValue> { try await put("api/scrobble/listenbrainz/now-playing", body) }
    func lastfmBegin(_ body: LastfmBeginRequest) async throws -> Envelope<String> { try await post("api/scrobble/lastfm/begin", body) }
    func lastfmFinish() async throws -> Envelope<String> { try await post("api/scrobble/lastfm/finish") }
    func lastfmCancel() async throws -> Envelope<JSONValue> { try await post("api/scrobble/lastfm/cancel") }
    func lastfmDisconnect() async throws -> Envelope<JSONValue> { try await delete("api/scrobble/lastfm") }
    func lastfmNowPlaying(_ body: ToggleRequest) async throws -> Envelope<JSONValue> { try await put("api/scrobble/lastfm/now-playing", body) }
    func scrobbleNowPlaying(_ body: PathRequest) async throws -> Envelope<JSONValue> { try await post("api/scrobble/now-playing", body) }
    func scrobbleListen(_ body: ListenRequest) async throws -> Envelope<JSONValue> { try await post("api/scrobble/listen", body) }

    // MARK: Réglages : statistiques

    func libraryStats(library: Int64) async throws -> Envelope<LibraryStats> { try await get("api/libraries/\(library)/stats") }
    func lastScan(library: Int64) async throws -> Envelope<String> { try await get("api/libraries/\(library)/last-scan") }

    // MARK: Lecteurs du réseau (administrateurs)

    func networkSettings() async throws -> Envelope<NetworkSettings> { try await get("api/network/settings") }
    func saveNetworkSettings(_ body: NetworkSettings) async throws -> Envelope<NetworkSettings> { try await put("api/network/settings", body) }
    /// Recherche des appareils (environ 3 s).
    func networkDevices() async throws -> Envelope<[NetworkDevice]> { try await get("api/network/devices") }
    func selectNetworkDevice(_ body: NetworkDeviceRequest) async throws -> Envelope<NetworkStatus> { try await put("api/network/device", body) }
    func networkStatus() async throws -> Envelope<NetworkStatus> { try await get("api/network") }
    func networkPlay(_ body: NetworkPlayRequest) async throws -> Envelope<NetworkStatus> { try await post("api/network/play", body) }
    func networkEnqueue(_ body: NetworkEnqueueRequest) async throws -> Envelope<NetworkStatus> { try await post("api/network/enqueue", body) }
    func networkToggle() async throws -> Envelope<NetworkStatus> { try await post("api/network/toggle") }
    func networkNext() async throws -> Envelope<NetworkStatus> { try await post("api/network/next") }
    func networkPrevious() async throws -> Envelope<NetworkStatus> { try await post("api/network/previous") }
    func networkStop() async throws -> Envelope<NetworkStatus> { try await post("api/network/stop") }
    func networkSeek(_ body: NetworkSeekRequest) async throws -> Envelope<NetworkStatus> { try await put("api/network/seek", body) }
    func networkVolume(_ body: NetworkVolumeRequest) async throws -> Envelope<NetworkStatus> { try await put("api/network/volume", body) }
    func networkJump(_ index: Int) async throws -> Envelope<NetworkStatus> { try await post("api/network/queue/\(index)") }
}
