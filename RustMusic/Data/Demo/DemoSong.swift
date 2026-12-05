import Foundation

/// Le style musical d'un album de la démo.
nonisolated enum DemoStyle: Int, CaseIterable, Sendable {
    case ambient, lofi, synthwave, piano

    /// Le style nommé dans le catalogue (`"lofi"`…) ; ambient par défaut.
    init(named name: String?) {
        self = Self.allCases.first { "\($0)" == name?.lowercased() } ?? .ambient
    }

    /// Le volume d'ensemble du style.
    fileprivate var master: Double { [0.75, 0.7, 0.55, 1.35][rawValue] }
}

/// Un morceau du mode démo, composé par l'app : aucun fichier, aucun droit d'auteur.
///
/// Chaque morceau naît d'une graine (accords, tempo, mélodie) et d'un style, et se calcule à la
/// demande, échantillon par échantillon : tout instant se recalcule sans le reste (avance, retour,
/// reprise). Le rendu sort en WAV (PCM 16 ou 24 bits, stéréo), qu'AVFoundation lit tel quel.
///
/// Port fidèle de `DemoSynth.kt` (Android) : mêmes graines, même générateur aléatoire
/// (`KotlinRandom`), mêmes calculs, donc la même musique sur les deux plateformes. Une seule
/// différence, voulue : sans l'effet vinyle (souffle et craquements) qu'Android ajoute au lo-fi.
nonisolated final class DemoSong: Sendable {
    /// La taille de l'en-tête WAV, en octets.
    static let headerSize: Int64 = 44

    let sampleRate: Int
    let bits: Int
    let frames: Int64
    private let style: DemoStyle
    private let notes: [Note]
    /// La plus longue note (extinction comprise) : borne la recherche des notes qui sonnent encore.
    private let maxSpan: Int64

    init(seed: Int64, style: DemoStyle, duration: Double, sampleRate: Int, bits: Int) {
        self.sampleRate = sampleRate
        self.bits = bits
        self.style = style
        frames = Int64(duration * Double(sampleRate))
        var composer = Composer(random: KotlinRandom(seed: seed), style: style, sampleRate: sampleRate, frames: frames)
        composer.compose(duration: duration)
        // Tri stable par départ, comme `sortedBy` en Kotlin : même ordre de mixage
        notes = composer.notes.enumerated()
            .sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
            .map(\.element)
        maxSpan = notes.map { $0.end - $0.start }.max() ?? 0
    }

    // MARK: Fichier WAV

    var blockAlign: Int { 2 * bits / 8 }
    var dataBytes: Int64 { frames * Int64(blockAlign) }
    var totalBytes: Int64 { Self.headerSize + dataBytes }

    func header() -> Data {
        var d = Data(capacity: Int(Self.headerSize))
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(truncatingIfNeeded: v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(truncatingIfNeeded: v).littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + Int(dataBytes)); d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(2); u32(sampleRate)
        u32(sampleRate * blockAlign); u16(blockAlign); u16(bits)
        d.append(contentsOf: Array("data".utf8)); u32(Int(dataBytes))
        return d
    }

    /// Les octets du fichier de `from` à `until` (exclu), livrés par morceaux à `emit`, qui rend
    /// `false` pour arrêter (requête annulée).
    func write(from: Int64, until: Int64, chunkFrames: Int = 8192, _ emit: (Data) -> Bool) {
        var pos = max(from, 0)
        let until = min(until, totalBytes)
        if pos < Self.headerSize {
            let end = min(until, Self.headerSize)
            guard pos < end, emit(header().subdata(in: Int(pos) ..< Int(end))) else { return }
            pos = end
        }
        let block = Int64(blockAlign)
        let scale = bits == 24 ? 8_388_607.0 : 32_767.0
        let samples = UnsafeMutableBufferPointer<Double>.allocate(capacity: chunkFrames * 2)
        defer { samples.deallocate() }
        while pos < until {
            let offset = pos - Self.headerSize
            let frame = offset / block
            let skip = Int(offset % block)
            let count = Int(min(Int64(chunkFrames), frames - frame, (until - pos + Int64(skip) + block - 1) / block))
            guard count > 0 else { return }
            render(first: frame, count: count, into: samples)
            var bytes = [UInt8](repeating: 0, count: count * blockAlign)
            var o = 0
            for k in 0 ..< count * 2 {
                let v = Int(min(max(samples[k], -1), 1) * scale)
                bytes[o] = UInt8(truncatingIfNeeded: v); bytes[o + 1] = UInt8(truncatingIfNeeded: v >> 8)
                if bits == 24 { bytes[o + 2] = UInt8(truncatingIfNeeded: v >> 16) }
                o += blockAlign / 2
            }
            let length = Int(min(until - pos, Int64(bytes.count - skip)))
            guard emit(Data(bytes[skip ..< skip + length])) else { return }
            pos += Int64(length)
        }
    }

    /// Les octets de `from` à `until` (exclu), d'un seul tenant.
    func bytes(from: Int64 = 0, until: Int64? = nil) -> Data {
        var out = Data()
        write(from: from, until: until ?? totalBytes) { out.append($0); return true }
        return out
    }

    // MARK: Rendu

    /// Calcule `count` trames stéréo à partir de `first` dans `out` (gauche, droite, alternés).
    func render(first: Int64, count: Int, into out: UnsafeMutableBufferPointer<Double>) {
        out.update(repeating: 0)
        let last = first + Int64(count)
        // Première note qui peut encore sonner : départ ≥ first - maxSpan
        var lo = 0
        var hi = notes.count
        let from = first - maxSpan
        while lo < hi {
            let mid = (lo + hi) >> 1
            if notes[mid].start < from { lo = mid + 1 } else { hi = mid }
        }
        let rate = Double(sampleRate)
        notes.withUnsafeBufferPointer { notes in
            for idx in lo ..< notes.count {
                let n = notes[idx]
                if n.start >= last { break }
                if n.end <= first { continue }
                let a = max(first, n.start)
                let b = min(last, n.end)
                let len = Double(n.length) / rate
                for f in a ..< b {
                    let t = Double(f - n.start) / rate
                    let v = voice(n, t, len, f) * n.vel
                    let o = Int(f - first) * 2
                    out[o] += v * n.left
                    out[o + 1] += v * n.right
                }
            }
        }
        let fadeIn = 0.08 * rate
        let fadeOut = 3.5 * rate
        for k in 0 ..< count {
            let f = first + Int64(k)
            var g = style.master
            if Double(f) < fadeIn { g *= Double(f) / fadeIn }
            let left = Double(frames - f)
            if left < fadeOut { let x = left / fadeOut; g *= x * x }
            out[k * 2] = soft(out[k * 2] * g)
            out[k * 2 + 1] = soft(out[k * 2 + 1] * g)
        }
    }

    private func voice(_ n: Note, _ t: Double, _ len: Double, _ frame: Int64) -> Double {
        let f = n.freq
        switch n.instrument {
        case .pad:
            let e = envelope(t, len, 1.2, n.instrument.release)
            return (s(f * t) + 0.45 * s(f * 1.0035 * t + 0.3) + 0.22 * s(2 * f * t) + 0.12 * s(3 * f * 0.998 * t))
                * 0.2 * e * (0.88 + 0.12 * s(0.18 * t))
        case .keys:
            let e = envelope(t, len, 0.004, n.instrument.release)
            return (s(f * t) + 0.45 * s(2 * f * t) * exp(-2.5 * t) + 0.18 * s(3 * f * t) * exp(-5 * t) + 0.2 * s(7 * f * t) * exp(-30 * t))
                * exp(-1.1 * t) * e * 0.34 * (1 + 0.08 * s(4.5 * t))
        case .piano:
            let e = envelope(t, len, 0.002, n.instrument.release)
            var v = 0.0
            for k in 1 ... 6 {
                let kd = Double(k)
                v += pianoPartials[k] * exp(-t * (0.5 + 0.55 * kd)) * s(kd * f * (1 + 0.0003 * kd * kd) * t)
            }
            return v * 0.32 * e
        case .pluck:
            let e = envelope(t, len, 0.003, n.instrument.release)
            var v = 0.0
            for k in 1 ... 7 {
                let kd = Double(k)
                v += exp(-t * (5.0 + 4 * kd)) / kd * s(kd * f * t)
            }
            return v * 0.3 * e
        case .lead:
            let e = envelope(t, len, 0.02, n.instrument.release)
            let vibrato = t > 0.25 ? 0.004 * f * (1 - cos(2 * Double.pi * 5.5 * (t - 0.25))) / (2 * Double.pi * 5.5) : 0
            let phase = f * t + vibrato
            return (saw(phase) + 0.6 * saw(phase * 1.006)) * 0.1 * e
        case .bass:
            let e = envelope(t, len, 0.008, n.instrument.release)
            let decay = style == .lofi ? exp(-0.9 * t) : 1
            return (s(f * t) + 0.35 * s(2 * f * t) + 0.12 * s(3 * f * t)) * e * 0.42 * decay
        case .kick:
            return s(48 * t + (110.0 / 28) * (1 - exp(-28 * t))) * exp(-7 * t) * 0.85 + noise(frame, 11) * exp(-200 * t) * 0.15
        case .snare:
            return noise(frame, 13) * exp(-16 * t) * 0.3 + s(185 * t) * exp(-22 * t) * 0.28
        case .hat:
            return (noise(frame, 17) - noise(frame - 1, 17)) * 0.14 * exp(-50 * t)
        }
    }
}

