import Testing
@testable import RustMusic

struct StartFirstShuffleOrderTests {
    /// L'ordre de lecture complet, du premier au dernier (en suivant `next`).
    private func order(_ o: StartFirstShuffleOrder) -> [Int] {
        var out: [Int] = []
        var i = o.first
        while let x = i {
            out.append(x)
            i = o.next(x)
        }
        return out
    }

    @Test func `une nouvelle file commence par le morceau choisi et joue tout`() {
        let o = order(StartFirstShuffleOrder(random: ShuffleRandom(seed: 1)).cloneAndSet(count: 50, start: 37))
        #expect(o.first == 37)
        #expect(Set(o) == Set(0 ..< 50))
        #expect(o.count == 50)
    }

    @Test func `lire ensuite passe juste apres le morceau qui precede dans la file`() {
        let base = StartFirstShuffleOrder(length: 10, start: 4, random: ShuffleRandom(seed: 2))
        // Le morceau en cours est l'index 4 : insérer en 5 (deux titres)
        let o = order(base.cloneAndInsert(at: 5, count: 2))
        #expect(Array(o.prefix(3)) == [4, 5, 6])
        #expect(Set(o).count == 12)
    }

    @Test func `un ajout en fin de file passe en fin d'ordre`() {
        let o = order(StartFirstShuffleOrder(length: 5, start: 2, random: ShuffleRandom(seed: 3)).cloneAndInsert(at: 5, count: 3))
        #expect(Set(o.suffix(3)) == [5, 6, 7])
    }

    @Test func `retirer des titres garde l'ordre des autres`() {
        let base = StartFirstShuffleOrder(length: 6, start: 0, random: ShuffleRandom(seed: 4))
        let before = order(base)
        let after = order(base.cloneAndRemove(from: 1, to: 3))
        #expect(after == before.filter { !(1 ... 2).contains($0) }.map { $0 >= 3 ? $0 - 2 : $0 })
    }

    @Test func `deplacer un titre de la file garde la place de chacun dans l'ordre`() {
        let base = StartFirstShuffleOrder(length: 6, start: 2, random: ShuffleRandom(seed: 5))
        let before = order(base)
        // Le titre 1 passe en 4 : 2, 3, 4 reculent d'un cran
        let after = order(base.cloneAndMove(from: 1, to: 4))
        let mapping = [0: 0, 1: 4, 2: 1, 3: 2, 4: 3, 5: 5]
        #expect(after == before.map { mapping[$0]! })
    }

    @Test func `glisser en aleatoire deplace dans l'ordre de lecture seulement`() {
        let base = StartFirstShuffleOrder(length: 8, start: 0, random: ShuffleRandom(seed: 6))
        let before = order(base)
        let moved = before[6]
        let target = before[2]
        let after = order(base.cloneAndMoveInOrder(moved, toPositionOf: target))
        #expect(after[2] == moved)
        #expect(after.count == 8)
        #expect(Set(after) == Set(before))
    }

    @Test func `le meme tirage se rejoue avec la meme graine`() {
        let a = order(StartFirstShuffleOrder(length: 30, start: 3, random: ShuffleRandom(seed: 42)))
        let b = order(StartFirstShuffleOrder(length: 30, start: 3, random: ShuffleRandom(seed: 42)))
        #expect(a == b)
    }

    @Test func `une file vide n'a ni premier ni dernier`() {
        let o = StartFirstShuffleOrder(length: 0, start: 0)
        #expect(o.first == nil)
        #expect(o.last == nil)
        #expect(order(o.cloneAndInsert(at: 0, count: 3)).count == 3)
    }
}
