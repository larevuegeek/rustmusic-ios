import AVFoundation
import Foundation
import Testing
@testable import RustMusic

struct StreamCacheTests {
    // MARK: Plages d'octets

    @Test func `les plages se fusionnent et se trient`() {
        var r = ByteRanges()
        r.insert(10 ..< 20)
        r.insert(30 ..< 40)
        r.insert(0 ..< 5)
        #expect(r.ranges == [0 ..< 5, 10 ..< 20, 30 ..< 40])
        r.insert(18 ..< 32)
        #expect(r.ranges == [0 ..< 5, 10 ..< 40])
        // Deux plages qui se touchent n'en font qu'une
        r.insert(5 ..< 10)
        #expect(r.ranges == [0 ..< 40])
        #expect(r.total == 40)
    }

    @Test func `ce qui manque a une demande`() {
        let r = ByteRanges([0 ..< 100, 200 ..< 300])
        #expect(r.contiguousEnd(from: 50) == 100)
        #expect(r.contiguousEnd(from: 150) == 150)
        #expect(r.firstMissing(in: 10 ..< 90) == nil)
        #expect(r.firstMissing(in: 50 ..< 250) == 100)
        #expect(r.firstMissing(in: 150 ..< 250) == 150)
        #expect(r.covers(200 ..< 300))
        #expect(!r.covers(0 ..< 300))
    }

    @Test func `un morceau est complet quand toutes ses plages sont la`() {
        var meta = AudioCache.Meta(key: "k", length: 1000, lastAccess: 0)
        #expect(!meta.isComplete)
        meta.ranges.insert(0 ..< 600)
        meta.ranges.insert(600 ..< 1000)
        #expect(meta.isComplete)
        meta.length = nil
        #expect(!meta.isComplete)
    }

    // MARK: Cache d'écoute

    @Test func `la cle ne retient que le morceau et sa qualite`() throws {
        let lossless = try #require(URL(string: "https://music.example/api/stream/42?profil=1&codecs=flac&format=auto"))
        let aac = try #require(URL(string: "http://192.168.1.2:3000/api/stream/42?profil=2&codecs=flac&format=aac&bitrate=320"))
        let aacRemote = try #require(URL(string: "https://music.example/api/stream/42?profil=1&format=aac&bitrate=320"))
        #expect(AudioCache.key(for: lossless) == "42|auto|")
        #expect(AudioCache.key(for: aac) == "42|aac|320")
        // Le même fichier sert en Wi-Fi local comme à distance, pour tous les profils
        #expect(AudioCache.key(for: aac) == AudioCache.key(for: aacRemote))
    }

    @Test func `le cache garde, evince les plus anciens et se vide`() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rm-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = AudioCache(dir: dir, maxBytes: 1000)
        for (i, key) in ["a", "b", "c"].enumerated() {
            var meta = cache.open(key)
            meta.length = 400
            meta.ranges.insert(0 ..< 400)
            meta.lastAccess = Double(i)
            try Data(count: 400).write(to: cache.dataURL(key))
            cache.close(meta)
        }
        // 1 200 octets pour 1 000 permis : le plus ancien (« a ») est parti
        #expect(!cache.isComplete("a"))
        #expect(cache.isComplete("b"))
        #expect(cache.isComplete("c"))
        #expect(cache.usedBytes == 800)
        #expect(cache.completeCount == 2)

        // L'index se relit depuis le disque
        let reopened = AudioCache(dir: dir, maxBytes: 1000)
        #expect(reopened.isComplete("c"))

