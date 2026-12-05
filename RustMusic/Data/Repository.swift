import Foundation
import Observation

/// La page d'un artiste : ses morceaux, ses albums et ses artistes proches (qui peuvent manquer).
struct ArtistPage: Sendable, Hashable {
    var artist: Artist
    var topTracks: [Track]
    var albums: [Album]
    var appearsOn: [Album]
    var similar: [Artist]
    var allTracks: [Track]
}

/// Accès à la bibliothèque du profil actif, avec un petit cache mémoire pour les listes lourdes
/// (bibliothèques, albums, artistes, tirages des mix) et l'état « aimé » des morceaux.
///
/// Les caches sont propres au serveur et au profil (voir `scope`) : une réponse de l'ancien
/// profil qui arrive après un changement ne se mélange jamais à celles du nouveau. Une même
/// liste demandée par plusieurs écrans à la fois ne part qu'une fois au serveur.
@Observable
final class Repository {
    @ObservationIgnored let client: ApiClient
    @ObservationIgnored private let store: SessionStore
    @ObservationIgnored private let offline: OfflineSnapshots

    @ObservationIgnored private let librariesCache = CachedLoad<[Library]>()
    @ObservationIgnored private let albumsCache = CachedLoad<[Album]>()
    @ObservationIgnored private let artistsCache = CachedLoad<[Artist]>()
    /// Les tirages déjà faits : la carte d'un mix montre les pochettes de ce qu'on lira.
    @ObservationIgnored private var mixCache: [String: [Track]] = [:]
    /// Les tirages en cours : l'accueil et l'onglet Mix qui demandent le même au même moment
    /// reçoivent le même (sinon la carte montrerait un tirage et la lecture en jouerait un autre).
    @ObservationIgnored private let mixDraws = InFlight<[Track]>()
    /// Change à chaque « Nouveaux tirages » : un tirage parti avant n'est plus gardé.
    @ObservationIgnored private var mixGeneration = 0

    /// Chemins des morceaux aimés.
    private(set) var liked: Set<String> = []
    /// Change quand une playlist change : les écrans qui en montrent relisent les leurs.
    private(set) var playlistsVersion = 0
    /// Change quand un épinglé change : l'accueil et la bibliothèque relisent les leurs.
    private(set) var pinsVersion = 0

    init(client: ApiClient, store: SessionStore, offlineDir: URL) {
        self.client = client
        self.store = store
        self.offline = OfflineSnapshots(dir: offlineDir, store: store)
    }

    /// À la déconnexion et au changement de profil.
    func clearCaches() {
        librariesCache.clear()
        albumsCache.clear()
        artistsCache.clear()
        mixDraws.cancelAll()
        mixGeneration += 1
        mixCache.removeAll()
        liked = []
    }

    /// La portée des caches : le serveur et le profil du moment.
    private var scope: String {
        let s = store.current
        return "\(s.serverUrl ?? "")|\(s.profilId ?? 0)"
    }

    /// Les morceaux de la bibliothèque `lib`, leurs « j'aime » retenus.
    private func inLibrary(_ tracks: [Track], _ lib: Int64) -> [Track] {
        let out = tracks.map { t -> Track in var t = t; t.libraryId = lib; return t }
        rememberLikes(out)
        return out
    }

    // MARK: - Reprise et hors ligne

    /// La file de lecture, gardée à chaque changement pour la reprendre sans réseau.
    nonisolated func saveQueue(_ tracks: [Track]) { offline.saveQueue(tracks) }

    /// Le morceau en cours de cette file et sa position.
    nonisolated func savePlaybackPoint(_ point: PlaybackPoint) { offline.savePlaybackPoint(point) }

    /// La dernière écoute sur cet iPhone : la file, le morceau et sa position. Nil si rien n'est
    /// gardé, ou si le morceau n'est plus dans la file.
    nonisolated func localResume() -> LocalResume? { offline.localResume() }

