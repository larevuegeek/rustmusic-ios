import Foundation
import Observation

/// Une recherche récente : un résultat ouvert (artiste, album, morceau) ou une saisie validée.
nonisolated struct SearchHistoryEntry: Codable, Hashable, Sendable, Identifiable {
    var query: String?
    var result: SearchResult?

    static func query(_ q: String) -> SearchHistoryEntry { SearchHistoryEntry(query: q, result: nil) }
    static func result(_ r: SearchResult) -> SearchHistoryEntry { SearchHistoryEntry(query: nil, result: r) }

    /// Le même résultat, ou la même saisie sans tenir compte de la casse, n'apparaît qu'une fois.
    var id: String {
        if let result { return "\(result.type)-\(result.id)" }
        return "q:" + (query ?? "").lowercased()
    }
}

/// Ajoute `entry` en tête de l'historique : une entrée identique remonte au lieu d'être doublée,
/// et seules les `limit` plus récentes restent.
nonisolated func searchHistoryAdding(_ entry: SearchHistoryEntry, to list: [SearchHistoryEntry], limit: Int = 12) -> [SearchHistoryEntry] {
    Array(([entry] + list.filter { $0.id != entry.id }).prefix(limit))
}

/// L'historique des recherches, propre à chaque profil, gardé dans les préférences de l'appareil.
@Observable
final class SearchHistory {
    /// Les entrées de chaque profil (« - » : aucun profil), les plus récentes d'abord.
    private(set) var byProfil: [String: [SearchHistoryEntry]]
    @ObservationIgnored private let defaults: UserDefaults

    nonisolated static let key = "rustmusic.searchHistory"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        byProfil = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: [SearchHistoryEntry]].self, from: $0) } ?? [:]
    }

    func entries(profil: Int64?) -> [SearchHistoryEntry] { byProfil[Self.slot(profil)] ?? [] }

    func add(_ entry: SearchHistoryEntry, profil: Int64?) {
        byProfil[Self.slot(profil)] = searchHistoryAdding(entry, to: entries(profil: profil))
        save()
    }

    func remove(_ entry: SearchHistoryEntry, profil: Int64?) {
        byProfil[Self.slot(profil)] = entries(profil: profil).filter { $0.id != entry.id }
        save()
    }

    func clear(profil: Int64?) {
        byProfil[Self.slot(profil)] = nil
        save()
    }

    private static func slot(_ profil: Int64?) -> String { profil.map(String.init) ?? "-" }

    private func save() {
        if let data = try? JSONEncoder().encode(byProfil) { defaults.set(data, forKey: Self.key) }
    }
}
