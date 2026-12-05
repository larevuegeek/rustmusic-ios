import Foundation

/// Le générateur aléatoire de Kotlin (`kotlin.random.Random(seed)`, algorithme xorwow), tirage
/// pour tirage : la démo compose ses morceaux à partir de graines, et les mêmes graines doivent
/// donner la même musique sur iPhone et sur Android.
///
/// Seules les méthodes dont se sert le compositeur sont portées, avec leur arithmétique exacte
/// (entiers 32 bits qui débordent, décalages non signés).
nonisolated final class KotlinRandom {
    private var x: Int32
    private var y: Int32
    private var z: Int32
    private var w: Int32
    private var v: Int32
    private var addend: Int32

    init(seed: Int64) {
        let seed1 = Int32(truncatingIfNeeded: seed)
        let seed2 = Int32(truncatingIfNeeded: seed >> 32)
        x = seed1
        y = seed2
        z = 0
        w = 0
        v = ~seed1
        addend = (seed1 &<< 10) ^ Self.ushr(seed2, 4)
        // Comme Kotlin : les premiers tirages d'une graine simple sont écartés
        for _ in 0 ..< 64 { _ = nextInt() }
    }

    func nextInt() -> Int32 {
        var t = x
        t ^= Self.ushr(t, 2)
        x = y
        y = z
        z = w
        let v0 = v
        w = v0
        t = (t ^ (t &<< 1)) ^ v0 ^ (v0 &<< 4)
        v = t
        addend &+= 362_437
        return t &+ addend
    }

    /// Les `count` bits de poids fort d'un tirage (0 pour aucun : le tirage a lieu quand même).
    func nextBits(_ count: Int) -> Int32 {
        let r = nextInt()
        return count == 0 ? 0 : Self.ushr(r, 32 - count)
    }

    /// Un entier dans `from ..< until`.
    func nextInt(_ from: Int, _ until: Int) -> Int {
        let n = Int32(until - from)
        precondition(n > 0, "intervalle vide")
        let r: Int32
        if n & -n == n {
            r = nextBits(31 - n.leadingZeroBitCount)
        } else {
            var bits: Int32
            var value: Int32
            repeat {
                bits = Self.ushr(nextInt(), 1)
                value = bits % n
            } while bits &- value &+ (n - 1) < 0
            r = value
        }
        return from + Int(r)
    }

    func nextInt(_ until: Int) -> Int { nextInt(0, until) }

    func nextBoolean() -> Bool { nextBits(1) != 0 }

    func nextFloat() -> Float { Float(nextBits(24)) / Float(1 << 24) }

    func nextDouble() -> Double {
        let high = Int64(nextBits(26))
        let low = Int64(nextBits(27))
        return Double((high << 27) + low) / Double(Int64(1) << 53)
    }

    func nextDouble(_ from: Double, _ until: Double) -> Double {
        let r = from + nextDouble() * (until - from)
        return r >= until ? until.nextDown : r
    }

    /// Un élément au hasard (`List.random(random)` de Kotlin).
    func pick<T>(_ list: [T]) -> T { list[nextInt(list.count)] }

    private static func ushr(_ value: Int32, _ shift: Int) -> Int32 {
        Int32(bitPattern: UInt32(bitPattern: value) >> UInt32(shift))
    }
}
