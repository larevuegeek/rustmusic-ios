import Foundation
import Testing
@testable import RustMusic

/// Les corrections de la couche données (client HTTP, session, caches, décodage, mix).
struct DataLayerTests {

    // MARK: - Client HTTP

    @Test func `une requête annulée reste une annulation, jamais « serveur injoignable »`() {
        let cancelled = ApiClient.transportError(URLError(.cancelled))
        #expect(cancelled is CancellationError)
        #expect(cancelled.isCancellation)
        #expect(!cancelled.isNetwork)

        let timeout = ApiClient.transportError(URLError(.timedOut))
        #expect(timeout.isNetwork)
        #expect(timeout.readable == ApiError.unreachable.readable)

        let decoding = ApiClient.transportError(ApiError.server("Refusé"))
        #expect(decoding.readable == "Refusé")
    }

    @Test func `le nom de l'appareil se lit hors du fil principal`() async {
        // Lu d'abord par une requête, hors du fil principal : `UIDevice` y aurait planté
        let name = await Task.detached { ApiClient.deviceName }.value
        #expect(name == "Apple iPhone" || name == "Apple iPad" || name == "Apple iPod touch")
    }

    // MARK: - Décodage tolérant

    @Test func `un nombre démesuré ne fait pas planter la lecture d'un morceau`() throws {
        let json = #"{"id":"t1","path":"/a.flac","title":"A","track_number":1e30,"disc_number":2.0,"play_count":1e300,"bitrate":"320"}"#
        let t = try AppJSON.decode(Track.self, from: Data(json.utf8))
        #expect(t.trackNumber == nil)
        #expect(t.discNumber == 2)
        #expect(t.playCount == 0)
        #expect(t.bitrate == 320)
    }

    @Test func `une valeur JSON démesurée se lit et se réécrit sans planter`() throws {
        let huge = JSONValue.number(1e300)
        #expect(huge.stringValue == String(1e300))
        #expect(huge.idValue == nil)
        #expect(JSONValue.number(42).stringValue == "42")
        #expect(JSONValue.number(2.5).stringValue == "2.5")
        #expect(JSONValue.number(7).idValue == 7)
        #expect(JSONValue.object(["id": .number(12)]).idValue == 12)
        let data = try AppJSON.encode([huge, .number(3)])
        #expect(String(decoding: data, as: UTF8.self) == "[1e+300,3]")
    }

    // MARK: - Session

    @Test func `un renouvellement de jetons et un réglage au même instant ne s'écrasent pas`() throws {
        let suite = "rustmusic.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        // Pas une « première installation » : le trousseau de l'app n'est pas touché
        defaults.set(true, forKey: SessionStore.installedKey)
        let store = SessionStore(defaults: defaults)

        // Le client HTTP change la session hors du fil principal ; l'interface ne l'a pas encore vu
        let changed = store.updateFromAnyThread { s -> Bool in
            s.sessionId = "renouvelée"
            return true
        }
        #expect(changed)
        store.update { $0.libraryId = 5 }

        #expect(store.current.sessionId == "renouvelée")
        #expect(store.current.libraryId == 5)
        #expect(store.session == store.current)
        let saved = try #require(defaults.data(forKey: "rustmusic.session"))
        let prefs = try JSONDecoder().decode(Session.self, from: saved)
        #expect(prefs.sessionId == "renouvelée")
        #expect(prefs.libraryId == 5)
    }

    // MARK: - Chargements partagés

    @Test func `deux écrans qui demandent la même liste n'envoient qu'une requête`() async throws {
        let cache = CachedLoad<Int>()
        let calls = Counter()
        async let a = cache.value(scope: "p1") { calls.count += 1; try await Task.sleep(for: .milliseconds(50)); return 1 }
        async let b = cache.value(scope: "p1") { calls.count += 1; return 2 }
        let (first, second) = try await (a, b)
        #expect(first == second)
        #expect(calls.count == 1)

        // Gardée pour cette portée, relue pour une autre ou sur demande
        #expect(try await cache.value(scope: "p1") { calls.count += 1; return 3 } == first)
        #expect(try await cache.value(scope: "p2") { calls.count += 1; return 4 } == 4)
        #expect(try await cache.value(scope: "p2", force: true) { calls.count += 1; return 5 } == 5)
        #expect(calls.count == 3)
    }

