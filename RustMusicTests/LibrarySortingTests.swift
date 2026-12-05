import Foundation
import Testing
@testable import RustMusic

/// Les tris de la bibliothèque à clés calculées une fois doivent donner exactement l'ordre des
/// tris directs, égalités comprises (portage de la partie dossiers de SortingTest.kt) ; et le fil
/// d'Ariane des dossiers.
struct LibrarySortingTests {
    private let names = [
        "Zebra", "zebra", "Émilie", "emilie", "Ange", "ange", "Bach", "42nd Street", "…And Justice", "\"Heroes\"",
        "Ølafur", "  Spaces", "Café", "cafe", "B", "b", "",
    ]

    private func pick(_ r: inout LibrarySplitMix) -> String { names[Int(r.next() % UInt64(names.count))] }

    @Test func triDesDossiersIdentiqueAuTriDirect() {
        var r = LibrarySplitMix(3)
        let folders = (0..<150).map { i -> DirEntry in
            let name = pick(&r)
            let preview = FolderPreview(trackCount: Int64(r.next() % 4), albumCount: Int64(r.next() % 3))
            return DirEntry(name: name, path: "/m/\(i)", isDir: true, preview: r.next() % 6 > 0 ? preview : nil)
        }
        // Tri stable de référence : la clé, puis la position d'origine
        func stable(_ before: (DirEntry, DirEntry) -> Bool?) -> [String] {
            folders.enumerated().sorted { a, b in before(a.element, b.element) ?? (a.offset < b.offset) }.map(\.element.path)
        }
        func byName(_ a: DirEntry, _ b: DirEntry) -> Bool? {
            let x = a.name.lowercased(), y = b.name.lowercased()
            return x == y ? nil : x < y
        }
        func countThenName(_ count: @escaping (DirEntry) -> Int64) -> (DirEntry, DirEntry) -> Bool? {
            { a, b in count(a) != count(b) ? count(a) > count(b) : byName(a, b) }
        }
        #expect(folders.sortedFor(.name).map(\.path) == stable(byName))
        #expect(folders.sortedFor(.tracks).map(\.path) == stable(countThenName { $0.preview?.trackCount ?? 0 }))
        #expect(folders.sortedFor(.albums).map(\.path) == stable(countThenName { $0.preview?.albumCount ?? 0 }))
    }

    @Test func triDesDossiersParQualite() {
        let folders = [
            DirEntry(name: "mp3", path: "/a", isDir: true, preview: FolderPreview(bestFormat: "mp3", bestRate: 44100)),
            DirEntry(name: "cd", path: "/b", isDir: true, preview: FolderPreview(bestFormat: "flac", bestBits: 16, bestRate: 44100)),
            DirEntry(name: "dsd", path: "/c", isDir: true, preview: FolderPreview(bestFormat: "dsf", bestBits: 1, bestRate: 2_822_400)),
            DirEntry(name: "hires", path: "/d", isDir: true, preview: FolderPreview(bestFormat: "flac", bestBits: 24, bestRate: 96000)),
            DirEntry(name: "vide", path: "/e", isDir: true),
        ]
        #expect(folders.sortedFor(.quality).map(\.name) == ["dsd", "hires", "cd", "mp3", "vide"])
    }

    @Test func filDArianeDUnDossierImporteSeul() {
        let root = FolderView(libraryId: 1, roots: ["/musique"], path: nil, folders: [], tracks: [])
        #expect(root.crumbs == [FolderCrumb(label: "Dossiers", path: nil)])
        let deep = FolderView(libraryId: 1, roots: ["/musique"], path: "/musique/Jazz/Miles Davis", folders: [], tracks: [])
        #expect(deep.crumbs == [
            FolderCrumb(label: "musique", path: nil),
            FolderCrumb(label: "Jazz", path: "/musique/Jazz"),
            FolderCrumb(label: "Miles Davis", path: "/musique/Jazz/Miles Davis"),
        ])
    }

    @Test func filDArianeDePlusieursDossiersImportes() {
        let roots = ["/a/musique/", "D:\\Hi-Res"]
        #expect(FolderView(libraryId: 1, roots: roots, path: nil, folders: [], tracks: []).crumbs == [FolderCrumb(label: "Dossiers", path: nil)])
        let win = FolderView(libraryId: 1, roots: roots, path: "D:\\Hi-Res\\Bach\\BWV 1007", folders: [], tracks: [])
        #expect(win.crumbs == [
            FolderCrumb(label: "Dossiers", path: nil),
            FolderCrumb(label: "Hi-Res", path: "D:\\Hi-Res"),
            FolderCrumb(label: "Bach", path: "D:\\Hi-Res\\Bach"),
            FolderCrumb(label: "BWV 1007", path: "D:\\Hi-Res\\Bach\\BWV 1007"),
        ])
        // Hors des dossiers importés : le dossier seul
        let outside = FolderView(libraryId: 1, roots: roots, path: "/ailleurs/x/", folders: [], tracks: [])
        #expect(outside.crumbs == [FolderCrumb(label: "Dossiers", path: nil), FolderCrumb(label: "x", path: "/ailleurs/x/")])
    }

    @Test func triDesPlaylists() {
        func playlist(_ id: Int64, _ name: String, tracks: Int64, duration: Int64) -> Playlist {
            var p = try! JSONDecoder().decode(Playlist.self, from: Data(#"{"id": \#(id), "name": "\#(name)"}"#.utf8))
            p.trackCount = tracks
            p.duration = duration
            return p
        }
        let list = [playlist(1, "b", tracks: 3, duration: 10), playlist(2, "A", tracks: 3, duration: 50), playlist(3, "c", tracks: 9, duration: 5)]
        #expect(list.sortedFor(LibraryPlaylistSort.order).map(\.id) == [1, 2, 3])
        #expect(list.sortedFor(LibraryPlaylistSort.name).map(\.id) == [2, 1, 3])
        #expect(list.sortedFor(LibraryPlaylistSort.tracks).map(\.id) == [3, 2, 1])
        #expect(list.sortedFor(LibraryPlaylistSort.duration).map(\.id) == [2, 1, 3])
    }
}

/// Générateur pseudo-aléatoire à graine (SplitMix64) : des données de test reproductibles.
private struct LibrarySplitMix {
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
