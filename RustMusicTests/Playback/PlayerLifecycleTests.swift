import Foundation
import Testing
@testable import RustMusic

/// Régressions de la passe de relecture de la lecture (moteur de l'iPhone, cache d'écoute).
@MainActor
struct PlayerLifecycleTests {
    private typealias F = PlaybackFixtures

    /// Un lecteur de l'iPhone isolé : préférences et caches à part, sans serveur.
    private func makeLocal() -> LocalOutput {
        let suite = "rm-polish-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        // Sans cette marque, le magasin de session croirait à une réinstallation et viderait le trousseau
        defaults.set(true, forKey: SessionStore.installedKey)
        let store = SessionStore(defaults: defaults)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        let client = ApiClient(store: store, reach: Reachability(), cacheDir: dir)
        return LocalOutput(items: MediaItemFactory(client: client, store: store, cacheDir: dir))
    }

    // MARK: Reprise au lancement

    @Test func `une file reprise au lancement ne charge rien avant la lecture`() async {
        let local = makeLocal()
        local.restore(F.tracks(5), startIndex: 2, startPosition: 42)
        #expect(local.queue.current?.id == "t2")
        #expect(local.position == 42)
        #expect(!local.wantsToPlay)
        // Aucun élément AVFoundation : rien ne se télécharge
        #expect(local.player.items().isEmpty)

        // Un saut ou « suivant » en pause ne chargent rien non plus
        await local.seek(to: 10)
        #expect(local.position == 10)
        await local.next()
        #expect(local.queue.current?.id == "t3")
        #expect(local.position == 0)
        #expect(local.player.items().isEmpty)
    }

    @Test func `une reprise ne remplace pas une file deja chargee`() {
        let local = makeLocal()
        local.restore(F.tracks(3), startIndex: 1, startPosition: 5)
        local.restore(F.tracks(4, prefix: "x"), startIndex: 0, startPosition: 0)
        #expect(local.queue.current?.id == "t1")
        #expect(local.queue.count == 3)
    }

    @Test func `passer un morceau en erreur en pause ne lance pas la lecture`() {
        let local = makeLocal()
        local.restore(F.tracks(5), startIndex: 0, startPosition: 0)
        local.skipAfterFailure(to: 3)
        #expect(local.queue.current?.id == "t3")
        #expect(!local.wantsToPlay)
        #expect(local.player.items().isEmpty)
        // Hors de la file : rien ne bouge
        local.skipAfterFailure(to: 9)
        #expect(local.queue.current?.id == "t3")
    }

    // MARK: Cache d'écoute

    @Test func `un morceau evince n'a plus ni fichier ni fiche`() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("rm-polish-cache-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: dir) }
        let cache = AudioCache(dir: dir, maxBytes: 500)
        for (i, key) in ["a", "b"].enumerated() {
            var meta = cache.open(key)
            meta.length = 400
            meta.ranges.insert(0 ..< 400)
            meta.lastAccess = Double(i)
            try Data(count: 400).write(to: cache.dataURL(key))
            cache.close(meta)
        }
        // 800 octets pour 500 permis : « a », le plus ancien, est parti, fichier et fiche
        #expect(!fm.fileExists(atPath: cache.dataURL("a").path))
        #expect(fm.fileExists(atPath: cache.dataURL("b").path))
        #expect(try fm.contentsOfDirectory(atPath: dir.path).count == 2)
        // Relu depuis le disque, l'index ne le connaît plus
        let reopened = AudioCache(dir: dir, maxBytes: 500)
        #expect(reopened.meta("a") == nil)
        #expect(reopened.isComplete("b"))
    }

    @Test func `l'index se lit d'avance et reste juste apres des mises a jour`() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("rm-polish-index-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: dir) }
        let cache = AudioCache(dir: dir, maxBytes: 10_000)
        var meta = cache.open("k")
        meta.length = 1000
        for start in stride(from: Int64(0), to: 1000, by: 100) {
            meta.ranges.insert(start ..< start + 100)
            cache.update(meta, persist: start == 900)
        }
        #expect(cache.isComplete("k"))
        let reopened = AudioCache(dir: dir, maxBytes: 10_000)
        reopened.preload()
        #expect(reopened.meta("k")?.ranges.total == 1000)
    }
}
