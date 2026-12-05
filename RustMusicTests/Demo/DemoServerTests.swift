import Foundation
import Testing
@testable import RustMusic

/// Le serveur de démo vu par l'app : ses réponses passent par le vrai client HTTP et se lisent avec
/// les modèles de l'API, comme celles de RustMusic Server.
@MainActor
struct DemoServerTests {
    /// Un client tourné vers le serveur de démo, avec ses préférences et ses caches à part. Aucun
    /// jeton n'est écrit (le trousseau de l'app reste intact) : la démo n'en demande pas.
    private func makeClient() -> (ApiClient, SessionStore) {
        let suite = "rm-demo-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(true, forKey: SessionStore.installedKey)
        let store = SessionStore(defaults: defaults)
        store.update { $0.serverUrl = DemoServer.url; $0.profilId = DemoServer.profilId; $0.libraryId = 1 }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        return (ApiClient(store: store, reach: Reachability(), cacheDir: dir), store)
    }

    /// Une session qui sert la démo, pour les requêtes hors de l'API (flux, pochettes).
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.addDemoServer()
        return URLSession(configuration: config)
    }()

    @Test func `la connexion ouvre un compte à un seul profil`() async throws {
        let (client, _) = makeClient()
        let login = try await client.login(LoginRequest(login: "demo", password: "demo")).unwrap()
        #expect(login.session?.accessToken == "demo")
        let me = try await client.me().unwrap()
        #expect(me.profils.map(\.id) == [DemoServer.profilId])
        #expect(me.profils.first?.name == "Invité")
        let libraries = try await client.libraries().unwrap()
        #expect(libraries.count == 1)
        #expect(libraries.first?.totalTracks == 34)
        #expect(libraries.first?.totalAlbums == 7)
        #expect(libraries.first?.totalArtists == 4)
    }

    @Test func `la bibliothèque se lit avec les modèles de l'API`() async throws {
        let (client, _) = makeClient()
        let page = try await client.tracks(library: 1, offset: 0, limit: 10, sortBy: "title").unwrap()
        #expect(page.total == 34)
        #expect(page.tracks.count == 10)
        #expect(page.tracks.map(\.title) == page.tracks.map(\.title).sorted { folded($0) < folded($1) })

        let albums = try await client.albums(library: 1).unwrap()
        let etudes = try #require(albums.first { $0.id == "etudes-pour-un-dimanche" })
        #expect(etudes.maxBits == 24 && etudes.maxSampleRate == 48_000)
        #expect(etudes.createdAt.flatMap { try? Date($0, strategy: .iso8601) } != nil)

        let tracks = try await client.albumTracks(library: 1, id: "etudes-pour-un-dimanche").unwrap()
        #expect(tracks.count == 5)
        #expect(tracks.first?.sampleRate == 48_000)
        #expect(tracks.first?.path == "/music/Clara Vent/Études pour un dimanche/01 - Prélude en clair.wav")

        let folders = try await client.folder(library: 1, path: "/music").unwrap()
        #expect(folders.filter(\.isDir).map(\.name) == ["Clara Vent", "Les Lampions", "Nébuleuse Douce", "Orbitale 84"])
        #expect(folders.first?.preview?.trackCount == 5)

        let found = try await client.search("neon").unwrap()
        #expect(found.contains { $0.type == "album" && $0.title == "Néons" })
        #expect(found.contains { $0.type == "track" && $0.title == "Flaques de néon" })
    }

    @Test func `aimer un titre et composer une playlist restent le temps de la démo`() async throws {
        let (client, _) = makeClient()
        #expect(try await client.likedTracks().unwrap().count == 8)
        let path = "/music/Orbitale 84/Orbite basse/01 - Lancement.wav"
        try await client.like(PathRequest(path: path)).requireValid()
        let liked = try await client.likedTracks().unwrap()
        #expect(liked.first?.path == path)
        #expect(liked.first?.favorite == true)
        _ = try await client.unlike(PathRequest(path: path))

        let created = try await client.createPlaylist(PlaylistRequest(name: " Soirée ", description: nil, color: "#22c55e", icon: "")).unwrap()
        let id = try #require(created.idValue)
        _ = try await client.addToPlaylist(id, PlaylistTrackRequest(trackId: "neons-1", path: nil))
        let items = try await client.playlistItems(id).unwrap()
        #expect(items.map(\.trackId) == ["neons-1"])
        let playlist = try await client.playlist(id).unwrap()
        #expect(playlist.name == "Soirée")
        #expect(playlist.trackCount == 1)
        _ = try await client.deletePlaylistItem(try #require(items.first?.itemId))
        #expect(try await client.playlistTracks(id).unwrap().isEmpty)
        _ = try await client.deletePlaylist(id)
    }

    @Test func `un mix suit ses ingrédients`() async throws {
        let (client, _) = makeClient()
        let vocabulary = try await client.smartVocabulary().unwrap()
        #expect(vocabulary.fields.contains { $0.key == "genre" && $0.kind == "text" })
        #expect(vocabulary.operators["number"]?.contains { $0.key == "between" && $0.arity == 2 } == true)

        let lofi = SmartRules(rules: [SmartRule(field: "genre", op: "is", value: .string("lo-fi"))])
        #expect(try await client.smartCount(SmartRulesBody(rules: lofi)).unwrap() == 11)
        let hires = SmartRules(rules: [SmartRule(field: "bits_per_sample", op: "gte", value: .number(24))], limit: SmartLimit(count: 3))
        #expect(try await client.smartPreview(SmartRulesBody(rules: hires)).unwrap().count == 3)
    }

    @Test func `l'écoute en cours se reprend`() async throws {
        let (client, _) = makeClient()
        let recent = try await client.recent().unwrap()
        let first = try #require(recent.first)
        #expect(first.path.contains("Croissant tiède"))
        #expect(first.lastPosition > 0)
        #expect(first.lastPlayedAt.flatMap { try? Date($0, strategy: .iso8601) } != nil)
    }

    @Test func `une action qui demande un vrai serveur l'explique`() async throws {
        let (client, _) = makeClient()
        await #expect(throws: ApiError.self) {
            try await client.changePassword(ChangePasswordRequest(currentPassword: "a", password: "b")).unwrap()
        }
    }

    @Test func `le flux d'un morceau se lit par plages`() async throws {
        let (client, _) = makeClient()
        let url = try #require(client.streamURL(trackId: "neons-1", quality: .lossless))
        var request = URLRequest(url: url)
        request.setValue("bytes=44-1043", forHTTPHeaderField: "Range")
        let (data, response) = try await session.data(for: request)
        let http = try #require(response as? HTTPURLResponse)
        #expect(http.statusCode == 206)
        #expect(http.mimeType == "audio/wav")
        let song = DemoCatalog.bundled()!.tracks.first { $0.id == "neons-1" }!.song()
        #expect(http.value(forHTTPHeaderField: "Content-Range") == "bytes 44-1043/\(song.totalBytes)")
        #expect(data == song.bytes(from: 44, until: 1044))
    }

    @Test func `les pochettes viennent de l'app`() async throws {
        let (client, _) = makeClient()
        let url = try #require(client.coverURL("covers/neons.jpg"))
        let (data, response) = try await session.data(from: url)
        #expect((response as? HTTPURLResponse)?.mimeType == "image/jpeg")
        #expect(data.prefix(2) == Data([0xFF, 0xD8]))
        // Rien d'autre que les images du catalogue
        let (_, refused) = try await session.data(from: try #require(client.coverURL("../catalog.json")))
        #expect((refused as? HTTPURLResponse)?.statusCode == 404)
    }

    @Test func `seules les requêtes de la démo sont interceptées`() {
        #expect(DemoURLProtocol.canInit(with: URLRequest(url: URL(string: "http://demo.rustmusic.invalid/api/server")!)))
        #expect(!DemoURLProtocol.canInit(with: URLRequest(url: URL(string: "http://192.168.1.20:3000/api/server")!)))
    }

    @Test func `se déconnecter fait sortir de la démo`() {
        let (_, store) = makeClient()
        store.signOut()
        #expect(store.current.serverUrl == nil)
        #expect(store.current.profilId == nil)
    }
}

/// Le tri des titres du serveur de démo : sans casse ni accents.
private func folded(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
