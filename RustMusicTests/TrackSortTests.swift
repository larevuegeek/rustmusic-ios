import Foundation
import Testing
@testable import RustMusic

/// Les tris de titres à clés calculées une fois (`sortedFor(TrackSort)`) doivent donner
/// exactement l'ordre des tris directs, égalités comprises (portage de la partie ui/detail de
/// SortingTest.kt).
struct TrackSortTests {
    private let names = [
        "Zebra", "zebra", "Émilie", "emilie", "Ange", "ange", "Bach", "42nd Street", "…And Justice", "\"Heroes\"",
        "Ølafur", "  Spaces", "Café", "cafe", "B", "b", "",
    ]

    private func pick(_ r: inout SeededRandom) -> String { names[Int(r.next() % UInt64(names.count))] }

    private func tracks() -> [Track] {
        var r = SeededRandom(seed: 7)
        return (0..<300).map { i in
            let title = pick(&r)
            let artist: String? = r.next() % 2 == 0 ? pick(&r) : nil
            let album: String? = r.next() % 2 == 0 ? pick(&r) : nil
            let n = Int(r.next() % 4)
            return Track(
                id: "t\(i)", path: "/music/t\(i).flac", title: title, artist: artist, album: album,
                trackNumber: n > 0 ? n : nil, discNumber: 1 + Int(r.next() % 2)
            )
        }
    }

    /// Le tri direct de référence, stable comme `sortedBy` de Kotlin.
    private func stable<T>(_ list: [T], _ less: (T, T) -> Bool) -> [T] {
        list.enumerated().sorted { a, b in
            if less(a.element, b.element) { return true }
            if less(b.element, a.element) { return false }
            return a.offset < b.offset
        }.map(\.element)
    }

    @Test func triDesTitresIdentiqueAuTriDirect() {
        let list = tracks()
        let ids = { (l: [Track]) in l.map(\.id) }
        let trim = { (t: Track) in String(t.title.drop { !$0.isLetter && !$0.isNumber }).lowercased() }

        #expect(ids(list.sortedFor(.order) { $0 }) == ids(list))
        #expect(ids(list.sortedFor(.title) { $0 }) == ids(stable(list) { $0.title.lowercased() < $1.title.lowercased() }))
        #expect(ids(list.sortedFor(.title, title: trim) { $0 }) == ids(stable(list) { trim($0) < trim($1) }))
        #expect(ids(list.sortedFor(.artist) { $0 }) == ids(stable(list) {
            ($0.artist?.lowercased() ?? "", $0.album?.lowercased() ?? "", $0.trackNumber ?? 0)
                < ($1.artist?.lowercased() ?? "", $1.album?.lowercased() ?? "", $1.trackNumber ?? 0)
        }))
        #expect(ids(list.sortedFor(.album) { $0 }) == ids(stable(list) {
            ($0.album?.lowercased() ?? "", $0.discNumber, $0.trackNumber ?? 0)
                < ($1.album?.lowercased() ?? "", $1.discNumber, $1.trackNumber ?? 0)
        }))
    }

    @Test func triAvecLaPositionDOrigine() {
        // Avec leur position d'origine, comme dans une playlist
        let indexed = Array(tracks().enumerated())
        let sorted = indexed.sortedFor(.title) { $0.element }
        let reference = stable(indexed) { $0.element.title.lowercased() < $1.element.title.lowercased() }
        #expect(sorted.map(\.offset) == reference.map(\.offset))
    }

    @Test func triParDureeDuPlusLongAuPlusCourt() {
        let list = [
            Track(id: "a", path: "/a", title: "A", duration: 120),
            Track(id: "b", path: "/b", title: "B", duration: 300),
            Track(id: "c", path: "/c", title: "C"),
            Track(id: "d", path: "/d", title: "D", duration: 300),
        ]
        #expect(list.sortedFor(.duration) { $0 }.map(\.id) == ["b", "d", "a", "c"])
    }

    @Test func libellesDesTris() {
        #expect(TrackSort.allCases.map { $0.label(order: "Ordre du mix") } == ["Ordre du mix", "Titre", "Artiste", "Album", "Durée"])
    }
}