    /// La reprise depuis l'historique du serveur : les dernières écoutes, en commençant par la plus
    /// récente, à sa position. Si ce morceau n'est plus dans la bibliothèque, le suivant depuis le
    /// début. Nil si rien à reprendre ou serveur injoignable.
    func resumeQueue() async -> LocalResume? {
        do {
            var seen = Set<String>()
            let recent = try await recent().filter { seen.insert($0.path).inserted }.prefix(20)
            guard let last = recent.first else { return nil }
            let tracks = try await tracksInOrder(recent.map(\.path))
            guard let first = tracks.first else { return nil }
            if first.path == last.path { return LocalResume(tracks: tracks, index: 0, positionMs: Int64(last.lastPosition * 1000)) }
            return LocalResume(tracks: tracks, index: 0, positionMs: 0)
        } catch {
            return nil
        }
    }

    // MARK: - Compte, bibliothèques

    func me() async throws -> MeResponse { try await client.me().unwrap() }

    func libraries(force: Bool = false) async throws -> [Library] {
        let client = client
        return try await librariesCache.value(scope: scope, force: force) { try await client.libraries().unwrap() }
    }

    /// La bibliothèque active (choisie, sinon celle par défaut, sinon la première).
    func activeLibrary() async throws -> Library? {
        let all = try await libraries()
        let chosen = store.session.libraryId
        return all.first { $0.id == chosen } ?? all.first { $0.isDefault } ?? all.first
    }

    func libraryId() async throws -> Int64 {
        guard let lib = try await activeLibrary() else { throw ApiError.server(String(localized: "Aucune bibliothèque sur ce profil")) }
        return lib.id
    }

    // MARK: - Albums, artistes, morceaux

    func albums(force: Bool = false) async throws -> [Album] {
        let lib = try await libraryId()
        let client = client
        return try await albumsCache.value(scope: "\(scope)|\(lib)", force: force) { try await client.albums(library: lib).unwrap() }
    }

    func recentlyAdded(limit: Int = 24) async throws -> [Album] {
        try await albums().recentlyAdded(limit: limit)
    }

    func album(library: Int64, id: String) async throws -> (Album, [Track]) {
        async let album = client.album(library: library, id: id).unwrap()
        async let tracks = client.albumTracks(library: library, id: id).unwrap()
        return (try await album, inLibrary(try await tracks, library))
    }

    func artists(force: Bool = false) async throws -> [Artist] {
        let lib = try await libraryId()
        let client = client
        return try await artistsCache.value(scope: "\(scope)|\(lib)", force: force) { try await client.artists(library: lib).unwrap() }
    }

    /// L'artiste seul (nom, portrait), sans ses morceaux ni ses albums.
    func artist(library: Int64, id: String) async throws -> Artist { try await client.artist(library: library, id: id).unwrap() }

    func artistPage(library: Int64, id: String) async throws -> ArtistPage {
        let client = client
        async let artist = client.artist(library: library, id: id).unwrap()
        async let tracks = client.artistTracks(library: library, id: id).unwrap().tracks
        async let albums = client.artistAlbums(library: library, id: id).unwrap()
        async let similar = (try? await client.similarArtists(library: library, id: id).unwrap()) ?? []
        let all = inLibrary(try await tracks, library)
        let allAlbums = try await albums.sorted { ($0.year ?? 0) > ($1.year ?? 0) }
        let top = all.sorted {
            $0.playCount != $1.playCount ? $0.playCount > $1.playCount : ($0.rating ?? 0) > ($1.rating ?? 0)
        }
        return ArtistPage(
            artist: try await artist,
            topTracks: Array(top.prefix(10)),
            albums: allAlbums.filter { !$0.participation },
            appearsOn: allAlbums.filter(\.participation),
            similar: await similar,
            allTracks: all
        )
    }

    /// Cherche en ligne le portrait d'un artiste qui n'en a pas ; rend le nouveau chemin s'il a changé.
    func fetchArtistPortrait(library: Int64, artist: Artist) async -> String? {
        _ = try? await client.fetchArtistPortrait(id: artist.id, ArtistFetchRequest(name: artist.name, libraryId: library))
        guard let path = try? await self.artist(library: library, id: artist.id).thumbnailPath, path != artist.thumbnailPath else { return nil }
        return path
    }