// MARK: - Composition

/// Un instrument de la démo, et la durée de son extinction après la note (secondes).
private nonisolated enum Instrument {
    case pad, keys, piano, pluck, lead, bass, kick, snare, hat

    /// L'extinction de l'enveloppe.
    var release: Double {
        switch self {
        case .pad: 1.8
        case .keys: 0.35
        case .piano: 0.3
        case .pluck: 0.06
        case .lead: 0.18
        case .bass: 0.08
        case .kick, .snare, .hat: 0
        }
    }

    /// Combien la note sonne encore après sa fin (la résonance des percussions).
    var tail: Double {
        switch self {
        case .kick: 0.5
        case .snare: 0.3
        case .hat: 0.12
        default: release
        }
    }
}

/// Une note : `start` et `length` en trames, `end` avec l'extinction.
private nonisolated struct Note {
    let start: Int64
    let length: Int64
    let end: Int64
    let freq: Double
    let vel: Double
    let instrument: Instrument
    let left: Double
    let right: Double
}

/// Écrit la partition d'un morceau. L'ordre des tirages aléatoires est celui d'Android : le changer
/// changerait la musique.
private nonisolated struct Composer {
    let random: KotlinRandom
    let style: DemoStyle
    let sampleRate: Int
    let frames: Int64
    var notes: [Note] = []

    private static let major = [0, 2, 4, 5, 7, 9, 11]
    private static let minor = [0, 2, 3, 5, 7, 8, 10]
    private static let dorian = [0, 2, 3, 5, 7, 9, 10]
    private static let majorProgressions = [[0, 4, 5, 3], [0, 5, 3, 4], [3, 4, 2, 5], [0, 3, 5, 4], [5, 3, 0, 4]]
    private static let minorProgressions = [[0, 5, 2, 6], [0, 3, 6, 2], [5, 6, 0, 0], [0, 6, 5, 6], [0, 3, 4, 0]]

    // Le morceau, fixé par `compose`
    private var beat = 0.0
    private var bar = 0.0
    private var scale: [Int] = []
    private var root = 0
    private var progression: [Int] = []
    private var chordBars = 1
    private var intro = 2
    private var outroFrom = 0
    private var motifA: [Motif] = []
    private var motifB: [Motif] = []

    /// Une note d'un motif : position et durée en temps, degré par rapport à l'accord.
    private typealias Motif = (pos: Double, len: Double, step: Int)

    init(random: KotlinRandom, style: DemoStyle, sampleRate: Int, frames: Int64) {
        self.random = random
        self.style = style
        self.sampleRate = sampleRate
        self.frames = frames
    }

    mutating func compose(duration: Double) {
        notes.reserveCapacity(2048)
        let tempo = switch style {
        case .ambient: random.nextInt(58, 70)
        case .lofi: random.nextInt(72, 88)
        case .synthwave: random.nextInt(98, 118)
        case .piano: random.nextInt(66, 92)
        }
        beat = 60.0 / Double(tempo)
        bar = beat * 4
        let isMinor = style == .synthwave ? random.nextFloat() < 0.8 : random.nextBoolean()
        scale = !isMinor ? Self.major : (style == .lofi && random.nextBoolean()) ? Self.dorian : Self.minor
        root = switch style {
        case .ambient: random.nextInt(48, 56)
        case .lofi: random.nextInt(50, 57)
        case .synthwave: random.nextInt(45, 52)
        case .piano: random.nextInt(53, 60)
        }
        let progressions = isMinor ? Self.minorProgressions : Self.majorProgressions
        progression = progressions[random.nextInt(progressions.count)]
        chordBars = style == .ambient ? 2 : 1
        let totalBars = max(Int(((duration - 3.0) / bar).rounded(.down)), 4)
        intro = 2
        outroFrom = totalBars - 2
        motifA = motif()
        motifB = motif()

        for i in 0 ..< totalBars {
            let t0 = Double(i) * bar
            let deg = chord(i)
            let sec = section(i)
            switch style {
            case .ambient:
                if i % chordBars == 0 {
                    let len = bar * Double(chordBars)
                    for (d, pan) in [(deg, -0.4), (deg + 2, 0.3), (deg + 4, -0.1), (deg + 7, 0.45)] {
                        add(t0, len, midi(d, 0), 0.8, .pad, pan)
                    }
                    if sec != "I" { add(t0, len, midi(deg, -1), 0.45, .bass) }
                }
                if sec == "A" || sec == "O" {
                    for _ in 0 ..< random.nextInt(1, 4) {
                        let pos = Double(random.nextInt(0, 8)) * 0.5
                        let f = midi(deg + random.pick([0, 2, 4, 7]), 1)
                        add(t0 + pos * beat, beat, f, 0.35, .piano, random.nextDouble(-0.5, 0.5))
                        add(t0 + pos * beat + beat * 0.75, beat, f, 0.13, .piano, -0.7)
                    }
                }
                if sec == "B" { melody(i, .piano, octave: 1, vel: 0.42, echo: true) }
            case .lofi:
                let chord = [deg, deg + 2, deg + 4, deg + 6]
                for (pos, len) in [(0.0, 1.6), (2.6, 1.3)] {
                    let v = 0.5 + random.nextDouble() * 0.15
                    for (k, d) in chord.enumerated() {
                        add(t0 + (pos + Double(k) * 0.02) * beat, len * beat, midi(d, 0), v, .keys, -0.3 + Double(k) * 0.2)
                    }
                }
                if sec != "I" {
                    add(t0, 1.5 * beat, midi(deg, -1), 0.75, .bass)
                    add(t0 + 2.6 * beat, 1.0 * beat, midi(deg + (random.nextBoolean() ? 4 : 0), -1), 0.6, .bass)
                }
                if sec == "A" || sec == "B" {
                    for at in [0.0, 1.75, 2.5] { add(t0 + at * beat, 0.4, 0, 0.9, .kick) }
                    for at in [1.0, 3.0] { add(t0 + at * beat, 0.3, 0, 0.8, .snare, 0.05) }
                    for k in 0 ..< 8 {
                        let swing = k % 2 == 1 ? 0.16 : 0.0
                        add(t0 + (Double(k) * 0.5 + swing) * beat, 0.1, 0, k % 2 == 0 ? 0.7 : 0.45, .hat, 0.3)
                    }
                }
                if sec == "B" { melody(i, .keys, octave: 1, vel: 0.55, echo: false) }
            case .synthwave:
                for (d, pan) in [(deg, -0.3), (deg + 2, 0.3), (deg + 4, 0.0)] {
                    add(t0, bar, midi(d, 0), sec == "I" ? 0.8 : 0.55, .pad, pan)
                }
                let arpeggio = [deg, deg + 2, deg + 4, deg + 7, deg + 4, deg + 2, deg + 7, deg + 9]
                for k in 0 ..< 16 {
                    let v = (sec == "I" || sec == "O" ? 0.25 : 0.42) * (k % 4 == 0 ? 1.1 : 0.9)
                    add(t0 + Double(k) * 0.25 * beat, 0.22 * beat, midi(arpeggio[k % arpeggio.count], 1), v, .pluck, k % 2 == 0 ? -0.35 : 0.35)
                }
                if sec == "A" || sec == "B" {
                    for k in 0 ..< 8 { add(t0 + Double(k) * 0.5 * beat, 0.45 * beat, midi(deg, -1), k % 2 == 0 ? 0.75 : 0.6, .bass) }
                    for k in 0 ..< 4 { add(t0 + Double(k) * beat, 0.4, 0, 0.95, .kick) }
                    for at in [1.0, 3.0] { add(t0 + at * beat, 0.3, 0, 0.85, .snare) }
                    for k in 0 ..< 4 { add(t0 + (Double(k) + 0.5) * beat, 0.1, 0, 0.6, .hat, 0.25) }
                }
                if sec == "B" { melody(i, .lead, octave: 1, vel: 0.5, echo: true) }
            case .piano:
                for (k, d) in [0, 4, 7, 9, 11, 9, 7, 4].enumerated() {
                    let octave = d >= 7 ? 0 : -1
                    add(t0 + Double(k) * 0.5 * beat, 1.5 * beat, midi(deg + d - (d >= 7 ? 7 : 0), octave),
                        0.38 + (k % 4 == 0 ? 0.08 : 0.0), .piano, -0.25)
                }
                if sec == "A" || sec == "B" { melody(i, .piano, octave: 1, vel: 0.55, echo: false) }
            }
        }
    }

    /// La fréquence d'un degré de la gamme, `octave` octaves plus haut.
    private func midi(_ degree: Int, _ octave: Int) -> Double {
        // Division et reste arrondis vers le bas : un degré négatif descend d'une octave
        let index = ((degree % 7) + 7) % 7
        let o = (degree - index) / 7
        let semis = scale[index] + 12 * (o + octave)
        return 440.0 * pow(2.0, Double(root + semis - 69) / 12.0)
    }

    private func chord(_ bar: Int) -> Int { progression[(bar / chordBars) % progression.count] }

    /// I : introduction, A et B : couplets alternés par 8 mesures, O : fin.
    private func section(_ i: Int) -> Character {
        if i < intro { return "I" }
        if i >= outroFrom { return "O" }
        return ((i - intro) / 8) % 2 == 0 ? "A" : "B"
    }

    private mutating func add(_ at: Double, _ length: Double, _ freq: Double, _ vel: Double, _ instrument: Instrument, _ pan: Double = 0) {
        let rate = Double(sampleRate)
        let start = Int64((0.15 + at) * rate)
        if start >= frames { return }
        let len = max(Int64(length * rate), 1)
        let end = start + len + Int64(instrument.tail * rate)
        notes.append(Note(start: start, length: len, end: end, freq: freq, vel: vel, instrument: instrument,
                          left: cos((pan + 1) * Double.pi / 4), right: sin((pan + 1) * Double.pi / 4)))
    }

    /// La mélodie : le motif (2 mesures) posé sur l'accord de chaque mesure.
    private mutating func melody(_ i: Int, _ instrument: Instrument, octave: Int, vel: Double, echo: Bool) {
        let motif = section(i) == "B" ? motifB : motifA
        let half = (i - intro) % 2
        for (pos, len, step) in motif {
            if Int(pos / 4) != half { continue }
            let t = Double(i) * bar + pos.truncatingRemainder(dividingBy: 4) * beat
            let f = midi(chord(i) + step, octave)
            let v = vel * (0.85 + random.nextDouble() * 0.2)
            add(t, len * beat, f, v, instrument, random.nextDouble(-0.2, 0.2))
            if echo {
                add(t + beat * 0.75, len * beat, f, v * 0.35, instrument, -0.6)
                add(t + beat * 1.5, len * beat, f, v * 0.15, instrument, 0.6)
            }
        }
    }

    /// Un motif de deux mesures.
    private func motif() -> [Motif] {
        var positions = (0 ..< 16).map { Double($0) * 0.5 }.filter { p in
            let strong = p.truncatingRemainder(dividingBy: 1) == 0
            let chance = p.truncatingRemainder(dividingBy: 2) == 0 ? 0.85 : strong ? 0.55 : 0.3
            return random.nextDouble() < chance
        }
        if positions.isEmpty { positions = [0, 2, 4, 6] }
        var step = random.pick([0, 2, 4])
        return positions.enumerated().map { k, p in
            let next = k + 1 < positions.count ? positions[k + 1] : 8.0
            if k > 0 {
                step += random.pick([-2, -1, -1, 1, 1, 2])
                if p.truncatingRemainder(dividingBy: 1) == 0 {
                    let target = step
                    step = [0, 2, 4, 7].min { abs($0 - target) < abs($1 - target) }!
                }
                step = min(max(step, -2), 9)
            }
            return (p, min(max(next - p, 0.5), 2.0), step)
        }
    }
}

