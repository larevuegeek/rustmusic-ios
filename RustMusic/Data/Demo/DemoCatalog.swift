import Foundation
import UIKit

/// La bibliothèque de démonstration, décrite par le fichier `Demo/catalog` de `DemoLibrary.xcassets`,
/// avec ses pochettes (`Demo/covers/…`, `Demo/artists/…`), dessinées par `tools/demo/make_covers.py`
/// dans le dépôt Android.
///
/// Format du fichier, commun aux apps RustMusic (Android, TV, Apple) :
/// - `artists` : id, nom, image, artistes proches ;
/// - `albums` : id, artiste, titre, année, genre, pochette, style musical (ambient, lofi,
///   synthwave, piano), âge en jours, bits et fréquence, morceaux `[titre, durée en s, écoutes]` ;
/// - `playlists`, `liked`, `recent` : morceaux désignés par `album/numéro` ;
/// - `pinned_artists` : artistes épinglés sur l'accueil.
nonisolated struct DemoCatalog: Sendable {
    /// Le dossier importé de la bibliothèque de démo.
    static let root = "/music"

    let file: CatalogFile
    let libraryId: Int64
    let tracks: [DemoTrack]
    let albums: [DemoAlbum]
    let artists: [DemoArtist]
    /// `album/numéro` → morceau.
    let byRef: [String: DemoTrack]

    /// Le catalogue livré avec l'app ; nil s'il manque (ne doit pas arriver).
    static func bundled(now: Date = .now) -> DemoCatalog? {
        guard let data = NSDataAsset(name: "Demo/catalog")?.data,
              let file = try? JSONDecoder().decode(CatalogFile.self, from: data)
        else { return nil }
        return DemoCatalog(file: file, now: now)
    }

    /// Une image du catalogue (`covers/neons.jpg`), en JPEG ; nil pour un autre chemin.
    static func image(_ path: String) -> Data? {
        guard path.wholeMatch(of: /(covers|artists)\/[a-z0-9-]+\.jpg/) != nil else { return nil }
        return NSDataAsset(name: "Demo/" + path.dropLast(".jpg".count))?.data
    }

    init(file: CatalogFile, now: Date) {
        self.file = file
        libraryId = file.library.id
        let artistOf = Dictionary(file.artists.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var tracks: [DemoTrack] = []
        var refs: [String: DemoTrack] = [:]
        for (a, album) in file.albums.enumerated() {
            let artistName = artistOf[album.artist]?.name ?? album.artist
            for (k, row) in album.tracks.enumerated() {
                let number = k + 1
                let track = DemoTrack(
                    id: "\(album.id)-\(number)",
                    path: "\(Self.root)/\(artistName)/\(album.title)/\(String(format: "%02d", number)) - \(row.title).wav",
                    title: row.title, number: number, duration: row.duration, plays: row.plays,
                    artistId: album.artist, artist: artistName, albumId: album.id, album: album.title,
                    year: album.year, genre: album.genre, cover: album.cover, bits: album.bits, rate: album.rate,
                    libraryId: file.library.id,
                    // La graine de sa musique : la même que sur Android
                    seed: 7919 * Int64(a + 1) + 104_729 * Int64(number), style: DemoStyle(named: album.style)
                )
                tracks.append(track)
                refs["\(album.id)/\(number)"] = track
            }
        }
        self.tracks = tracks
        byRef = refs
        albums = file.albums.map { album in
            let own = tracks.filter { $0.albumId == album.id }
            return DemoAlbum(
                id: album.id, title: album.title, artistId: album.artist, artist: artistOf[album.artist]?.name ?? album.artist,
                year: album.year, genre: album.genre, cover: album.cover, trackCount: own.count,
                duration: own.reduce(0) { $0 + $1.duration }, bits: album.bits, rate: album.rate,
                addedAt: now.addingTimeInterval(-Double(album.addedDaysAgo) * 86_400)
            )
        }
        artists = file.artists.map { artist in
            let own = tracks.filter { $0.artistId == artist.id }
            return DemoArtist(
                id: artist.id, name: artist.name, image: artist.image, similar: artist.similar,
                albumCount: file.albums.count { $0.artist == artist.id }, trackCount: own.count,
                duration: own.reduce(0) { $0 + $1.duration }
            )
        }
    }
}

// MARK: - Fichier du catalogue

nonisolated struct CatalogFile: Decodable, Sendable {
    var library: Library
    var artists: [Artist]
    var albums: [Album]
    var playlists: [Playlist] = []
    var liked: [String] = []
    var recent: [String] = []
    var pinnedArtists: [String] = []

    struct Library: Decodable, Sendable { var id: Int64; var name: String }

    struct Artist: Decodable, Sendable {
        var id: String
        var name: String
        var image: String
        var similar: [String] = []
    }

    struct Album: Decodable, Sendable {
        var id: String
        var artist: String
        var title: String
        var year: Int
        var genre: String
        var cover: String
        var style: String
        var addedDaysAgo: Int = 0
        var bits: Int = 16
        var rate: Int = 44_100
        var tracks: [Row]

        enum CodingKeys: String, CodingKey { case id, artist, title, year, genre, cover, style, addedDaysAgo = "added_days_ago", bits, rate, tracks }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id); artist = try c.decode(String.self, forKey: .artist)
            title = try c.decode(String.self, forKey: .title); year = try c.decode(Int.self, forKey: .year)
            genre = try c.decode(String.self, forKey: .genre); cover = try c.decode(String.self, forKey: .cover)
            style = try c.decode(String.self, forKey: .style); addedDaysAgo = c.v(.addedDaysAgo, 0)
            bits = c.v(.bits, 16); rate = c.v(.rate, 44_100); tracks = try c.decode([Row].self, forKey: .tracks)
        }
    }

    /// Un morceau : `[titre, durée en secondes, écoutes]`.
    struct Row: Decodable, Sendable {
        var title: String
        var duration: Double
        var plays: Int64

        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            title = try c.decode(String.self)
            duration = try c.decode(Double.self)
            plays = c.isAtEnd ? 0 : try c.decode(Int64.self)
        }
    }

    struct Playlist: Decodable, Sendable {
        var id: Int64
        var name: String
        var color: String
        var icon: String = ""
        var tracks: [String]
    }

    enum CodingKeys: String, CodingKey { case library, artists, albums, playlists, liked, recent, pinnedArtists = "pinned_artists" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        library = try c.decode(Library.self, forKey: .library)
        artists = try c.decode([Artist].self, forKey: .artists)
        albums = try c.decode([Album].self, forKey: .albums)
        playlists = c.v(.playlists, []); liked = c.v(.liked, []); recent = c.v(.recent, []); pinnedArtists = c.v(.pinnedArtists, [])
    }
}

