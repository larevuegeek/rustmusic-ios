import Foundation
import Testing
@testable import RustMusic

/// Accueil, Mix, Bibliothèque et Recherche : l'assemblage de l'accueil, le meilleur résultat d'une
/// recherche, les listes numérotées, le menu des champs d'un mix et les valeurs dérivées gardées.
struct BrowseScreensTests {
    // MARK: Données

    private func decode<T: Decodable>(_ type: T.Type, _ json: [String: Any]) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func album(
        _ id: String, title: String, artist: String = "", cover: String? = nil, participation: Bool = false, createdAt: String? = nil
    ) throws -> Album {
        var json: [String: Any] = ["id": id, "library_id": 1, "title": title, "artist": artist, "participation": participation]
        json["cover_url"] = cover
        json["created_at"] = createdAt
        return try decode(Album.self, json)
    }

    private func recent(_ path: String, album: String? = nil, artist: String? = nil, thumbnail: String? = nil) throws -> RecentFile {
        var json: [String: Any] = ["id": 1, "path": path]
        json["album"] = album
        json["artist"] = artist
        json["thumbnail_path"] = thumbnail
        return try decode(RecentFile.self, json)
    }

    private func playlist(_ id: Int64, pinned: Bool) throws -> Playlist {
        try decode(Playlist.self, ["id": id, "name": "P\(id)", "pinned": pinned])
    }

    private func genre(_ name: String, tracks: Int) throws -> GenreMix {
        try decode(GenreMix.self, ["nom": name, "titres": tracks, "artistes": 1])
    }

    private func result(_ id: String, _ type: String, _ title: String, subtitle: String? = nil, thumbnail: String? = nil) throws -> SearchResult {
        var json: [String: Any] = ["id": id, "result_type": type, "title": title]
        json["subtitle"] = subtitle
        json["thumbnail_path"] = thumbnail
        return try decode(SearchResult.self, json)
    }

    private func track(_ id: String) -> Track { Track(id: id, path: "/m/\(id).flac", title: id) }

    private func home(
        recent: [RecentFile] = [], genres: [GenreMix] = [], albums: [Album] = [], playlists: [Playlist] = []
    ) -> HomeData {
        HomeData(libraryId: 1, recent: recent, genres: genres, pins: [], albums: albums, playlists: playlists, covers: [:], featured: [])
    }

    // MARK: Accueil

    @Test func accueilEcoutesSansDoublonVingtAuPlus() throws {
        let list = try (0..<30).map { try recent("/m/\($0 % 25).flac") }
        let data = home(recent: list)
        #expect(data.recent.count == 20)
        #expect(Set(data.recent.map(\.path)).count == 20)
        #expect(data.recent.first?.path == "/m/0.flac")
    }

    @Test func accueilPochetteDesEcoutes() throws {
        let albums = [
            try album("1", title: "Kind of Blue", artist: "Autre", cover: "autre.jpg"),
            try album("2", title: "kind of blue", artist: "Miles Davis", cover: "miles.jpg"),
            try album("3", title: "Sans pochette", artist: "X"),
            try album("4", title: "Seul titre", artist: "Y", cover: "titre.jpg"),
        ]
        let list = [
            try recent("/a", album: "Kind Of Blue", artist: "MILES DAVIS"),
            try recent("/b", album: "Kind of Blue", thumbnail: "propre.jpg"),
            try recent("/c", album: "Seul titre", artist: "Inconnu"),
            try recent("/d", album: "Sans pochette", artist: "X"),
        ]
        let covers = home(recent: list, albums: albums).recentCovers
        // Même titre et même artiste d'abord, sans tenir compte de la casse
        #expect(covers["/a"] == "miles.jpg")
        // La pochette du fichier passe avant celle de l'album
        #expect(covers["/b"] == "propre.jpg")
        // Sinon un album du même titre, quel qu'en soit l'artiste
        #expect(covers["/c"] == "titre.jpg")
        // Un album sans pochette n'en prête pas
        #expect(covers["/d"] == nil)
    }