// MARK: - Synthèse

/// La table du sinus, sur un tour (une case de plus pour l'interpolation).
private nonisolated(unsafe) let sineTable: UnsafeMutablePointer<Double> = {
    let table = UnsafeMutablePointer<Double>.allocate(capacity: tableSize + 1)
    for i in 0 ... tableSize { table[i] = sin(2 * Double.pi * Double(i) / Double(tableSize)) }
    return table
}()

private nonisolated let tableSize = 4096

/// Le poids de chaque harmonique du piano (1/k^1.4).
private nonisolated let pianoPartials: [Double] = (0 ... 6).map { $0 == 0 ? 0 : 1 / pow(Double($0), 1.4) }

/// Sinus d'une phase exprimée en tours.
@inline(__always)
private nonisolated func s(_ turns: Double) -> Double {
    let x = (turns - turns.rounded(.down)) * Double(tableSize)
    let i = Int(x)
    let frac = x - Double(i)
    return sineTable[i] + (sineTable[i + 1] - sineTable[i]) * frac
}

private nonisolated func saw(_ turns: Double) -> Double {
    var v = 0.0
    for k in 1 ... 6 { v += s(Double(k) * turns) / Double(k) }
    return v
}

private nonisolated func envelope(_ t: Double, _ len: Double, _ attack: Double, _ release: Double) -> Double {
    let on = t < attack ? t / attack : 1
    if t <= len { return on }
    let held = len < attack ? len / attack : 1
    let k = 1 - (t - len) / release
    return k <= 0 ? 0 : held * k * k
}

/// Bruit blanc reproductible : la même trame donne toujours la même valeur.
private nonisolated func noise(_ frame: Int64, _ salt: Int64) -> Double {
    var z = UInt64(bitPattern: frame) &* 0x9E37_79B9_7F4A_7C15 &+ UInt64(bitPattern: salt) &* 0x632B_E59B_D9B4_E019
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    z ^= z >> 31
    return Double(z >> 11) / Double(UInt64(1) << 53) * 2 - 1
}

/// Saturation douce : jamais d'écrêtage franc.
private nonisolated func soft(_ x: Double) -> Double {
    let c = min(max(x, -3), 3)
    return c * (27 + c * c) / (27 + 9 * c * c)
}
