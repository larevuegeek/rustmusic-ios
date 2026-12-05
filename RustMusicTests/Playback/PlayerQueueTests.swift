import Testing
@testable import RustMusic

struct PlayerQueueTests {
    private typealias F = PlaybackFixtures

    private func queue(_ n: Int, start: Int = 0, shuffle: Bool = false, seed: UInt64 = 7) -> PlayQueue {
        var q = PlayQueue(random: ShuffleRandom(seed: seed))
        q.set(F.tracks(n), start: start, shuffle: shuffle)
        return q
    }

    @Test func `la suite et le passe d'un appareil du reseau`() {
        let tracks = F.tracks(450, prefix: "q")
        for index in [0, 1, 199, 200, 201, 250, 449] {
            let around = Around(queue: tracks, index: index)
            // Les mêmes listes que le calcul direct
            let next = tracks.enumerated().dropFirst(index + 1).prefix(200).map { QueueEntry(index: $0.offset, track: $0.element) }
            let before = Array(tracks.enumerated().prefix(index).suffix(200)).map { QueueEntry(index: $0.offset, track: $0.element) }
            #expect(around.upNext == next)
            #expect(around.played == before)
        }
        let empty = Around(queue: [], index: 0)
        #expect(empty.upNext.isEmpty)
        #expect(empty.played.isEmpty)
    }

    @Test func `sans aleatoire la suite est l'ordre de la file`() {
        let q = queue(5, start: 2)
        #expect(q.upNext.map(\.index) == [3, 4])
        #expect(q.played.map(\.index) == [0, 1])
        #expect(q.hasNext)
        #expect(q.nextAutomatic == 3)
    }

    @Test func `la suite et le passe sont limites a 200`() {
        let q = queue(1000, start: 500)
        #expect(q.upNext.count == 200)
        #expect(q.upNext.first?.index == 501)
        #expect(q.played.count == 200)
        // Du plus ancien au plus récent : le dernier passé est juste avant le morceau en cours
        #expect(q.played.last?.index == 499)
        #expect(q.played.first?.index == 300)
    }

    @Test func `en aleatoire le morceau choisi ouvre l'ordre et tout est joue`() {
        let q = queue(40, start: 12, shuffle: true)
        #expect(q.current?.id == "t12")
        #expect(q.played.isEmpty)
        #expect(Set(q.upNext.map(\.index)) == Set(0 ..< 40).subtracting([12]))
    }

    @Test func `activer l'aleatoire part du morceau en cours`() {
        var q = queue(30, start: 17)
        q.setShuffle(true)
        #expect(q.played.isEmpty)
        #expect(q.upNext.count == 29)
        q.setShuffle(false)
        #expect(q.upNext.map(\.index) == Array(18 ..< 30))
    }

    @Test func `repeter tout boucle, repeter un rejoue seulement a la fin du morceau`() {
        var q = queue(3, start: 2)
        #expect(!q.hasNext)
        #expect(q.nextAutomatic == nil)
        q.repeatMode = .all
        #expect(q.nextForNavigation == 0)
        #expect(q.nextAutomatic == 0)
        q.repeatMode = .one
        // « Suivant » avance comme sans répétition ; l'enchaînement rejoue le même titre
        #expect(q.nextForNavigation == nil)
        #expect(q.nextAutomatic == 2)
        q.jump(to: 0)
        #expect(q.nextForNavigation == 1)
        #expect(q.previousForNavigation == nil)
    }

    @Test func `la suite affichee ignore la repetition`() {
        var q = queue(3, start: 2)
        q.repeatMode = .all
        #expect(q.upNext.isEmpty)
        #expect(q.played.map(\.index) == [0, 1])
    }

    @Test func `lire ensuite insere apres le morceau en cours`() {
        var q = queue(4, start: 1)
        q.insert([F.track("x"), F.track("y")], at: q.index + 1)
        #expect(q.current?.id == "t1")
        #expect(q.upNext.map(\.track.id) == ["x", "y", "t2", "t3"])
    }

    @Test func `lire ensuite en aleatoire passe juste apres le morceau en cours`() {
        var q = queue(10, start: 4, shuffle: true)
        q.insert([F.track("x"), F.track("y")], at: q.index + 1)
        #expect(q.current?.id == "t4")
        #expect(q.upNext.prefix(2).map(\.track.id) == ["x", "y"])
        #expect(q.upNext.count == 11)
    }

    @Test func `inserer avant le morceau en cours le decale`() {
        var q = queue(3, start: 1)
        q.insert([F.track("x")], at: 0)
        #expect(q.index == 2)
        #expect(q.current?.id == "t1")
    }

    @Test func `retirer un titre de la suite garde le morceau en cours`() {
        var q = queue(5, start: 2)
        #expect(q.remove(at: 4) == .kept)
        #expect(q.remove(at: 0) == .kept)
        #expect(q.current?.id == "t2")
        #expect(q.index == 1)
        #expect(q.tracks.map(\.id) == ["t1", "t2", "t3"])
    }

    @Test func `retirer le morceau en cours passe au suivant`() {
        var q = queue(4, start: 1)
        #expect(q.remove(at: 1) == .currentReplaced)
        #expect(q.current?.id == "t2")
        var last = queue(3, start: 2)
        #expect(last.remove(at: 2) == .ended)
        #expect(last.current?.id == "t1")
        var single = queue(1)
        #expect(single.remove(at: 0) == .ended)
        #expect(single.isEmpty)
        #expect(single.current == nil)
    }

    @Test func `deplacer sans aleatoire bouge la file`() {
        var q = queue(5, start: 1)
        q.move(from: 3, to: 2)
        #expect(q.tracks.map(\.id) == ["t0", "t1", "t3", "t2", "t4"])
        #expect(q.current?.id == "t1")
        // Le morceau en cours déplacé garde sa place de morceau en cours
        q.move(from: 1, to: 4)
        #expect(q.current?.id == "t1")
        #expect(q.index == 4)
    }

    @Test func `deplacer en aleatoire bouge l'ordre de lecture, pas la file`() {
        var q = queue(8, start: 0, shuffle: true)
        let before = q.upNext.map(\.index)
        let moved = before[5]
        let target = before[1]
        q.move(from: moved, to: target)
        #expect(q.tracks.map(\.id) == F.tracks(8).map(\.id))
        #expect(q.upNext[1].index == moved)
        #expect(Set(q.upNext.map(\.index)) == Set(before))
    }

    @Test func `un meme morceau deux fois garde deux identifiants`() {
        var q = PlayQueue(random: ShuffleRandom(seed: 1))
        q.set([F.track("a"), F.track("a")], start: 0, shuffle: false)
        #expect(q.uid(at: 0) != q.uid(at: 1))
        #expect(q.index(of: q.uid(at: 1)!) == 1)
    }
}