    @Test func `un chargement abandonné par clear n'est pas gardé`() async throws {
        let cache = CachedLoad<Int>()
        let started = AsyncStream.makeStream(of: Void.self)
        let release = AsyncStream.makeStream(of: Void.self)
        let pending = Task {
            try await cache.value(scope: "ancien profil") {
                started.continuation.yield()
                for await _ in release.stream { break }
                try Task.checkCancellation()
                return 1
            }
        }
        for await _ in started.stream { break }
        cache.clear()
        release.continuation.yield()
        await #expect(throws: CancellationError.self) { try await pending.value }
        #expect(try await cache.value(scope: "ancien profil") { 2 } == 2)
    }

    @Test func `un même tirage demandé deux fois à la fois n'est tiré qu'une fois`() async throws {
        let draws = InFlight<[String]>()
        let calls = Counter()
        async let a = draws.run("hasard") { calls.count += 1; try await Task.sleep(for: .milliseconds(50)); return ["x"] }
        async let b = draws.run("hasard") { calls.count += 1; try await Task.sleep(for: .milliseconds(50)); return ["y"] }
        let (first, second) = try await (a, b)
        #expect(first == second)
        #expect(calls.count == 1)
        // Fini : la demande suivante repart au serveur
        #expect(try await draws.run("hasard") { ["z"] } == ["z"])
    }

    // MARK: - Cache disque

    @Test func `le cache disque reste sous sa limite et se vide sans bloquer`() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("rustmusic-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let dir = root.appendingPathComponent("api", isDirectory: true)
        let cache = DiskCache(dir: dir, limit: 1_000, trimEvery: 1)
        for i in 0 ..< 6 {
            cache.write("clé \(i)", Data(repeating: UInt8(i), count: 400))
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await eventually { directorySize(dir) <= 1_000 })
        // Le plus récent est gardé
        #expect(cache.read("clé 5") == Data(repeating: 5, count: 400))

        cache.clear()
        #expect(cache.read("clé 5") == nil)
        cache.write("après", Data([1, 2, 3]))
        #expect(cache.read("après") == Data([1, 2, 3]))
        // L'ancien dossier, mis de côté, finit effacé
        #expect(await eventually {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
            return names == ["api"]
        })
    }

    // MARK: - Mix

    @Test func `les pochettes des mix de genre sont celles de genreCovers, sans distinction de casse`() throws {
        let albums = try [
            album("1", genre: "Jazz"), album("2", genre: "JAZZ"), album("3", genre: "jazz"),
            album("4", genre: "Rock"), album("5", genre: "Jazz", participation: true), album("6", genre: nil),
        ]
        let genres = try [genreMix("Jazz"), genreMix("rock"), genreMix("Polka")]
        let mixes = genreMixes(genres: genres, albums: albums)
        #expect(mixes.map(\.title) == ["Jazz", "rock", "Polka"])
        for mix in mixes {
            #expect(mix.covers == genreCovers(albums: albums, genre: try #require(mix.genre)))
        }
        #expect(Set(mixes[0].covers) == ["cover-1.jpg", "cover-2.jpg", "cover-3.jpg"])
        #expect(mixes[1].covers == ["cover-4.jpg"])
        #expect(mixes[2].covers.isEmpty)
    }

    // MARK: - Outils

    private func album(_ id: String, genre: String?, participation: Bool = false) throws -> Album {
        var fields: [String: Any] = ["id": id, "library_id": 1, "title": "Album \(id)", "cover_url": "cover-\(id).jpg", "participation": participation]
        if let genre { fields["genre"] = genre }
        return try AppJSON.decode(Album.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    private func genreMix(_ name: String) throws -> GenreMix {
        try AppJSON.decode(GenreMix.self, from: Data(#"{"nom":"\#(name)","titres":20,"artistes":3}"#.utf8))
    }

    private func directorySize(_ dir: URL) -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    /// Attend (10 s au plus) qu'une condition devienne vraie : le ménage du cache se fait en tâche
    /// de fond, à basse priorité (lente à venir quand la machine est chargée).
    private func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0 ..< 1_000 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }
}

/// Un compteur partagé par les chargements d'un test (tous sur le fil principal).
private final class Counter {
    var count = 0
}
