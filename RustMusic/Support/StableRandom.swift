import Foundation

// Les choix « au hasard » qui doivent rester les mêmes : teintes de repli, tirages du jour.
// Les formules sont celles de l'app Android, pour retrouver les mêmes couleurs et les mêmes choix.

/// `String.hashCode()` de Java (Kotlin) : 31 × h + chaque unité UTF-16, en 32 bits qui débordent.
/// Les teintes et tirages « au hasard » stables de l'app Android en dépendent ; le même calcul
/// ici donne les mêmes couleurs et les mêmes choix sur les deux.
nonisolated func javaHashCode(_ text: String) -> Int32 {
    var h: Int32 = 0
    for unit in text.utf16 { h = 31 &* h &+ Int32(unit) }
    return h
}

/// Teinte stable (0…360) tirée d'un texte (pochettes absentes, mix), insensible à la casse,
/// comme sur Android.
nonisolated func hueOf(_ text: String) -> Double {
    let m = Int(javaHashCode(text.lowercased())) % 360
    return Double(m < 0 ? m + 360 : m)
}

/// Un générateur pseudo-aléatoire à graine (SplitMix64) : le même tirage toute la journée.
nonisolated struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
