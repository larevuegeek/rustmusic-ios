import Foundation
import Testing
@testable import RustMusic

/// Les tris à clés calculées une fois doivent donner exactement l'ordre des tris directs (clés
/// recalculées à chaque comparaison), égalités comprises ; et les listes groupées, les mêmes
/// éléments que la construction naïve (portage de la partie composants de SortingTest.kt).
struct SortingTests {
    private let names = [
        "Zebra", "zebra", "Émilie", "emilie", "Ange", "ange", "Bach", "42nd Street", "…And Justice", "\"Heroes\"",
        "Ølafur", "  Spaces", "Café", "cafe", "B", "b", "",
    ]

    private func pick(_ r: inout SplitMix) -> String { names[Int(r.next() % UInt64(names.count))] }

    private func albums(_ seed: UInt64) throws -> [Album] {
        var r = SplitMix(seed)
        let rows: [[String: Any]] = (0..<200).map { i in
            var row: [String: Any] = [
                "id": "a\(i)", "library_id": 1, "title": pick(&r), "artist": pick(&r),
                "created_at": "2024-0\(1 + r.next() % 3)", "participation": r.next() % 5 == 0,
            ]
            if r.next() % 2 == 0 { row["year"] = 1960 + Int(r.next() % 5) }
            return row
        }
        return try JSONDecoder().decode([Album].self, from: JSONSerialization.data(withJSONObject: rows))
    }

    @Test func sortedByKeyGardeLOrdreDuTriDirectEgalitesComprises() {
        var r = SplitMix(1)
        let list = (0..<500).map { (pick(&r), $0) }
        let direct = list.sorted { $0.0.lowercased() < $1.0.lowercased() }
        #expect(list.sortedByKey { $0.0.lowercased() }.map(\.1) == direct.map(\.1))
        #expect([1].sortedByKey { $0 } == [1])
        #expect([Int]().sortedByKey { $0 }.isEmpty)
    }

    @Test func triDesAlbumsIdentiqueAuTriDirect() throws {
        func letter(_ s: String) -> Character { s.initial == "#" ? " " : s.initial }
        for seed in 0..<5 {
            let list = try albums(UInt64(seed))
            let title = list.sorted { (letter($0.title), $0.title.lowercased()) < (letter($1.title), $1.title.lowercased()) }
            let artist = list.sorted {
                (letter($0.artist), $0.artist.lowercased(), $0.year ?? 0) < (letter($1.artist), $1.artist.lowercased(), $1.year ?? 0)
            }
            #expect(list.sortedFor(.title).map(\.id) == title.map(\.id))
            #expect(list.sortedFor(.artist).map(\.id) == artist.map(\.id))
            #expect(list.sortedFor(.year).map(\.id) == list.sorted { ($0.year ?? 0) > ($1.year ?? 0) }.map(\.id))
        }
    }

    @Test func laLettreDIndexEstSansAccent() {
        #expect("Émilie".initial == "E")
        #expect("  spaces".initial == "S")
        #expect("42nd Street".initial == "#")
        #expect("Ølafur".initial == "#")
        #expect("".initial == "#")
    }

    /// La construction naïve : lettres, rangées ou lignes, avec leurs clés.
    private func naiveKeys(_ list: [Album], letter: ((Album) -> Character)?, columns: Int?) -> [AnyHashable] {
        var groups: [(Character?, [Album])] = []
        if let letter {
            var order: [Character] = []
            var members: [Character: [Album]] = [:]
            for a in list {
                let l = letter(a)
                if members[l] == nil { order.append(l) }
                members[l, default: []].append(a)
            }
            groups = order.sorted { ($0 == "#" ? " " : $0) < ($1 == "#" ? " " : $1) }.map { ($0, members[$0]!) }
        } else {
            groups = [(nil, list)]
        }
        var keys: [AnyHashable] = []
        for (l, members) in groups {
            if let l { keys.append("alh-\(l)") }
            if let columns {
                for start in stride(from: 0, to: members.count, by: columns) {
                    keys.append("alr-" + members[start..<min(start + columns, members.count)].map(\.id).joined(separator: ", "))
                }
            } else {
                keys += members.map { AnyHashable("al-" + $0.id) }
            }
        }
        return keys
    }

    @Test func listeGroupeeIdentiqueALaConstructionNaive() throws {
        let list = try albums(11).filter { !$0.participation }.sortedFor(.title)
        let letter = { (a: Album) in a.title.initial }
        for columns in [nil, 2, 3] as [Int?] {
            let layout = albumLayout(list, letter: letter, columns: columns)
            #expect(layout.entries.map(\.key) == naiveKeys(list, letter: letter, columns: columns))
            #expect(layout.size == list.count)
            // Chaque élément une fois, dans l'ordre
            let flat = layout.entries.flatMap { e -> [Album] in
                switch e {
                case .cells(let items, _): items
                case .single(let item, _): [item]
                case .header: []
                }
            }
            #expect(flat.map(\.id) == list.map(\.id))
            // « # » en premier, et chaque lettre pointe sur son titre
            #expect(layout.letters.first == "#")
            for (l, i) in layout.start {
                guard case .header(let h, _) = layout.entries[i] else { Issue.record("pas un titre"); continue }
                #expect(h == l)
            }
            for (i, e) in layout.entries.enumerated() { #expect(layout.localOf[e.key] == i) }
        }
        // Sans lettre : ni titres ni alphabet
        let plain = letterLayout(list, letter: nil, columns: nil, headerKey: { AnyHashable($0) }, rowKey: { _ in AnyHashable(0) }, itemKey: { AnyHashable($0.id) })
        #expect(plain.letters.isEmpty && plain.start.isEmpty)
        #expect(plain.entries.map(\.key) == list.map { AnyHashable($0.id) })
    }
}

/// Générateur pseudo-aléatoire à graine (SplitMix64) : des données de test reproductibles.
private struct SplitMix {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
