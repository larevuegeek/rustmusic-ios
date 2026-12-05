import Foundation
import Synchronization

/// Le serveur de démonstration, dans l'app : il répond aux requêtes adressées à `host` comme le
/// ferait RustMusic Server, à partir du `DemoCatalog`. Les pochettes viennent de
/// `DemoLibrary.xcassets`, la musique est composée à la volée (`DemoSong`). Aucune requête ne
/// quitte l'app : `DemoURLProtocol` les intercepte dans chaque session réseau.
///
/// Ce qu'on fait pendant la démo (titres aimés, playlists, écoutes) vit en mémoire et repart de
/// zéro au lancement suivant. Port de `DemoServer.kt` (Android) : mêmes réponses.
nonisolated final class DemoServer: Sendable {
    /// L'adresse du serveur de démo : jamais résolue, chaque requête reste dans l'app.
    static let host = "demo.rustmusic.invalid"
    static let url = "http://\(host)"

    /// Le profil de la démo. Ce que l'app garde sur le téléphone (file de lecture, écoutes
    /// récentes) est rangé par numéro de profil : un numéro qu'aucun vrai serveur ne donne, pour
    /// que la démo ne reprenne jamais la file d'une vraie session, ni l'inverse.
    static let profilId: Int64 = 990_001

    static let shared = DemoServer()

    /// La requête s'adresse-t-elle au serveur de démo ?
    static func serves(_ url: URL?) -> Bool { url?.host() == host }

    /// Créé à la première requête : la démo ne coûte rien à qui ne s'en sert pas.
    private let state = Mutex<DemoState?>(nil)

    func reply(to request: DemoRequest) -> DemoReply {
        state.withLock { state in
            if state == nil {
                guard let catalog = DemoCatalog.bundled() else { return .error(500, "demo catalog") }
                state = DemoState(catalog: catalog)
            }
            guard request.isApi else { return .missing }
            do {
                return try state!.route(request)
            } catch {
                return .error(500, String(describing: error))
            }
        }
    }
}

// MARK: - Requêtes et réponses

nonisolated struct DemoRequest: Sendable {
    var method: String
    /// L'adresse commence par `api/` (sinon : 404).
    var isApi: Bool
    /// Les segments après `api/`.
    var path: [String]
    var query: [String: String]
    var body: Data?
    var range: String?

    init(method: String, url: URL, body: Data?, range: String?) {
        self.method = method
        let segments = url.pathComponents.filter { $0 != "/" }
        isApi = segments.first == "api"
        path = Array(segments.dropFirst())
        query = Dictionary(
            (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).compactMap { item in item.value.map { (item.name, $0) } },
            uniquingKeysWith: { a, _ in a }
        )
        self.body = body
        self.range = range
    }

    var isGet: Bool { method == "GET" }

    /// Le corps JSON de la requête, en objet.
    func json() throws -> [String: Any] {
        guard let body, !body.isEmpty else { return [:] }
        guard let object = try JSONSerialization.jsonObject(with: body) as? [String: Any] else { throw DemoError.badBody }
        return object
    }

    func string(_ key: String) throws -> String? { try json()[key] as? String }
}

nonisolated enum DemoError: Error { case badBody }

nonisolated struct DemoReply: Sendable {
    var status: Int
    var headers: [String: String]
    var body: Body

    enum Body: Sendable {
        case data(Data)
        /// Une plage du fichier WAV d'un morceau, calculée au fil de la lecture.
        case song(DemoSong, from: Int64, until: Int64)
    }

    /// `{ valid: true, data }`.
    static func ok(_ data: Any) -> DemoReply { envelope(200, ["valid": true, "data": data]) }

    static func ok(_ object: [String: Any]) -> DemoReply { ok(object as Any) }

    static func ok(_ list: [[String: Any]]) -> DemoReply { ok(list as Any) }

    /// `{ valid: true, data: null }`.
    static let done = ok(NSNull())

    static func error(_ status: Int, _ message: String) -> DemoReply {
        envelope(status, ["valid": false, "data": NSNull(), "errors": ["demo": message]])
    }

    static let missing = error(404, "not found")

    private static func envelope(_ status: Int, _ object: [String: Any]) -> DemoReply {
        // Un objet que JSONSerialization refuse ferait planter l'app : on le vérifie avant
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes])
        else { return error(500, "demo json") }
        return DemoReply(status: status, headers: ["Content-Type": "application/json; charset=utf-8"], body: .data(data))
    }
}

// MARK: - État de la démo

