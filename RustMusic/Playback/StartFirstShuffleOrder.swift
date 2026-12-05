import Foundation

/// Un générateur pseudo-aléatoire à graine (SplitMix64) : l'ordre aléatoire se rejoue à l'identique
/// dans les tests, et chaque ordre dérivé tire sa propre graine du précédent.
nonisolated struct ShuffleRandom: RandomNumberGenerator, Sendable, Hashable {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    init() { state = UInt64.random(in: .min ... .max) }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// L'ordre aléatoire de la file. Un tirage ordinaire ignore le morceau de départ : il tombe
/// n'importe où dans l'ordre tiré, et sans répétition seuls ceux qui le suivent jouent. Ici :
/// - une nouvelle file commence par le morceau choisi, le reste est tiré au hasard ;
/// - des titres insérés au milieu de la file (« lire ensuite ») passent juste après celui qui les
///   précède dans la file, dans l'ordre : après le morceau en cours ;
/// - des titres ajoutés en fin de file passent en fin d'ordre, tirés entre eux.
///
/// Les valeurs sont des index de la file ; l'ordre est gardé même hors aléatoire (comme Media3),
/// pour qu'activer l'aléatoire n'ait qu'à le retirer.
nonisolated struct StartFirstShuffleOrder: Sendable, Hashable {
    /// Les index de la file, dans l'ordre de lecture.
    private(set) var shuffled: [Int]
    /// La place de chaque index de la file dans `shuffled`.
    private var positionOf: [Int]
    private var random: ShuffleRandom

    /// `length` titres tirés au hasard, `start` en premier (s'il est dans la file).
    init(length: Int = 0, start: Int? = nil, random: ShuffleRandom = ShuffleRandom()) {
        var random = random
        self.init(shuffled: Self.draw(length: length, start: start, random: &random), random: random)
    }

    private init(shuffled: [Int], random: ShuffleRandom) {
        self.shuffled = shuffled
        self.random = random
        var pos = [Int](repeating: 0, count: shuffled.count)
        for (p, i) in shuffled.enumerated() { pos[i] = p }
        positionOf = pos
    }

    var first: Int? { shuffled.first }
    var last: Int? { shuffled.last }

    func next(_ index: Int) -> Int? {
        let p = positionOf[index] + 1
        return p < shuffled.count ? shuffled[p] : nil
    }

    func previous(_ index: Int) -> Int? {
        let p = positionOf[index] - 1
        return p >= 0 ? shuffled[p] : nil
    }

    /// Une graine neuve pour l'ordre suivant (tirée de celle-ci).
    private func derived() -> ShuffleRandom {
        var r = random
        return ShuffleRandom(seed: r.next())
    }

    /// Une nouvelle file de `count` titres, `start` en premier.
    func cloneAndSet(count: Int, start: Int?) -> Self {
        Self(length: count, start: start, random: derived())
    }

    /// `count` titres insérés à l'index `at` de la file.
    func cloneAndInsert(at insertionIndex: Int, count: Int) -> Self {
        var random = derived()
        if shuffled.isEmpty { return Self(length: count, start: nil, random: random) }
        var inserted = Array(insertionIndex ..< insertionIndex + count)
        // Les index de la file à partir du point d'insertion se décalent
        var order = shuffled.map { $0 >= insertionIndex ? $0 + count : $0 }
        let at: Int
        if insertionIndex >= shuffled.count {
            inserted.shuffle(using: &random)
            at = order.count
        } else if insertionIndex == 0 {
            at = 0
        } else {
            at = positionOf[insertionIndex - 1] + 1
        }
        order.insert(contentsOf: inserted, at: at)
        return Self(shuffled: order, random: random)
    }

    /// Les titres `from ..< to` retirés de la file : les autres gardent leur ordre.
    func cloneAndRemove(from: Int, to: Int) -> Self {
        let count = to - from
        let order = shuffled.filter { $0 < from || $0 >= to }.map { $0 >= to ? $0 - count : $0 }
        return Self(shuffled: order, random: derived())
    }

    func cloneAndClear() -> Self { Self(shuffled: [], random: derived()) }

    /// Le titre `from` de la file déplacé à l'index `to` (les autres se décalent) : chacun garde sa
    /// place dans l'ordre de lecture.
    func cloneAndMove(from: Int, to: Int) -> Self {
        guard from != to else { return self }
        let order = shuffled.map { i -> Int in
            if i == from { return to }
            if from < to, i > from, i <= to { return i - 1 }
            if from > to, i >= to, i < from { return i + 1 }
            return i
        }
        return Self(shuffled: order, random: derived())
    }

    /// Le titre `index` de la file déplacé, dans l'ordre de lecture, à la place qu'y occupe
    /// `target` (glisser un titre de « À suivre » en aléatoire) ; la file, elle, ne bouge pas.
    func cloneAndMoveInOrder(_ index: Int, toPositionOf target: Int) -> Self {
        guard index != target else { return self }
        var order = shuffled
        let from = positionOf[index]
        let to = positionOf[target]
        order.remove(at: from)
        order.insert(index, at: to)
        return Self(shuffled: order, random: derived())
    }

    private static func draw(length: Int, start: Int?, random: inout ShuffleRandom) -> [Int] {
        var order = Array(0 ..< max(length, 0))
        order.shuffle(using: &random)
        if let start, (0 ..< length).contains(start), let at = order.firstIndex(of: start) {
            order.remove(at: at)
            order.insert(start, at: 0)
        }
        return order
    }
}