// MARK: - Bibliothèque

/// Un morceau de la démo, et de quoi composer sa musique.
nonisolated struct DemoTrack: Sendable {
    let id: String
    let path: String
    let title: String
    let number: Int
    let duration: Double
    let plays: Int64
    let artistId: String
    let artist: String
    let albumId: String
    let album: String
    let year: Int
    let genre: String
    let cover: String
    let bits: Int
    let rate: Int
    let libraryId: Int64
    let seed: Int64
    let style: DemoStyle

    var bitrate: Int { rate * bits * 2 / 1000 }
    var fileSize: Int64 { Int64(duration * Double(rate) * Double(bits) / 8 * 2) + DemoSong.headerSize }
    var filename: String { (path as NSString).lastPathComponent }

    func song() -> DemoSong { DemoSong(seed: seed, style: style, duration: duration, sampleRate: rate, bits: bits) }
}

nonisolated struct DemoAlbum: Sendable {
    let id: String
    let title: String
    let artistId: String
    let artist: String
    let year: Int
    let genre: String
    let cover: String
    let trackCount: Int
    let duration: Double
    let bits: Int
    let rate: Int
    let addedAt: Date
}

nonisolated struct DemoArtist: Sendable {
    let id: String
    let name: String
    let image: String
    let similar: [String]
    let albumCount: Int
    let trackCount: Int
    let duration: Double
}