        // Un morceau ouvert n'est jamais évincé
        _ = reopened.open("b")
        reopened.resize(bytes: 0)
        #expect(reopened.isComplete("b"))
        #expect(!reopened.isComplete("c"))
        reopened.clear()
        #expect(reopened.isComplete("b"))
    }

    // MARK: Chargeur de flux

    @Test func `l'adresse donnee a AVPlayer se retourne en adresse du serveur`() throws {
        let url = try #require(URL(string: "https://music.example:8443/api/stream/42?profil=1&codecs=flac,mp3&format=auto"))
        let asset = try #require(StreamLoader.assetURL(for: url, typeHint: "org.xiph.flac"))
        #expect(asset.scheme == "rustmusic-https")
        let back = try #require(StreamLoader.networkURL(from: asset))
        #expect(back.url == url)
        #expect(back.hint == "org.xiph.flac")
        #expect(AudioCache.key(for: back.url) == AudioCache.key(for: url))
        #expect(StreamLoader.networkURL(from: url) == nil)
    }

    @Test func `les types du serveur deviennent ceux d'AVFoundation`() {
        #expect(StreamLoader.uti(mime: "audio/flac") == "org.xiph.flac")
        #expect(StreamLoader.uti(mime: "audio/x-flac; charset=binary") == "org.xiph.flac")
        #expect(StreamLoader.uti(mime: "audio/mpeg") == "public.mp3")
        #expect(StreamLoader.uti(mime: "audio/mp4") == "com.apple.m4a-audio")
        #expect(StreamLoader.uti(mime: "audio/aac") == "public.aac-audio")
        #expect(StreamLoader.uti(mime: "audio/wav") == "com.microsoft.waveform-audio")
        #expect(StreamLoader.uti(mime: "application/octet-stream") == nil)
        #expect(StreamLoader.uti(mime: nil) == nil)
        #expect(StreamLoader.uti(extension: "FLAC") == "org.xiph.flac")
        #expect(StreamLoader.uti(extension: "m4a") == "com.apple.m4a-audio")
    }

    @Test func `le type attendu selon la qualite et le fichier`() {
        let flac = PlaybackFixtures.track("1")
        let ogg = PlaybackFixtures.track("2", path: "/music/x.ogg")
        let mp3 = PlaybackFixtures.track("3", path: "/music/x.mp3")
        #expect(MediaItemFactory.typeHint(flac, quality: .lossless) == "org.xiph.flac")
        #expect(MediaItemFactory.typeHint(mp3, quality: .lossless) == "public.mp3")
        // Un format que l'iPhone ne lit pas arrive converti en FLAC
        #expect(MediaItemFactory.typeHint(ogg, quality: .lossless) == "org.xiph.flac")
        #expect(MediaItemFactory.typeHint(flac, quality: .high) == "public.aac-audio")
    }

    @Test func `la plage renvoyee par le serveur`() {
        let full = StreamLoader.parseContentRange("bytes 0-1023/4096")
        #expect(full?.start == 0)
        #expect(full?.total == 4096)
        let tail = StreamLoader.parseContentRange("bytes 2048-4095/4096")
        #expect(tail?.start == 2048)
        #expect(tail?.total == 4096)
        let unknown = StreamLoader.parseContentRange("bytes 0-1023/*")
        #expect(unknown?.start == 0)
        #expect(unknown?.total == nil)
        #expect(StreamLoader.parseContentRange("octets") == nil)
        #expect(StreamLoader.parseContentRange(nil) == nil)
    }

    // MARK: Erreurs de lecture

    @Test func `une erreur de lecture se classe`() {
        let offline = URLError(.notConnectedToInternet)
        #expect(PlaybackFailureKind.classify(error: nil, loaderError: offline, offline: false) == .network)
        #expect(PlaybackFailureKind.classify(error: nil, loaderError: StreamLoaderError.http(403), offline: false) == .refused)
        #expect(PlaybackFailureKind.classify(error: nil, loaderError: nil, offline: true) == .network)
        let format = NSError(domain: AVFoundationErrorDomain, code: AVError.Code.fileFormatNotRecognized.rawValue)
        #expect(PlaybackFailureKind.classify(error: format, loaderError: nil, offline: false) == .unsupported)
        let wrapped = NSError(domain: AVFoundationErrorDomain, code: AVError.Code.unknown.rawValue,
                              userInfo: [NSUnderlyingErrorKey: NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)])
        #expect(PlaybackFailureKind.classify(error: wrapped, loaderError: nil, offline: false) == .network)
        #expect(PlaybackFailureKind.classify(error: NSError(domain: "x", code: 1), loaderError: nil, offline: false) == .other)
    }

    // MARK: Écoute comptée, minuterie

    @Test func `une ecoute compte a la moitie ou apres 4 minutes`() {
        #expect(!ListenReporter.counts(position: 59, duration: 120))
        #expect(ListenReporter.counts(position: 60, duration: 120))
        #expect(!ListenReporter.counts(position: 239, duration: 1200))
        #expect(ListenReporter.counts(position: 240, duration: 1200))
        #expect(!ListenReporter.counts(position: 100, duration: 0))
    }

    @Test func `repousser la minuterie allonge l'anneau sans jamais le raccourcir`() {
        let now = Date(timeIntervalSince1970: 1_000)
        // 5 minutes restantes sur 30 : +10 min → fin dans 15 min, l'anneau reste à 30
        let (end, total) = SleepTimerController.extended(endsAt: now.addingTimeInterval(300), total: 1800, by: 10, now: now)
        #expect(end == now.addingTimeInterval(900))
        #expect(total == 1800)
        // 25 minutes restantes sur 30 : +10 min → l'anneau passe à 35
        let (_, longer) = SleepTimerController.extended(endsAt: now.addingTimeInterval(1500), total: 1800, by: 10, now: now)
        #expect(longer == 2100)
    }
}