    @Test func accueilPlaylistsEpingleesDAbord() throws {
        let list = [try playlist(1, pinned: false), try playlist(2, pinned: true), try playlist(3, pinned: false), try playlist(4, pinned: true)]
        #expect(home(playlists: list).playlists.map(\.id) == [2, 4, 1, 3])
    }

    @Test func accueilAjoutsRecentsEtGenres() throws {
        var albums = try (0..<30).map { try album("\($0)", title: "A\($0)", createdAt: String(format: "2026-01-%02d", $0 % 28 + 1)) }
        albums.append(try album("p", title: "Participation", participation: true, createdAt: "2027-01-01"))
        let data = home(genres: try (0..<12).map { try genre("G\($0)", tracks: $0) }, albums: albums)
        #expect(data.recentlyAdded.count == 24)
        #expect(!data.recentlyAdded.contains { $0.participation })
        let dates = data.recentlyAdded.map { $0.createdAt ?? "" }
        #expect(dates == dates.sorted(by: >))
        // À date égale, l'ordre du serveur (tri stable, comme Android)
        let ties = try ["x", "y", "z"].map { try album($0, title: $0, createdAt: "2026-02-01") }
        #expect(home(albums: ties).recentlyAdded.map(\.id) == ["x", "y", "z"])
        // Les dix genres les plus fournis, sans les vides
        #expect(data.genres.map(\.name) == (2..<12).reversed().map { "G\($0)" })
    }

    @Test func playlistCoversRepliSurLaPochette() throws {
        var p = try playlist(7, pinned: true)
        #expect(playlistCovers(p, in: [:]).isEmpty)
        p.cover = "seule.jpg"
        #expect(playlistCovers(p, in: [:]) == ["seule.jpg"])
        #expect(playlistCovers(p, in: ["playlist:7": ["a", "b"]]) == ["a", "b"])
    }

    // MARK: Recherche

    @Test func meilleurResultat() throws {
        let track = try result("t", "track", "Blue in Green")
        let album = try result("al", "album", "Kind of Blue")
        let artist = try result("ar", "artist", "Blue Note")
        // Correspondance exacte, même pour un morceau
        #expect(searchTopResult([album, artist, track], query: "blue in green").id == "t")
        // Début d'un mot : l'artiste avant l'album et le morceau
        #expect(searchTopResult([track, album, artist], query: "blu").id == "ar")
        // Rien ne commence par la saisie : l'ordre du serveur
        #expect(searchTopResult([track, album], query: "lue").id == "t")
    }

    @Test func portraitPreteAUnArtisteSansImage() throws {
        let list = [
            try result("ar", "artist", "Miles Davis"),
            try result("al", "album", "Kind of Blue", subtitle: "miles davis · 1959", thumbnail: "kob.jpg"),
            try result("ar2", "artist", "Coltrane", thumbnail: "trane.jpg"),
        ]
        let out = searchWithArtistArt(list)
        #expect(out[0].thumbnailPath == "kob.jpg")
        #expect(out[1].thumbnailPath == "kob.jpg")
        #expect(out[2].thumbnailPath == "trane.jpg")
    }

    // MARK: Bibliothèque

    @Test func morceauxNumerotesPageParPage() {
        let first = LibraryIndexedTrack.of([track("a"), track("b")], prefix: "s")
        // Un même morceau sur deux pages garde deux identités distinctes, et la suite de la numérotation
        let second = LibraryIndexedTrack.of([track("a")], prefix: "s", from: first.count)
        let all = first + second
        #expect(all.map(\.index) == [0, 1, 2])
        #expect(Set(all.map(\.id)).count == 3)
        #expect(all.map(\.id) == LibraryIndexedTrack.of([track("a"), track("b"), track("a")], prefix: "s").map(\.id))
    }

