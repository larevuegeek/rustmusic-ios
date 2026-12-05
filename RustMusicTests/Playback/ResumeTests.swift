import Testing
@testable import RustMusic

struct ResumeTests {
    private typealias F = PlaybackFixtures

    private let queue = [F.track("a"), F.track("b"), F.track("c"), F.track("b2", path: "/music/b.flac")]

    @Test func `on reprend a l'index note s'il designe le meme morceau`() throws {
        let r = try #require(resumeFrom(queue: queue, point: PlaybackPoint(path: "/music/b.flac", index: 3, positionMs: 42_000)))
        #expect(r.index == 3)
        #expect(r.positionMs == 42_000)
        #expect(r.tracks == queue)
    }

    @Test func `si la file a bouge on retrouve le morceau par son chemin`() throws {
        let r = try #require(resumeFrom(queue: queue, point: PlaybackPoint(path: "/music/c.flac", index: 0, positionMs: 1_000)))
        #expect(r.index == 2)
        // Index hors de la file : le premier du même chemin
        #expect(resumeFrom(queue: queue, point: PlaybackPoint(path: "/music/b.flac", index: 99, positionMs: 0))?.index == 1)
    }

    @Test func `un morceau sorti de la file ne se reprend pas`() {
        #expect(resumeFrom(queue: queue, point: PlaybackPoint(path: "/music/zz.flac", index: 0, positionMs: 0)) == nil)
        #expect(resumeFrom(queue: [], point: PlaybackPoint(path: "/music/a.flac", index: 0, positionMs: 0)) == nil)
    }

    @Test func `une file enorme est coupee a 500 titres`() throws {
        let big = F.tracks(800)
        let r = try #require(resumeFrom(queue: big, point: PlaybackPoint(path: "/music/t10.flac", index: 10, positionMs: 0)))
        #expect(r.tracks.count == 500)
        #expect(r.index == 10)
    }

    @Test func `au-dela de 500 titres la part gardee entoure le morceau en cours`() throws {
        let big = F.tracks(800)
        let r = try #require(resumeFrom(queue: big, point: PlaybackPoint(path: "/music/t700.flac", index: 700, positionMs: 0)))
        #expect(r.tracks.count == 500)
        #expect(r.tracks[r.index].path == "/music/t700.flac")
    }

    @Test func `la part gardee d'une file`() {
        #expect(queueWindow(size: 10, index: 3) == 0 ..< 10)
        #expect(queueWindow(size: 800, index: 0) == 0 ..< 500)
        #expect(queueWindow(size: 800, index: 700) == 300 ..< 800)
        #expect(queueWindow(size: 800, index: 400) == 300 ..< 800)
        #expect(queueWindow(size: 2000, index: 1000) == 900 ..< 1400)
    }
}
