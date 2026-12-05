import Foundation
import Testing
@testable import RustMusic

@MainActor
struct SearchHistoryTests {
    private func result(_ type: String, _ id: String, _ title: String) throws -> SearchResult {
        let json = #"{"id":"\#(id)","result_type":"\#(type)","title":"\#(title)","library_id":1}"#
        return try JSONDecoder().decode(SearchResult.self, from: Data(json.utf8))
    }

    @Test func newestFirstWithoutDuplicates() throws {
        let album = try result("album", "a1", "Café du matin")
        var list: [SearchHistoryEntry] = []
        list = searchHistoryAdding(.query("lam"), to: list)
        list = searchHistoryAdding(.result(album), to: list)
        // La même saisie (autre casse) remonte au lieu d'être doublée
        list = searchHistoryAdding(.query("LAM"), to: list)
        #expect(list.map(\.id) == ["q:lam", "album-a1"])
        #expect(list.first?.query == "LAM")
    }

    @Test func keepsOnlyTheMostRecent() {
        var list: [SearchHistoryEntry] = []
        for i in 0..<20 { list = searchHistoryAdding(.query("q\(i)"), to: list, limit: 12) }
        #expect(list.count == 12)
        #expect(list.first?.query == "q19")
        #expect(list.last?.query == "q8")
    }

    @Test func persistsPerProfile() throws {
        let defaults = try #require(UserDefaults(suiteName: "SearchHistoryTests"))
        defaults.removePersistentDomain(forName: "SearchHistoryTests")
        let artist = try result("artist", "ar1", "Les Lampions")

        let history = SearchHistory(defaults: defaults)
        history.add(.result(artist), profil: 1)
        history.add(.query("pluie"), profil: 2)

        // Relue depuis les préférences : chaque profil garde la sienne
        let reloaded = SearchHistory(defaults: defaults)
        #expect(reloaded.entries(profil: 1).map(\.id) == ["artist-ar1"])
        #expect(reloaded.entries(profil: 1).first?.result?.title == "Les Lampions")
        #expect(reloaded.entries(profil: 2).map(\.id) == ["q:pluie"])

        reloaded.remove(.query("pluie"), profil: 2)
        reloaded.clear(profil: 1)
        let cleared = SearchHistory(defaults: defaults)
        #expect(cleared.entries(profil: 1).isEmpty)
        #expect(cleared.entries(profil: 2).isEmpty)
        defaults.removePersistentDomain(forName: "SearchHistoryTests")
    }
}