    @Test func contenuDUnDossierTrieEtNumerote() {
        let view = FolderView(
            libraryId: 1, roots: ["/m"], path: "/m",
            folders: [DirEntry(name: "b", path: "/m/b", isDir: true), DirEntry(name: "A", path: "/m/A", isDir: true)],
            tracks: [track("x"), track("x")]
        )
        let content = FolderContent(view, sort: .name)
        #expect(content.folders.map(\.name) == ["A", "b"])
        #expect(content.tracks.map(\.index) == [0, 1])
        #expect(Set(content.tracks.map(\.id)).count == 2)
    }

    @Test func valeurDeriveeGardeeTantQueSesEntreesNeChangentPas() {
        let memo = LibraryMemo<Int>()
        var runs = 0
        let list = [3, 1, 2]
        func sorted(_ key: [AnyHashable]) -> Int { memo(key) { runs += 1; return runs } }
        #expect(sorted([list, "nom"]) == 1)
        #expect(sorted([list, "nom"]) == 1)
        #expect(sorted([list, "durée"]) == 2)
        #expect(sorted([[3, 1], "durée"]) == 3)
        #expect(runs == 3)
    }

    @Test func triDesArtistesEtDesGenresParNombreDAlbums() {
        let artists = [
            Artist(id: "1", name: "b", totalAlbums: 2, totalTracks: 10),
            Artist(id: "2", name: "a", totalAlbums: 2, totalTracks: 30),
            Artist(id: "3", name: "c", totalAlbums: 5, totalTracks: 1),
            Artist(id: "4", name: "d", totalAlbums: 2, totalTracks: 10),
        ]
        #expect(artists.sortedFor(LibraryArtistSort.albums).map(\.id) == ["3", "2", "1", "4"])
        #expect(artists.sortedFor(LibraryArtistSort.tracks).map(\.id) == ["2", "1", "4", "3"])
        #expect(artists.sortedFor(LibraryArtistSort.name).map(\.id) == ["2", "1", "3", "4"])
    }

    // MARK: Mix

    @Test func menuDesChampsRangeParTheme() {
        let vocab = SmartVocabulary(fields: [
            SmartField(key: "bitrate", kind: "number", label: "Débit"),
            SmartField(key: "genre", kind: "text", label: "Genre"),
            SmartField(key: "mood", kind: "text", label: "Humeur"),
            SmartField(key: "year", kind: "number", label: "Année"),
        ])
        let groups = vocab.fieldGroups
        // Thèmes vides retirés ; dans un thème, l'ordre de `mixFieldGroups` ; les inconnus à la fin
        #expect(groups.map(\.title) == ["Musique", "Son", "Autres"])
        #expect(groups[0].fields.map(\.key) == ["genre", "year"])
        #expect(groups[1].fields.map(\.key) == ["bitrate"])
        #expect(groups[2].fields.map(\.key) == ["mood"])
        #expect(SmartVocabulary().fieldGroups.isEmpty)
    }

    @Test func jourDuTirageGardeSuitLaLangue() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 5)))
        // En français, le rendu d'avant (« d MMM yyyy » figé en fr_FR), comme Android
        #expect(mixKeptDay(day, locale: Locale(identifier: "fr_FR")) == "5 déc. 2026")
        let july = try #require(calendar.date(from: DateComponents(year: 2026, month: 7, day: 14)))
        #expect(mixKeptDay(july, locale: Locale(identifier: "fr_FR")) == "14 juil. 2026")
        // Ailleurs, l'ordre et les abréviations de la langue
        #expect(mixKeptDay(day, locale: Locale(identifier: "en_US")) == "Dec 5, 2026")
    }

    @Test func tirageVideSansApercu() {
        #expect(MixDraw([]).preview == nil)
        let draw = MixDraw([Track(id: "1", path: "/1", title: "Un", artist: "A", duration: 60)])
        #expect(draw.preview?.artists == "A")
        #expect(draw.tracks.count == 1)
    }
}
