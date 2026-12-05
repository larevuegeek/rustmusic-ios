import Foundation

/// Les gains ReplayGain du fichier (en dB), lus dans ses tags bruts.
nonisolated struct Gains: Sendable, Hashable {
    var track: Float?
    var album: Float?
}

nonisolated enum ReplayGain {
    static let trackGain = "REPLAYGAIN_TRACK_GAIN"
    static let albumGain = "REPLAYGAIN_ALBUM_GAIN"

    /// Gain appliqué aux fichiers sans ReplayGain : le niveau médian de la bibliothèque (−7,5 dB),
    /// pour qu'ils ne sonnent pas plus fort que les autres.
    static let fallbackDb: Float = -7.5

    static func customTags(_ tags: String?) -> [(String, String)] {
        guard let tags, tags.trimmingCharacters(in: .whitespaces).hasPrefix("{"),
              let data = tags.data(using: .utf8),
              let json = try? JSONDecoder().decode(JSONValue.self, from: data),
              let list = json["custom_tags"]?.arrayValue
        else { return [] }
        return list.compactMap { pair in
            guard let a = pair.arrayValue, a.count >= 2, let k = a[0].stringValue, let v = a[1].stringValue else { return nil }
            return (k.uppercased(), v)
        }
    }

    /// « -6.43 dB » → −6,43 ; les valeurs absurdes (99999…) sont ignorées.
    static func decibels(_ value: String?) -> Float? {
        guard let value,
              let range = value.range(of: #"[-+]?\d+([.,]\d+)?"#, options: .regularExpression),
              let db = Float(value[range].replacingOccurrences(of: ",", with: "."))
        else { return nil }
        return (-30...20).contains(db) ? db : nil
    }

    /// Le facteur de volume (0…1) d'un morceau, selon le mode.
    static func factor(_ gains: Gains, mode: Normalization) -> Float {
        if mode == .off { return 1 }
        let db: Float = switch mode {
        case .album: gains.album ?? gains.track ?? fallbackDb
        default: gains.track ?? gains.album ?? fallbackDb
        }
        // Le volume ne peut que baisser : un morceau trop faible garde son niveau d'origine
        return min(pow(10, db / 20), 1)
    }
}

nonisolated extension Track {
    var gains: Gains {
        let tags = Dictionary(ReplayGain.customTags(tags), uniquingKeysWith: { a, _ in a })
        return Gains(track: ReplayGain.decibels(tags[ReplayGain.trackGain]), album: ReplayGain.decibels(tags[ReplayGain.albumGain]))
    }

    /// Des tags bruts réduits au ReplayGain : ce que garde la file d'attente enregistrée.
    func gainTagsOnly() -> String? {
        let keep = ReplayGain.customTags(tags).filter { $0.0 == ReplayGain.trackGain || $0.0 == ReplayGain.albumGain }
        if keep.isEmpty { return nil }
        let json = JSONValue.object(["custom_tags": .array(keep.map { .array([.string($0.0), .string($0.1)]) })])
        return (try? AppJSON.encode(json)).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// Le morceau tel que le garde une file enregistrée (sans ses tags bruts, sauf le ReplayGain).
    var forQueue: Track {
        var t = self
        t.tags = gainTagsOnly()
        return t
    }
}