/// Un objet JSON. Les valeurs nil sont retirées (`compact`), comme les champs absents du serveur.
private typealias JSON = [String: Any]

private nonisolated func compact(_ fields: KeyValuePairs<String, Any?>) -> JSON {
    var out = JSON()
    for (key, value) in fields { if let value { out[key] = value } }
    return out
}

private nonisolated struct DemoPlaylist {
    let id: Int64
    var name: String
    var description: String?
    var color: String
    var icon: String
    /// (identifiant de l'entrée, identifiant du morceau).
    var items: [(item: Int64, track: String)] = []
    var pinned = true
    var rules: SmartRules?
    var isMix = false
}

private nonisolated struct Recent {
    let trackId: String
    var at: Date
    var position: Double
}

private nonisolated struct DemoState {
    let catalog: DemoCatalog
    var plays: [String: Int64] = [:]
    /// Chemins aimés, du plus ancien au plus récent.
    var liked: [String] = []
    var recents: [Recent] = []
    var playlists: [DemoPlaylist] = []
    var pinnedArtists: [String] = []
    var nextId: Int64 = 100
    /// Les derniers morceaux composés (une lecture en demande plusieurs plages).
    var songs: [(id: String, song: DemoSong)] = []

    init(catalog: DemoCatalog, now: Date = .now) {
        self.catalog = catalog
        for t in catalog.tracks { plays[t.id] = t.plays }
        liked = catalog.file.liked.compactMap { catalog.byRef[$0]?.path }
        for (k, ref) in catalog.file.recent.enumerated() {
            guard let track = catalog.byRef[ref] else { continue }
            // Le premier : en cours d'écoute (« Reprendre l'écoute ») ; les autres, finis
            let position = k == 0 ? track.duration * 0.35 : 0
            recents.append(Recent(trackId: track.id, at: now.addingTimeInterval(-Double(20 + k * 95) * 60), position: position))
        }
        for p in catalog.file.playlists {
            var playlist = DemoPlaylist(id: p.id, name: p.name, color: p.color, icon: p.icon)
            for ref in p.tracks {
                guard let track = catalog.byRef[ref] else { continue }
                playlist.items.append((nextId, track.id))
                nextId += 1
            }
            playlists.append(playlist)
        }
        pinnedArtists = catalog.file.pinnedArtists
    }

    // MARK: Routes

    mutating func route(_ r: DemoRequest) throws -> DemoReply {
        let p = r.path
        switch true {
        // Flux et images
        case p.count == 2 && p[0] == "stream": return stream(p[1], range: r.range)
        case p == ["covers"]: return cover(r.query["path"])

        // Serveur et compte
        case p == ["server"]:
            return .ok(["product": "rustmusic-server", "name": Self.serverName, "id": "demo", "api": 1, "installed": true, "version": "demo"])
        case p.first == "auth" && ["login", "pairing", "2fa"].contains(p[safe: 1] ?? "") && r.method == "POST":
            return .ok(["two_factor": false, "session": Self.session])
        case p == ["auth", "refresh"]: return .ok(Self.session)
        case p == ["auth", "logout"]: return .done
        case p == ["auth", "sessions"] && r.isGet:
            let now = Self.iso(.now)
            return .ok([["id": "demo", "client_type": "mobile", "client_name": ApiClient.deviceName, "current": true, "created_at": now, "last_used_at": now]])
        case p == ["auth", "2fa"]: return .ok(["enabled": false, "recovery_codes_left": 0])
        case p == ["account", "me"]:
            let name = String(localized: "Invité", comment: "Mode démo : le nom du compte et du profil de démonstration")
            return .ok([
                "user": ["id": "demo", "username": "demo", "display_name": name],
                "profils": [["id": DemoServer.profilId, "name": name, "color": "#22c55e", "is_active": true] as JSON],
            ])

        // Bibliothèque
        case p == ["libraries"]:
            return .ok([[
                "id": catalog.libraryId, "name": Self.libraryName, "total_tracks": catalog.tracks.count,
                "total_albums": catalog.albums.count, "total_artists": catalog.artists.count, "is_default": true,
            ]])
        case p == ["libraries", "search"]: return .ok(search(r.query["q"] ?? "", limit: r.query["limit"].flatMap { Int($0) } ?? 40))
        case p == ["libraries", "sidebar", "covers"]:
            return .ok(playlists.map { pl in ["key": "playlist:\(pl.id)", "covers": Array(tracks(of: pl).map(\.cover).uniqued().prefix(4))] as JSON })
        case p == ["libraries", "played"]:
            if let track = try r.string("path").flatMap(track(path:)) { plays[track.id, default: 0] += 1 }
            return .done
        case p == ["libraries", "file-tags"]:
            guard let t = track(path: r.query["path"] ?? "") else { return .ok([:]) }
            return .ok(["filename": t.filename, "size": t.fileSize])
        case p.first == "libraries" && p.count >= 3: return try library(Array(p.dropFirst(2)), r)

        // Écoute
        case p == ["playback", "recent"] && r.isGet:
            return .ok(recents.sorted { $0.at > $1.at }.enumerated().compactMap { k, recent in recentJSON(Int64(k + 1), recent) })
        case p == ["playback", "recent"]:
            if let path = try r.string("path") { touchRecent(path) }
            return .done
        case p == ["playback", "tracks"]:
            let paths = try r.json()["paths"] as? [String] ?? []
            return .ok(paths.compactMap { track(path: $0).map(json) })
        case p == ["tags"]:
            guard let t = track(path: r.query["path"] ?? "") else { return .ok([:]) }
            return .ok(["album_artist": t.artist, "year": String(t.year), "total_tracks": catalog.tracks.count { $0.albumId == t.albumId }, "total_discs": 1])
        case p == ["tags", "lyrics"]: return .done

        // Playlists
        case p.first == "playlists": return try playlistsRoute(Array(p.dropFirst()), r)

        // Suivi d'écoute, lecteurs du réseau : rien à relier dans la démo
        case p == ["scrobble"]: return .ok(["lastfm_builtin_key": false])
        case p.first == "scrobble" && ["now-playing", "listen"].contains(p[safe: 1] ?? ""): return .done
        case p.first == "scrobble" || p == ["auth", "password"]:
            return .error(200, String(localized: "Indisponible en mode démo", comment: "Mode démo : action qui demande un vrai serveur (mot de passe, suivi d'écoute)"))
        case p == ["network", "settings"] && r.isGet: return .ok(["upnp": false, "airplay": false, "amp": false])
        case p == ["network", "devices"]: return .ok([Any]())
        case p.first == "network": return .ok(["player": [:] as JSON])

        case r.isGet: return .missing
        default: return .done
        }
    }

    private mutating func library(_ p: [String], _ r: DemoRequest) throws -> DemoReply {
        let q = r.query
        let all = catalog.tracks
        switch true {
        case p == ["tracks"]:
            var list = all
            if q["favorites"] == "true" { list = list.filter { liked.contains($0.path) } }
            if let genre = q["genre"] { list = list.filter { $0.genre == genre } }
            switch q["sort_by"] {
            case "artist": list.sort { Self.norm($0.artist) < Self.norm($1.artist) }
            case "album": list.sort { Self.norm($0.album) < Self.norm($1.album) }
            case "year": list.sort { $0.year < $1.year }
            case "duration": list.sort { $0.duration < $1.duration }
            case "play_count": list.sort { plays[$0.id, default: 0] < plays[$1.id, default: 0] }
            default: list.sort { Self.norm($0.title) < Self.norm($1.title) }
            }
            if q["sort_dir"] == "desc" { list.reverse() }
            let offset = q["offset"].flatMap { Int($0) } ?? 0
            let limit = q["limit"].flatMap { Int($0) } ?? 100
            return .ok(["tracks": list.dropFirst(offset).prefix(limit).map(json), "total": list.count])
        case p.count == 2 && p[0] == "tracks":
            return all.first { $0.id == p[1] }.map { .ok(json($0)) } ?? .missing
        case p == ["albums"]: return .ok(catalog.albums.map(json))
        case p.count == 2 && p[0] == "albums":
            return catalog.albums.first { $0.id == p[1] }.map { .ok(json($0)) } ?? .missing
        case p.count == 3 && p[0] == "albums" && p[2] == "tracks": return .ok(all.filter { $0.albumId == p[1] }.map(json))
        case p == ["artists"]: return .ok(catalog.artists.map(json))
        case p.count == 2 && p[0] == "artists":
            return catalog.artists.first { $0.id == p[1] }.map { .ok(json($0)) } ?? .missing
        case p.count == 2 && p[0] == "artist-tracks":
            let list = all.filter { $0.artistId == p[1] }.sorted { plays[$0.id, default: 0] > plays[$1.id, default: 0] }
            return .ok(["tracks": list.map(json), "total": list.count])
        case p.count == 2 && p[0] == "artist-albums":
            return .ok(catalog.albums.filter { $0.artistId == p[1] }.sorted { $0.year > $1.year }.map(json))
        case p.count == 2 && p[0] == "artist-similar":
            let similar = catalog.artists.first { $0.id == p[1] }?.similar ?? []
            return .ok(catalog.artists.filter { similar.contains($0.id) }.map(json))
        case p.count == 3 && p[0] == "pins" && p[1] == "artists":
            if r.method == "DELETE" { pinnedArtists.removeAll { $0 == p[2] } } else if !pinnedArtists.contains(p[2]) { pinnedArtists.append(p[2]) }
            return .done
        case p == ["pins"]:
            return .ok(pinnedArtists.compactMap { id in
                catalog.artists.first { $0.id == id }.map { ["kind": "artist", "id": $0.id, "title": $0.name, "cover": $0.image] as JSON }
            })
        case p == ["genres"]:
            return .ok(Dictionary(grouping: catalog.albums, by: \.genre).sorted { $0.key < $1.key }.map { name, albums in
                ["name": name, "total_albums": albums.count, "total_tracks": albums.reduce(0) { $0 + $1.trackCount },
                 "covers": albums.map(\.cover), "top_artists": albums.map(\.artist).uniqued()] as JSON
            })
        case p == ["genre-tracks"]: return .ok(all.filter { $0.genre == q["genre"] }.map(json))
        case p == ["mix-genres"]:
            return .ok(Dictionary(grouping: all, by: \.genre).sorted { $0.key < $1.key }.map { name, list in
                ["nom": name, "titres": list.count, "artistes": Set(list.map(\.artistId)).count] as JSON
            })
        case p == ["mix"]:
            let limit = q["limit"].flatMap { Int($0) } ?? 60
            let list: [DemoTrack] = switch q["kind"] {
            case "oublies": Array(all.sorted { plays[$0.id, default: 0] < plays[$1.id, default: 0] }.prefix(12)).shuffled()
            case "hires": all.filter { $0.bits > 16 || $0.rate > 48_000 }.shuffled()
            case "genre": all.filter { $0.genre == q["genre"] }.shuffled()
            case "decennie": q["decade"].flatMap { Int($0) }.map { d in all.filter { $0.year / 10 * 10 == d } }?.shuffled() ?? []
            default: all.shuffled()
            }
            return .ok(list.prefix(limit).map(json))
        case p == ["stats"]:
            return .ok([
                "total_tracks": all.count, "total_albums": catalog.albums.count, "total_artists": catalog.artists.count,
                "total_genres": Set(all.map(\.genre)).count, "total_duration_sec": all.reduce(0) { $0 + $1.duration },
                "total_size_bytes": all.reduce(0) { $0 + $1.fileSize }, "total_play_count": plays.values.reduce(0, +),
                "formats": [["name": "WAV", "count": all.count] as JSON],
            ])
        case p == ["last-scan"]: return .ok(Self.iso(Date.now.addingTimeInterval(-86_400)))
        case p == ["dirs"]:
            return .ok([["id": "1", "path": DemoCatalog.root, "name": Self.libraryName, "total_files": all.count]])
        case p == ["folders"]: return .ok(folder(q["path"] ?? DemoCatalog.root))
        case p == ["folder-tracks"]:
            let dir = (q["path"] ?? "").trimmingTrailing("/")
            return .ok(all.filter { $0.path.hasPrefix(dir + "/") }.map(json))
        case r.isGet: return .missing
        default: return .done
        }
    }

    private mutating func playlistsRoute(_ p: [String], _ r: DemoRequest) throws -> DemoReply {
        let method = r.method
        func index(_ id: String) -> Int? { Int64(id).flatMap { n in playlists.firstIndex { $0.id == n } } }
        switch true {
        case p.isEmpty && r.isGet: return .ok(playlists.map(json))
        case p.isEmpty:
            let body = try r.json()
            let playlist = DemoPlaylist(
                id: nextId, name: (body["name"] as? String ?? "").trimmingCharacters(in: .whitespaces),
                description: body["description"] as? String, color: body["color"] as? String ?? "#10b981", icon: body["icon"] as? String ?? ""
            )
            nextId += 1
            playlists.append(playlist)
            return .ok(["id": playlist.id])
        case p == ["liked", "tracks"]: return .ok(liked.reversed().compactMap { track(path: $0).map(json) })
        case p == ["liked"]:
            if let path = try r.string("path"), !liked.contains(path) { liked.append(path) }
            return .done
        case p == ["liked", "remove"]:
            if let path = try r.string("path") { liked.removeAll { $0 == path } }
            return .done
        case p.count == 2 && p[0] == "items" && method == "DELETE":
            let item = Int64(p[1])
            for k in playlists.indices { playlists[k].items.removeAll { $0.item == item } }
            return .done
        case p == ["smart", "vocabulary"]: return .ok(Self.vocabulary)
        case p == ["smart", "count"]:
            var rules = try smartRules(r.json()["rules"])
            rules.limit = nil
            return .ok(evaluate(rules).count)
        case p == ["smart", "preview"]: return .ok(try evaluate(smartRules(r.json()["rules"])).map { ["path": $0.path] })
        case p == ["smart"]:
            let body = try r.json()
            var playlist = DemoPlaylist(
                id: nextId, name: (body["name"] as? String ?? "").trimmingCharacters(in: .whitespaces),
                color: body["color"] as? String ?? "#10b981", icon: body["icon"] as? String ?? ""
            )
            playlist.rules = try smartRules(body["rules"])
            playlist.isMix = body["is_mix"] as? Bool ?? true
            nextId += 1
            playlists.append(playlist)
            return .ok(playlist.id)
        case p.count == 2 && p[0] == "smart":
            let body = try r.json()
            if let k = index(p[1]) {
                playlists[k].name = (body["name"] as? String ?? playlists[k].name).trimmingCharacters(in: .whitespaces)
                playlists[k].color = body["color"] as? String ?? playlists[k].color
                playlists[k].icon = body["icon"] as? String ?? playlists[k].icon
                playlists[k].rules = try smartRules(body["rules"])
            }
            return .done
        case p.count == 3 && p[0] == "smart" && p[2] == "rules":
            guard let rules = index(p[1]).flatMap({ playlists[$0].rules }) else { return .missing }
            return .ok(try JSONSerialization.jsonObject(with: AppJSON.encode(rules)))
        case p.count == 1:
            guard let k = index(p[0]) else { return .missing }
            switch method {
            case "GET": return .ok(json(playlists[k]))
            case "PUT":
                let body = try r.json()
                playlists[k].name = (body["name"] as? String ?? playlists[k].name).trimmingCharacters(in: .whitespaces)
                playlists[k].description = body["description"] as? String
                playlists[k].color = body["color"] as? String ?? playlists[k].color
                playlists[k].icon = body["icon"] as? String ?? playlists[k].icon
                return .done
            case "DELETE":
                playlists.remove(at: k)
                return .done
            default: return .done
            }
        case p.count == 2:
            guard let k = index(p[0]) else { return .missing }
            switch p[1] {
            case "tracks" where r.isGet: return .ok(tracks(of: playlists[k]).map(json))
            case "tracks":
                let body = try r.json()
                let byId = (body["track_id"] as? String).flatMap { id in catalog.tracks.first { $0.id == id } }
                if let track = byId ?? (body["path"] as? String).flatMap(track(path:)) {
                    playlists[k].items.append((nextId, track.id))
                    nextId += 1
                }
                return .done
            case "items":
                return .ok(playlists[k].items.enumerated().map { n, entry in
                    compact(["playlist_item_id": entry.item, "sort_index": n, "library_track_id": entry.track,
                             "path": catalog.tracks.first { $0.id == entry.track }?.path])
                })
            case "pinned":
                playlists[k].pinned = try r.json()["pinned"] as? Bool ?? playlists[k].pinned
                return .done
            default: return .missing
            }
        case r.isGet: return .missing
        default: return .done
        }
    }

    // MARK: Données

    private func track(path: String) -> DemoTrack? { catalog.tracks.first { $0.path == path } }

    private func tracks(of playlist: DemoPlaylist) -> [DemoTrack] {
        if let rules = playlist.rules { return evaluate(rules) }
        return playlist.items.compactMap { entry in catalog.tracks.first { $0.id == entry.track } }
    }

    private func json(_ t: DemoTrack) -> JSON {
        [
            "id": t.id, "path": t.path, "title": t.title, "extension": "wav", "artist_id": t.artistId, "album_id": t.albumId,
            "artist": t.artist, "album": t.album, "album_artist": t.artist, "year": String(t.year), "genre": t.genre,
            "track_number": t.number, "duration": t.duration, "bitrate": t.bitrate, "bits_per_sample": t.bits,
            "sample_rate": t.rate, "channels": 2, "audio_format": "WAV", "thumbnail_path": t.cover,
            "play_count": plays[t.id, default: t.plays], "favorite": liked.contains(t.path), "file_size": t.fileSize,
            "library_id": t.libraryId,
        ]
    }

    private func json(_ a: DemoAlbum) -> JSON {
        [
            "id": a.id, "library_id": catalog.libraryId, "title": a.title, "artist_id": a.artistId, "artist": a.artist,
            "year": a.year, "genre": a.genre, "thumbnail_path": a.cover, "total_tracks": a.trackCount,
            "total_duration": a.duration, "max_bits": a.bits, "max_sample_rate": a.rate, "created_at": Self.iso(a.addedAt),
        ]
    }

    private func json(_ a: DemoArtist) -> JSON {
        ["id": a.id, "name": a.name, "total_albums": a.albumCount, "total_tracks": a.trackCount, "total_duration": a.duration, "thumbnail_path": a.image]
    }

    private func json(_ pl: DemoPlaylist) -> JSON {
        let list = tracks(of: pl)
        return compact([
            "id": pl.id, "name": pl.name, "description": pl.description, "color": pl.color, "icon": pl.icon,
            "cover": list.first?.cover, "track_count": list.count, "duration": Int64(list.reduce(0) { $0 + $1.duration }),
            "is_smart": pl.rules != nil, "is_mix": pl.isMix, "pinned": pl.pinned,
        ])
    }

    private func recentJSON(_ id: Int64, _ r: Recent) -> JSON? {
        guard let t = catalog.tracks.first(where: { $0.id == r.trackId }) else { return nil }
        return [
            "id": id, "path": t.path, "last_played_at": Self.iso(r.at), "last_position": r.position, "title": t.title,
            "artist": t.artist, "album": t.album, "duration": t.duration, "thumbnail_path": t.cover,
        ]
    }

    private mutating func touchRecent(_ path: String) {
        guard let track = track(path: path) else { return }
        recents.removeAll { $0.trackId == track.id }
        recents.insert(Recent(trackId: track.id, at: .now, position: 0), at: 0)
        if recents.count > 30 { recents.removeLast(recents.count - 30) }
    }

    private func search(_ text: String, limit: Int) -> [JSON] {
        let needle = Self.norm(text.trimmingCharacters(in: .whitespaces))
        guard !needle.isEmpty else { return [] }
        let lib = catalog.libraryId
        let artists: [JSON] = catalog.artists.filter { Self.norm($0.name).contains(needle) }.map {
            ["id": $0.id, "result_type": "artist", "title": $0.name, "thumbnail_path": $0.image, "library_id": lib]
        }
        let albums: [JSON] = catalog.albums.filter { Self.norm($0.title).contains(needle) || Self.norm($0.artist).contains(needle) }.map {
            ["id": $0.id, "result_type": "album", "title": $0.title, "subtitle": $0.artist, "thumbnail_path": $0.cover, "library_id": lib]
        }
        let tracks: [JSON] = catalog.tracks.filter {
            Self.norm($0.title).contains(needle) || Self.norm($0.artist).contains(needle) || Self.norm($0.album).contains(needle)
        }.map {
            ["id": $0.id, "result_type": "track", "title": $0.title, "subtitle": $0.artist, "thumbnail_path": $0.cover, "path": $0.path, "library_id": lib]
        }
        return Array((artists + albums + tracks).prefix(limit))
    }

    /// La vue Dossiers : artistes, puis albums, puis fichiers.
    private func folder(_ path: String) -> [JSON] {
        let dir = path.trimmingTrailing("/")
        let inside = catalog.tracks.filter { $0.path.hasPrefix(dir + "/") }
        let children = Dictionary(grouping: inside) { t -> String in
            let rest = t.path.dropFirst(dir.count + 1)
            return rest.contains("/") ? String(rest.prefix { $0 != "/" }) : ""
        }
        let folders: [JSON] = children.filter { !$0.key.isEmpty }.sorted { Self.norm($0.key) < Self.norm($1.key) }.map { name, list in
            [
                "name": name, "path": "\(dir)/\(name)", "is_dir": true,
                "preview": [
                    "covers": Array(list.map(\.cover).uniqued().prefix(4)), "track_count": list.count,
                    "album_count": Set(list.map(\.albumId)).count, "best_format": "WAV",
                    "best_bits": list.map(\.bits).max() ?? 16, "best_rate": list.map(\.rate).max() ?? 44_100,
                ] as JSON,
            ]
        }
        let files: [JSON] = inside.filter { ($0.path as NSString).deletingLastPathComponent == dir }.map {
            ["name": $0.filename, "path": $0.path, "is_dir": false, "title": $0.title, "artist": $0.artist,
             "duration": $0.duration, "thumbnail_path": $0.cover, "track_id": $0.id]
        }
        return folders + files
    }

    // MARK: Mix et playlists intelligentes

    private func smartRules(_ object: Any?) throws -> SmartRules {
        guard let object = object as? JSON else { return SmartRules() }
        return try AppJSON.decode(SmartRules.self, from: JSONSerialization.data(withJSONObject: object))
    }

    private func evaluate(_ rules: SmartRules) -> [DemoTrack] {
        var list = catalog.tracks.filter { matches($0, rules.match, rules.rules) }
        if let limit = rules.limit {
            switch limit.sort {
            case nil, "random": list.shuffle()
            case let sort?:
                list.sort { sortKey($0, sort) < sortKey($1, sort) }
                if limit.desc { list.reverse() }
            }
            if let count = limit.count { list = Array(list.prefix(count)) }
        }
        return list
    }

    /// La clé de tri d'un champ : les nombres complétés à gauche, pour se trier en texte.
    private func sortKey(_ t: DemoTrack, _ key: String) -> String {
        guard let v = field(t, key) else { return "" }
        return Double(v).map { String(format: "%015.3f", $0) } ?? Self.norm(v)
    }

    private func matches(_ t: DemoTrack, _ match: String?, _ rules: [SmartRule]) -> Bool {
        if rules.isEmpty { return true }
        let results = rules.map { rule in rule.isGroup ? matches(t, rule.match, rule.rules ?? []) : matches(t, rule) }
        return match == "any" ? results.contains(true) : !results.contains(false)
    }

    private func matches(_ t: DemoTrack, _ rule: SmartRule) -> Bool {
        guard let key = rule.field else { return true }
        let raw = field(t, key)
        let value = Self.norm(raw ?? "")
        let arg = rule.value?.stringValue.map(Self.norm) ?? ""
        let num = raw.flatMap(Double.init)
        let argNum = rule.value?.doubleValue
        func compare(_ op: (Double, Double) -> Bool) -> Bool {
            guard let num, let argNum else { return false }
            return op(num, argNum)
        }
        switch rule.op {
        case "contains": return value.contains(arg)
        case "not_contains": return !value.contains(arg)
        case "is": return value == arg
        case "is_not": return value != arg
        case "starts_with": return value.hasPrefix(arg)
        case "ends_with": return value.hasSuffix(arg)
        case "is_empty": return (raw ?? "").trimmingCharacters(in: .whitespaces).isEmpty
        case "is_not_empty": return !(raw ?? "").trimmingCharacters(in: .whitespaces).isEmpty
        case "eq": return compare(==)
        case "neq": return num == nil || num != argNum
        case "gt": return compare(>)
        case "gte": return compare(>=)
        case "lt": return compare(<)
        case "lte": return compare(<=)
        case "between":
            let bounds = rule.value?.arrayValue?.compactMap(\.doubleValue) ?? []
            guard let num, bounds.count == 2, let lo = bounds.min(), let hi = bounds.max() else { return false }
            return num >= lo && num <= hi
        case "is_true": return raw == "true"
        case "is_false": return raw != "true"
        default: return true
        }
    }

    private func field(_ t: DemoTrack, _ key: String) -> String? {
        switch key {
        case "title": t.title
        case "artist", "album_artist": t.artist
        case "album": t.album
        case "genre": t.genre
        case "year": String(t.year)
        case "audio_format": "WAV"
        case "extension": "wav"
        case "filename": t.filename
        case "path": t.path
        case "duration": String(t.duration)
        case "play_count": String(plays[t.id, default: t.plays])
        case "track_number": String(t.number)
        case "disc_number": "1"
        case "bitrate": String(t.bitrate)
        case "sample_rate": String(t.rate)
        case "bits_per_sample": String(t.bits)
        case "channels": "2"
        case "file_size": String(t.fileSize)
        case "favorite": String(liked.contains(t.path))
        case "is_available": "true"
        default: nil
        }
    }

    // MARK: Musique et images

    private mutating func stream(_ trackId: String, range: String?) -> DemoReply {
        guard let track = catalog.tracks.first(where: { $0.id == trackId }) else { return .missing }
        let song: DemoSong
        if let k = songs.firstIndex(where: { $0.id == trackId }) {
            song = songs.remove(at: k).song
        } else {
            song = track.song()
        }
        songs.append((trackId, song))
        if songs.count > 6 { songs.removeFirst() }

        let total = song.totalBytes
        let bounds = range?.firstMatch(of: /bytes=(\d*)-(\d*)/)
        let from = bounds.flatMap { Int64($0.1) } ?? 0
        let to = min(bounds.flatMap { Int64($0.2) } ?? total - 1, total - 1)
        if from >= total {
            return DemoReply(status: 416, headers: ["Content-Range": "bytes */\(total)"], body: .data(Data()))
        }
        var headers = ["Content-Type": "audio/wav", "Accept-Ranges": "bytes", "Content-Length": String(to - from + 1)]
        if bounds != nil { headers["Content-Range"] = "bytes \(from)-\(to)/\(total)" }
        return DemoReply(status: bounds != nil ? 206 : 200, headers: headers, body: .song(song, from: from, until: to + 1))
    }

    private func cover(_ path: String?) -> DemoReply {
        guard let path, let data = DemoCatalog.image(path) else { return .missing }
        return DemoReply(status: 200, headers: ["Content-Type": "image/jpeg", "Cache-Control": "max-age=31536000"], body: .data(data))
    }

    // MARK: Outils

    private static var serverName: String { String(localized: "Démo RustMusic", comment: "Mode démo : le nom du serveur de démonstration") }

    private static var libraryName: String { String(localized: "Bibliothèque de démo", comment: "Mode démo : le nom de la bibliothèque") }

    private static let session: JSON = ["session_id": "demo", "access_token": "demo", "refresh_token": "demo", "expires_in": 86_400]

    private static func iso(_ date: Date) -> String { date.formatted(.iso8601) }

    /// Comparaison sans casse ni accents.
    static func norm(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    /// Les champs et opérateurs des mix, comme les décrit RustMusic Server (`get_rule_vocabulary`) :
    /// en français, comme lui ; l'app les traduit par leur clé.
    private static let vocabulary: JSON = {
        func ops(_ list: [(String, String, Int)]) -> [JSON] { list.map { ["key": $0.0, "label": $0.1, "arity": $0.2] } }
        let text = ops([
            ("contains", "contient", 1), ("not_contains", "ne contient pas", 1), ("is", "est", 1), ("is_not", "n'est pas", 1),
            ("starts_with", "commence par", 1), ("ends_with", "finit par", 1), ("is_empty", "est vide", 0),
            ("is_not_empty", "n'est pas vide", 0), ("in_top_played", "parmi les N plus écoutés", 1),
        ])
        let number = ops([
            ("eq", "égal à", 1), ("neq", "différent de", 1), ("gt", "supérieur à", 1), ("gte", "au moins", 1),
            ("lt", "inférieur à", 1), ("lte", "au plus", 1), ("between", "entre", 2), ("is_empty", "est vide", 0),
            ("is_not_empty", "n'est pas vide", 0),
        ])
        let date = ops([
            ("before", "avant le", 1), ("after", "après le", 1), ("in_last", "dans les N derniers jours", 1),
            ("not_in_last", "pas depuis N jours", 1), ("is_empty", "est vide", 0), ("is_not_empty", "n'est pas vide", 0),
        ])
        let bool = ops([("is_true", "est vrai", 0), ("is_false", "est faux", 0)])
        func fields(_ kind: String, _ list: [(String, String)]) -> [JSON] { list.map { ["key": $0.0, "kind": kind, "label": $0.1] } }
        return [
            "fields": fields("text", [
                ("title", "Titre"), ("artist", "Artiste"), ("album", "Album"), ("album_artist", "Artiste d'album"), ("genre", "Genre"),
                ("year", "Année"), ("audio_format", "Format"), ("extension", "Extension"), ("filename", "Nom de fichier"), ("path", "Chemin"),
            ]) + fields("number", [
                ("duration", "Durée (s)"), ("rating", "Notation"), ("play_count", "Écoutes"), ("track_number", "N° de piste"),
                ("disc_number", "N° de disque"), ("bitrate", "Débit"), ("sample_rate", "Fréquence"), ("bits_per_sample", "Bits"),
                ("channels", "Canaux"), ("file_size", "Taille"),
            ]) + fields("date", [("created_at", "Date d'ajout"), ("last_played_at", "Dernière écoute")])
                + fields("bool", [("favorite", "Favori"), ("is_available", "Fichier présent")]),
            "operators": ["text": text, "number": number, "date": date, "bool": bool],
        ]
    }()
}

private nonisolated extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