    func setArtistPinned(library: Int64, id: String, pinned: Bool) async throws {
        if pinned { try await client.pinArtist(library: library, id: id).requireValid() }
        else { try await client.unpinArtist(library: library, id: id).requireValid() }
        pinsVersion += 1
    }

    /// Les épinglés de la bibliothèque active ; une liste vide si on ne peut pas les lire.
    func pins() async -> [LibraryPin] {
        guard let lib = try? await libraryId() else { return [] }
        return await pins(library: lib)
    }

    func pins(library: Int64) async -> [LibraryPin] {
        (try? await client.pins(library: library).unwrap()) ?? []
    }

    func tracksPage(offset: Int, limit: Int = 100, sortBy: String = "title", sortDir: String = "asc") async throws -> PaginatedTracks {
        let lib = try await libraryId()
        let page = try await client.tracks(library: lib, offset: offset, limit: limit, sortBy: sortBy, sortDir: sortDir).unwrap()
        return PaginatedTracks(tracks: inLibrary(page.tracks, lib), total: page.total)
    }

    func track(library: Int64, id: String) async throws -> Track {
        var t = try await client.track(library: library, id: id).unwrap()
        t.libraryId = library
        return t
    }

    func tracksByPaths(_ paths: [String]) async throws -> [Track] {
        if paths.isEmpty { return [] }
        do {
            let lib = try await libraryId()
            return try await client.tracksByPaths(PathsRequest(paths: paths)).unwrap().map { t in
                var t = t; t.libraryId = t.libraryId ?? lib; return t
            }
        } catch where error.isNetwork {
            // Hors ligne : les morceaux de la dernière file de lecture gardée sur l'iPhone
            let offline = offline
            let saved = await Task.detached(priority: .userInitiated) { offline.queue() }.value
            let known = Dictionary(saved.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
            let found = paths.compactMap { known[$0] }
            if found.isEmpty { throw error }
            return found
        }
    }

    /// Les morceaux de `paths`, dans leur ordre : un même chemin peut y revenir plusieurs fois,
    /// alors que le serveur ne le rend qu'une fois. Un chemin introuvable est sauté. `bySuffix` : un
    /// chemin peut aussi finir par celui du morceau (la file d'un lecteur du réseau).
    func tracksInOrder(_ paths: [String], bySuffix: Bool = false) async throws -> [Track] {
        var seen = Set<String>()
        let found = try await tracksByPaths(paths.filter { seen.insert($0).inserted })
        let byPath = Dictionary(found.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        return paths.compactMap { p in byPath[p] ?? (bySuffix ? found.first { p.hasSuffix($0.path) } : nil) }
    }

    func genres() async throws -> [Genre] { try await client.genres(library: try await libraryId()).unwrap() }

    func genreTracks(_ genre: String) async throws -> [Track] {
        let lib = try await libraryId()
        return inLibrary(try await client.genreTracks(library: lib, genre: genre).unwrap(), lib)
    }

    func search(_ q: String) async throws -> [SearchResult] { try await client.search(q).unwrap() }

    // MARK: - Mix

    func mixGenres() async -> [GenreMix] {
        guard let lib = try? await libraryId() else { return [] }
        return (try? await client.mixGenres(library: lib).unwrap()) ?? []
    }

    /// Oublie les tirages : les prochains seront refaits (« Nouveaux tirages »), même si un tirage
    /// partait à l'instant (il sert encore à qui l'attend, mais n'est pas gardé).
    func forgetMixes() {
        mixDraws.forget()
        mixGeneration += 1
        mixCache.removeAll()
    }

    /// Le tirage d'un mix, gardé jusqu'au prochain « Nouveau tirage ». « perso » : un de vos mix
    /// (`playlist`), que le serveur retire à chaque demande.
    func mix(kind: String, genre: String? = nil, decade: Int? = nil, fresh: Bool = false, playlist: Int64? = nil) async throws -> [Track] {
        let lib = try await libraryId()
        // Finit par l'identifiant de la playlist : `saveMix` oublie ainsi les tirages d'un mix modifié
        let key = "\(scope):\(lib):\(kind):\(genre ?? "null"):\(decade.map(String.init) ?? "null"):\(playlist.map(String.init) ?? "null")"
        if !fresh, let cached = mixCache[key] { return cached }
        // « Nouveau tirage » : pas le tirage déjà en route, qui serait le même
        if fresh { mixDraws.forget(key) }
        let client = client
        let generation = mixGeneration
        return try await mixDraws.run(key) { [self] in
            let tracks: [Track]
            if kind == "perso", let playlist {
                tracks = try await client.playlistTracks(playlist).unwrap()
                rememberLikes(tracks)
            } else {
                tracks = inLibrary(try await client.mix(library: lib, kind: kind, genre: genre, decade: decade).unwrap(), lib)
            }
            if generation == mixGeneration { mixCache[key] = tracks }
            return tracks
        }
    }

    /// Vos mix : les playlists auto marquées « mix ».
    func customMixes() async throws -> [Playlist] { try await client.playlists().unwrap().filter(\.isMix) }

    func smartVocabulary() async throws -> SmartVocabulary { try await client.smartVocabulary().unwrap() }

    func mixRules(_ id: Int64) async throws -> SmartRules { try await client.smartRules(id).unwrap() }

    /// Combien de titres suivent ces règles (tous, sans tirage).
    func countRules(_ rules: SmartRules) async throws -> Int64 {
        var r = rules
        r.limit = nil
        return try await client.smartCount(SmartRulesBody(rules: r)).unwrap()
    }

    /// Les premiers titres d'un tirage d'essai, complets (pochette, lecture).
    func previewRules(_ rules: SmartRules, count: Int = 5) async throws -> [Track] {
        let rows = try await client.smartPreview(SmartRulesBody(rules: rules)).unwrap()
        return try await tracksInOrder(Array(rows.map(\.path).prefix(count)))
    }

    /// Crée (sans `id`) ou modifie un mix ; rend son identifiant.
    @discardableResult
    func saveMix(id: Int64?, name: String, color: String, rules: SmartRules) async throws -> Int64? {
        let body = SmartPlaylistRequest(name: name, color: color, icon: "music", rules: rules)
        let res = if let id { try await client.updateSmart(id, body) } else { try await client.createSmart(body) }
        try res.requireValid(String(localized: "Mix refusé", comment: "Erreur : le serveur a refusé d'enregistrer le mix"))
        playlistsVersion += 1
        if let id { mixCache = mixCache.filter { !$0.key.hasSuffix(":\(id)") } }
        return id ?? res.data?.idValue
    }

    // MARK: - Playlists et favoris

    /// Les playlists (vos mix sont à part, dans l'onglet Mix).
    func playlists() async throws -> [Playlist] { try await client.playlists().unwrap().filter { !$0.isMix } }

    func collectionCovers() async -> [String: [String]] {
        guard let list = try? await client.collectionCovers().unwrap() else { return [:] }
        return Dictionary(list.map { ($0.key, $0.covers) }, uniquingKeysWith: { a, _ in a })
    }

    func playlist(_ id: Int64) async throws -> (Playlist, [Track]) {
        async let p = client.playlist(id).unwrap()
        async let t = client.playlistTracks(id).unwrap()
        let tracks = try await t
        rememberLikes(tracks)
        return (try await p, tracks)
    }

    func likedTracks() async throws -> [Track] {
        let tracks = try await client.likedTracks().unwrap()
        liked = Set(tracks.map(\.path))
        return tracks
    }

    func refreshLikes() async { _ = try? await likedTracks() }

    func isLiked(_ track: Track) -> Bool { liked.contains(track.path) }

    func setLiked(_ track: Track, _ value: Bool) async throws {
        if value { liked.insert(track.path) } else { liked.remove(track.path) }
        do {
            if value { try await client.like(PathRequest(path: track.path)).requireValid() }
            else { try await client.unlike(PathRequest(path: track.path)).requireValid() }
        } catch {
            if value { liked.remove(track.path) } else { liked.insert(track.path) }
            throw error
        }
    }

    private func rememberLikes(_ tracks: [Track]) {
        let fav = tracks.filter(\.favorite).map(\.path)
        if !fav.isEmpty { liked.formUnion(fav) }
    }

    @discardableResult
    func createPlaylist(name: String) async throws -> Int64? {
        let res = try await client.createPlaylist(PlaylistRequest(name: name, color: "#10b981", icon: "music")).unwrap()
        playlistsVersion += 1
        return res.idValue
    }

    /// Ajoute `tracks` à la playlist, dans l'ordre. Le serveur n'ajoute qu'un titre par requête ; les
    /// listes ne se relisent qu'une fois, à la fin (même si un ajout échoue en route).
    func addToPlaylist(_ playlistId: Int64, tracks: [Track]) async throws {
        var added = 0
        defer { if added > 0 { playlistsVersion += 1 } }
        for track in tracks {
            try await client.addToPlaylist(playlistId, PlaylistTrackRequest(trackId: track.id)).requireValid()
            added += 1
        }
    }

    /// Retire de la playlist le titre à la position `index` (ou, à défaut, sa première occurrence).
    func removeFromPlaylist(_ playlistId: Int64, track: Track, index: Int) async throws {
        let items = try await client.playlistItems(playlistId).unwrap().sorted { $0.sortIndex < $1.sortIndex }
        func same(_ i: PlaylistItem) -> Bool { i.path == track.path || i.trackId == track.id }
        let item = (items.indices.contains(index) && same(items[index])) ? items[index] : items.first(where: same)
        guard let item else { throw ApiError.server(String(localized: "Titre introuvable dans la playlist", comment: "Titre = morceau de musique")) }
        try await client.deletePlaylistItem(item.itemId).requireValid()
        playlistsVersion += 1
    }

    func updatePlaylist(_ id: Int64, name: String, description: String?, color: String, icon: String) async throws {
        let desc = description?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? description : nil
        try await client.updatePlaylist(id, PlaylistUpdate(name: name, description: desc, color: color, icon: icon.isEmpty ? "lucide:list-music" : icon)).requireValid()
        playlistsVersion += 1
    }

    func setPlaylistPinned(_ id: Int64, pinned: Bool) async throws {
        try await client.setPlaylistPinned(id, PinnedRequest(pinned: pinned)).requireValid()
        playlistsVersion += 1
    }

    func deletePlaylist(_ id: Int64) async throws {
        try await client.deletePlaylist(id).requireValid(String(localized: "Suppression refusée"))
        playlistsVersion += 1
    }

    // MARK: - Écoute

    /// Les écoutes récentes ; sans réseau, les dernières gardées sur l'iPhone.
    func recent() async throws -> [RecentFile] {
        let offline = offline
        // Gardée pour le profil qui l'a demandée, même si on en change pendant la requête
        let profil = store.current.profilId
        do {
            let list = try await client.recent().unwrap()
            Task.detached(priority: .utility) { offline.saveRecent(list, profil: profil) }
            return list
        } catch {
            if error.isCancellation { throw error }
            return await Task.detached(priority: .userInitiated) { offline.recent() }.value
        }
    }

    func reportStarted(_ track: Track) async { _ = try? await client.addRecent(PathRequest(path: track.path)) }
    func reportPlayed(_ track: Track) async { _ = try? await client.markPlayed(PathRequest(path: track.path)) }

    /// Suivi d'écoute (ListenBrainz, Last.fm) : le serveur ne fait rien si aucun service n'est relié.
    func scrobbleNowPlaying(_ track: Track) async { _ = try? await client.scrobbleNowPlaying(PathRequest(path: track.path)) }
    func scrobbleListen(_ track: Track, startedAt: Int64) async {
        _ = try? await client.scrobbleListen(ListenRequest(path: track.path, listenedAt: startedAt))
    }

    func lyrics(path: String) async -> Lyrics? { try? await client.lyrics(path: path).data }

    /// Tags du fichier et infos disque, lus en parallèle ; chacun peut manquer sans gêner l'autre.
    func trackDetails(path: String) async -> TrackDetails {
        let client = client
        async let tags = try? await client.fileTags(path: path).data
        async let file = try? await client.fileInfo(path: path).data
        return TrackDetails(tags: await tags ?? nil, file: await file ?? nil)
    }

    // MARK: - Dossiers

    /// Le contenu d'un dossier ; sans chemin, la racine : le dossier importé s'il n'y en a qu'un,
    /// sinon la liste des dossiers importés. Les fichiers deviennent des morceaux de la bibliothèque.
    func folder(_ path: String?) async throws -> FolderView {
        let lib = try await libraryId()
        let dirs = try await client.libraryDirs(library: lib).unwrap()
        let root = dirs.count == 1 ? dirs[0].path : nil
        guard let target = path ?? root else {
            return FolderView(
                libraryId: lib, roots: dirs.map(\.path), path: nil,
                folders: dirs.map { DirEntry(name: $0.name, path: $0.path, isDir: true, preview: FolderPreview(trackCount: $0.totalFiles)) },
                tracks: []
            )
        }
        let entries = try await client.folder(library: lib, path: target).unwrap()
        let files = entries.filter { !$0.isDir }.map(\.path)
        return FolderView(libraryId: lib, roots: dirs.map(\.path), path: target, folders: entries.filter(\.isDir), tracks: try await tracksInOrder(files))
    }

    /// Tous les morceaux sous un dossier, sous-dossiers compris.
    func folderTracks(_ path: String) async throws -> [Track] {
        let lib = try await libraryId()
        return try await client.folderTracks(library: lib, path: path).unwrap().map { t in var t = t; t.libraryId = lib; return t }
    }

    // MARK: - Réglages

    func sessions() async throws -> [DeviceSession] { try await client.sessions().unwrap() }
    func revokeSession(_ id: String) async throws { try await client.revokeSession(id).requireValid() }
    func twoFactor() async throws -> TwoFactorStatus { try await client.twoFactor().unwrap() }
    func changePassword(current: String, password: String) async throws {
        try await client.changePassword(ChangePasswordRequest(currentPassword: current, password: password)).requireValid()
    }

    func scrobbleState() async throws -> ScrobbleState { try await client.scrobbleState().unwrap() }
    func listenbrainzConnect(_ token: String) async throws {
        try await client.listenbrainzConnect(TokenRequest(token: token.trimmingCharacters(in: .whitespacesAndNewlines))).requireValid()
    }
    func listenbrainzDisconnect() async throws { try await client.listenbrainzDisconnect().requireValid() }
    func listenbrainzNowPlaying(_ on: Bool) async throws { try await client.listenbrainzNowPlaying(ToggleRequest(on: on)).requireValid() }
    func lastfmBegin() async throws -> String { try await client.lastfmBegin(LastfmBeginRequest()).unwrap() }
    /// Le nom du compte Last.fm une fois l'autorisation donnée, nil tant qu'elle ne l'est pas.
    func lastfmFinish() async throws -> String? { try await client.lastfmFinish().data }
    func lastfmCancel() async { _ = try? await client.lastfmCancel() }
    func lastfmDisconnect() async throws { try await client.lastfmDisconnect().requireValid() }
    func lastfmNowPlaying(_ on: Bool) async throws { try await client.lastfmNowPlaying(ToggleRequest(on: on)).requireValid() }

    func libraryStats() async throws -> (LibraryStats, String?) {
        let lib = try await libraryId()
        let client = client
        async let stats = client.libraryStats(library: lib).unwrap()
        async let scan = try? await client.lastScan(library: lib).data
        return (try await stats, await scan ?? nil)
    }
}
