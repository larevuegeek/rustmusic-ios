import SwiftUI

// MARK: - Qualité (logique pure)

/// La qualité d'un fichier : son libellé (« Hi-Res 24/96 », « Lossless », « MP3 »), et ses deux
/// drapeaux, qui choisissent la couleur des badges (or pour le Hi-Res, vert pour le sans perte).
nonisolated struct Quality: Hashable, Sendable {
    var label: String
    var hiRes: Bool
    var lossless: Bool

    private static let losslessFormats: Set<String> = ["flac", "alac", "wav", "aiff", "aif", "ape", "wv", "wavpack", "tta", "dsf", "dff", "dsd", "iso"]
    private static let dsdFormats: Set<String> = ["dsf", "dff", "dsd", "iso"]

    /// La qualité d'après le format (extension ou codec) et les mesures ; nil sans rien de connu.
    static func of(_ format: String?, bits: Int?, rate: Int?) -> Quality? {
        var f = format?.lowercased()
        if let s = f, s.hasPrefix(".") { f = String(s.dropFirst()) }
        let b = bits ?? 0
        let r = rate ?? 0
        // Format inconnu : on se fie aux mesures ; connu, il doit être sans perte (un MP3 à 96 kHz n'est pas du Hi-Res)
        let losslessFormat = f.map { losslessFormats.contains($0) } ?? true
        let dsd = f.map { dsdFormats.contains($0) } == true || (b == 1 && losslessFormat)
        if dsd { return Quality(label: "DSD", hiRes: true, lossless: true) }
        let hiRes = (b > 16 || r > 48000) && losslessFormat
        let lossless = f.map { losslessFormats.contains($0) } == true || hiRes
        let k = formatKhz(r)
        if hiRes {
            let detail = b > 0 ? k.map { " \(b)/\($0)" } ?? "" : ""
            return Quality(label: "Hi-Res" + detail, hiRes: true, lossless: true)
        }
        if lossless { return Quality(label: "Lossless", hiRes: false, lossless: true) }
        if let f { return Quality(label: f.uppercased(), hiRes: false, lossless: false) }
        return nil
    }
}

nonisolated extension Track {
    /// La qualité du fichier (badge, étiquette).
    var quality: Quality? { Quality.of(audioFormat ?? self.extension, bits: bitsPerSample, rate: sampleRate) }

    /// Le format affichable : « FLAC », « MP3 » (sans le point d'une extension).
    var formatName: String? {
        guard var f = audioFormat ?? self.extension else { return nil }
        if f.hasPrefix(".") { f.removeFirst() }
        return f.isEmpty ? nil : f.uppercased()
    }

    /// « FLAC · 24 bit · 96 kHz » : la ligne technique du lecteur.
    var qualityLine: String? {
        let parts = [
            formatName,
            bitsPerSample.flatMap { $0 > 1 ? "\($0) bit" : nil },
            formatKhz(sampleRate).map { "\($0) kHz" },
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

nonisolated extension Album {
    /// Un album n'a de badge que s'il est Hi-Res (le sans perte est la norme d'une bibliothèque).
    var quality: Quality? {
        guard (maxBits ?? 0) > 16 || (maxSampleRate ?? 0) > 48000 else { return nil }
        return Quality.of("flac", bits: maxBits.map { Int($0) }, rate: maxSampleRate.map { Int($0) })
    }
}

// MARK: - Étiquettes

/// Étiquette plate en mono (sans bordure) : « 24/96 », « FLAC », « ACTIVÉE ».
struct FlatTag: View {
    var text: String
    var foreground: Color
    var background: Color

    init(_ text: String, foreground: Color, background: Color) {
        self.text = text
        self.foreground = foreground
        self.background = background
    }

    var body: some View {
        Text(text)
            .font(.rm(.mono, size: 9.5, weight: .semibold, relativeTo: .caption2))
            .tracking(0.38)
            .lineLimit(1)
            .foregroundStyle(foreground)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(background, in: .rect(cornerRadius: 5))
    }
}

/// Badge de qualité : or pour le Hi-Res, vert pour le sans perte, neutre sinon. `onDark` : posé
/// sur une image sombre (lecteur). `text` remplace le libellé de la qualité.
struct QualityBadge: View {
    var quality: Quality?
    var onDark: Bool = false
    var text: String? = nil
    @Environment(\.palette) private var rm

    init(_ quality: Quality?, onDark: Bool = false, text: String? = nil) {
        self.quality = quality
        self.onDark = onDark
        self.text = text
    }

    var body: some View {
        if let q = quality {
            let (fg, bg, border) = colors(q)
            Text((text ?? q.label).uppercased())
                .font(.rm(.mono, size: 10, weight: .semibold, relativeTo: .caption2))
                .tracking(0.6)
                .lineLimit(1)
                .foregroundStyle(fg)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(bg, in: .rect(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(border, lineWidth: 1))
        }
    }

    private func colors(_ q: Quality) -> (Color, Color, Color) {
        if onDark {
            return q.hiRes ? (.gold, Color.gold.opacity(0.12), .clear) : (.white.opacity(0.8), .white.opacity(0.08), .clear)
        }
        if q.hiRes { return (rm.gold, rm.goldBg, rm.goldBorder) }
        if q.lossless { return (rm.lossless, rm.losslessBg, rm.accentBorder) }
        return (rm.secondary, rm.surface, rm.borderStrong)
    }
}

/// Étiquette de format plate : or « 24/96 » pour le Hi-Res, vert « FLAC » pour le sans perte,
/// neutre « MP3 320 » (format et débit) pour le compressé.
struct FormatTag: View {
    var track: Track
    @Environment(\.palette) private var rm

    init(_ track: Track) { self.track = track }

    var body: some View {
        if let text = track.formatTagText {
            let q = track.quality
            if q?.hiRes == true {
                FlatTag(text, foreground: rm.gold, background: rm.goldBg)
            } else if q?.lossless == true {
                FlatTag(text, foreground: rm.lossless, background: rm.losslessBg)
            } else {
                FlatTag(text, foreground: rm.secondary, background: rm.label.opacity(0.07))
            }
        }
    }
}

extension Track {
    /// Le texte de l'étiquette de format : « DSD », « 24/96 » (Hi-Res), « FLAC » (sans perte),
    /// « MP3 320 » (format et débit) ; nil sans format connu.
    var formatTagText: String? {
        guard let format = formatName else { return nil }
        let q = quality
        if q?.hiRes == true && q?.label == "DSD" { return "DSD" }
        if q?.hiRes == true {
            let parts = [bitsPerSample.flatMap { $0 > 1 ? "\($0)" : nil }, formatKhz(sampleRate)].compactMap { $0 }
            return parts.isEmpty ? "HI-RES" : parts.joined(separator: "/")
        }
        if q?.lossless == true { return format }
        return [format, kbps(bitrate).map(String.init)].compactMap { $0 }.joined(separator: " ")
    }
}

/// Étiquette plate d'un album ou d'un morceau Hi-Res : or « 24/96 » (ou « DSD »), rien sinon.
struct QualityTag: View {
    var quality: Quality?
    @Environment(\.palette) private var rm

    init(_ quality: Quality?) { self.quality = quality }

    var body: some View {
        if let q = quality, q.hiRes {
            let detail = q.label.hasPrefix("Hi-Res") ? String(q.label.dropFirst("Hi-Res".count)).trimmingCharacters(in: .whitespaces) : q.label
            FlatTag(q.label == "DSD" ? "DSD" : (detail.isEmpty ? "HI-RES" : detail), foreground: rm.gold, background: rm.goldBg)
        }
    }
}
