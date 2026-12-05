import CryptoKit
import Foundation
import Testing
@testable import RustMusic

/// La musique du mode démo : un WAV juste, lisible à partir de n'importe quel octet, et la même
/// musique que l'app Android.
///
/// En série : le calcul occupe son fil d'un bloc, et ces tests en parallèle priveraient les autres
/// suites de fils (leurs délais d'attente déborderaient).
@Suite(.serialized)
struct DemoSongTests {
    @Test func `le fichier annonce sa taille et la respecte`() {
        let song = DemoSong(seed: 42, style: .lofi, duration: 4, sampleRate: 44_100, bits: 16)
        let all = song.bytes()
        #expect(Int64(all.count) == song.totalBytes)
        #expect(String(decoding: all.prefix(4), as: UTF8.self) == "RIFF")
        #expect(String(decoding: all[36 ..< 40], as: UTF8.self) == "data")
    }

    @Test(arguments: [16, 24])
    func `une lecture en cours de route donne les mêmes octets`(bits: Int) {
        let song = DemoSong(seed: 7, style: .synthwave, duration: 4, sampleRate: 48_000, bits: bits)
        let all = song.bytes()
        // Un décalage qui tombe au milieu d'une trame, et une fin qui coupe une trame
        let from: Int64 = 44 + 123_457
        let part = song.bytes(from: from, until: from + 50_001)
        #expect(part == all[Int(from) ..< Int(from) + 50_001])
        // L'en-tête seul, puis à cheval sur les données
        #expect(song.bytes(from: 10, until: 60) == all[10 ..< 60])
    }

    @Test(arguments: DemoStyle.allCases)
    func `chaque style sonne sans saturer`(style: DemoStyle) {
        let song = DemoSong(seed: 3, style: style, duration: 30, sampleRate: 11_025, bits: 16)
        let all = song.bytes()
        var peak = 0
        var sum = 0.0
        all.dropFirst(44).withUnsafeBytes { raw in
            let samples = raw.bindMemory(to: Int16.self)
            for s in samples {
                peak = max(peak, abs(Int(s)))
                sum += Double(s) * Double(s)
            }
            let rms = (sum / Double(samples.count)).squareRoot() / 32_767
            #expect(rms > 0.04, "\(style) trop faible")
        }
        #expect(peak < 32_700, "\(style) sature")
    }

    /// Les empreintes des mêmes morceaux rendus par `DemoSynth.kt` (l'app Android) : la même graine
    /// donne, octet pour octet, la même musique sur les deux plateformes. Une minute, pour passer par
    /// toutes les parties (introduction, couplets, mélodie, fin) ; 8 kHz, pour un calcul léger.
    ///
    /// En 16 bits : en 24, un arrondi de la bibliothèque mathématique (exp, pow) change parfois un
    /// échantillon d'une unité (un sur dix millions, −138 dB) entre la JVM et l'iPhone.
    ///
    /// Le lo-fi, lui, se passe ici de l'effet vinyle d'Android : son empreinte vient de
    /// `DemoSynth.kt` rendu sans ce souffle ni ces craquements.
    @Test(arguments: [
        (Int64(3), DemoStyle.ambient, "00bda2cdf8a074d817454c8c15346a9952b070a78175f7f78d62e20053d7d057"),
        (8023, .lofi, "9f3dc3dbee7837ccdea9b7bcff519779ae3c80d01a5412bd716acd38d32d5f21"),
        (112_648, .synthwave, "26d9d1145ae6f1f09a7f1d810ad98f56feb8ee452470f7b45c8cfe4690d62f90"),
        (216_983, .piano, "9eda0e1084cffdd6139d0a6874ff6275f0e139a30eb014c0bc00d2678c0ca61f"),
    ])
    func `la musique est celle de l'app Android`(seed: Int64, style: DemoStyle, sha256: String) {
        let song = DemoSong(seed: seed, style: style, duration: 60, sampleRate: 8000, bits: 16)
        let digest = SHA256.hash(data: song.bytes()).map { String(format: "%02x", $0) }.joined()
        #expect(digest == sha256)
    }

    /// Les tirages de `kotlin.random.Random(123456789)`, relevés sur la JVM.
    @Test func `le générateur aléatoire tire comme celui de Kotlin`() {
        let r = KotlinRandom(seed: 123_456_789)
        #expect(r.nextInt() == -1_501_324_036)
        #expect(r.nextInt(58, 70) == 68)
        #expect(r.nextInt(5) == 4)
        #expect(r.nextInt(6) == 2)
        #expect(r.nextDouble() == 0.23977669693942294)
        #expect(r.nextFloat() == 0.5076681)
        #expect(r.nextBoolean())
        #expect(r.nextDouble(-0.5, 0.5) == -0.0338532347353675)
    }
}
