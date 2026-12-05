import Foundation

/// Les tris d'une liste d'albums (bibliothèque, page d'un genre).
nonisolated enum AlbumSort: String, CaseIterable, Identifiable, Sendable {
    case recent, title, artist, year, quality

    var id: String { rawValue }

    var label: String {
        switch self {
        case .recent: String(localized: "Ajout récent", comment: "Tri des albums : les derniers ajoutés d'abord")
        case .title: String(localized: "Titre", comment: "Tri des albums : par titre")
        case .artist: String(localized: "Artiste", comment: "Tri des albums : par artiste")
        case .year: String(localized: "Année", comment: "Tri des albums : par année")
        case .quality: String(localized: "Qualité", comment: "Tri des albums : par qualité audio")
        }
    }
}

nonisolated extension String {
    /// La lettre d'index d'un nom, sans accent (« É » → « E ») ; « # » pour un chiffre ou un signe.
    var initial: Character {
        guard let first = trimmingCharacters(in: .whitespacesAndNewlines).first,
              let scalar = String(first).decomposedStringWithCanonicalMapping.unicodeScalars.first
        else { return "#" }
        let upper = Character(String(scalar).uppercased())
        return ("A"..."Z").contains(upper) ? upper : "#"
    }

    /// La lettre d'un nom pour le tri : « # » passe avant « A ».
    fileprivate var sortInitial: Character {
        let c = initial
        return c == "#" ? " " : c
    }
}

nonisolated extension Array {
    /// Trié selon `areInIncreasingOrder` appliqué à une clé calculée une seule fois par élément
    /// (minuscules, lettre sans accent…), pas à chaque comparaison. Tri stable : à égalité de clé,
    /// l'ordre d'origine est gardé.
    func sortedByKey<K>(by areInIncreasingOrder: (K, K) -> Bool, _ key: (Element) -> K) -> [Element] {
        if count < 2 { return self }
        let keyed = enumerated().map { (offset: $0.offset, key: key($0.element), element: $0.element) }
        return keyed.sorted { a, b in
            if areInIncreasingOrder(a.key, b.key) { return true }
            if areInIncreasingOrder(b.key, a.key) { return false }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// `sortedByKey` dans l'ordre naturel de la clé.
    func sortedByKey<K: Comparable>(_ key: (Element) -> K) -> [Element] {
        sortedByKey(by: <, key)
    }
}

nonisolated extension Array where Element == Album {
    /// Les derniers albums ajoutés (sans les participations), du plus récent au plus ancien. Tri
    /// stable : l'ordre ne change pas d'un chargement à l'autre.
    func recentlyAdded(limit: Int) -> [Album] {
        Array(filter { !$0.participation }.sortedByKey(by: >) { $0.createdAt ?? "" }.prefix(limit))
    }

    /// Les albums dans l'ordre de `sort` (stable, comme sur Android).
    func sortedFor(_ sort: AlbumSort) -> [Album] {
        switch sort {
        case .recent:
            return sortedByKey(by: >) { $0.createdAt ?? "" }
        case .title:
            // Lettre d'index puis nom : « # » (chiffres, signes) avant « A »
            return sortedByKey(by: { ($0.0, $0.1) < ($1.0, $1.1) }) { ($0.title.sortInitial, $0.title.lowercased()) }
        case .artist:
            return sortedByKey(by: { ($0.0, $0.1, $0.2) < ($1.0, $1.1, $1.2) }) {
                ($0.artist.sortInitial, $0.artist.lowercased(), $0.year ?? 0)
            }
        case .year:
            return sortedByKey(by: >) { $0.year ?? 0 }
        case .quality:
            // DSD d'abord, puis profondeur et fréquence ; à égalité, les plus récents
            return sortedByKey(by: { ($0.0, $0.1, $0.2, $0.3) > ($1.0, $1.1, $1.2, $1.3) }) {
                ($0.maxBits == 1 ? 1 : 0, $0.maxBits ?? 0, $0.maxSampleRate ?? 0, $0.createdAt ?? "")
            }
        }
    }
}
