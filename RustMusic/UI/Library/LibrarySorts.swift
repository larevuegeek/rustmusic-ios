import Foundation

// Les tris de la bibliothèque (logique pure, testée dans LibrarySortingTests) : genres, playlists,
// morceaux (faits par le serveur) et artistes. Les tris des albums sont dans `AlbumSort`, ceux des
// dossiers dans Folders.swift.

// MARK: - Tris

nonisolated enum LibraryGenreSort: CaseIterable {
    case tracks, albums, name

    var label: String {
        switch self {
        case .tracks: String(localized: "Nombre de titres", comment: "Critère de tri")
        case .albums: String(localized: "Nombre d'albums", comment: "Critère de tri")
        case .name: String(localized: "Nom", comment: "Critère de tri")
        }
    }
}

nonisolated enum LibraryPlaylistSort: CaseIterable {
    case order, name, tracks, duration

    var label: String {
        switch self {
        case .order: String(localized: "Ordre", comment: "Critère de tri : l'ordre des playlists choisi sur le serveur")
        case .name: String(localized: "Nom", comment: "Critère de tri")
        case .tracks: String(localized: "Nombre de titres", comment: "Critère de tri")
        case .duration: String(localized: "Durée", comment: "Critère de tri")
        }
    }
}

/// Les tris des morceaux, faits par le serveur (`key`, `dir`) : la liste arrive page par page.
nonisolated enum LibrarySongSort: CaseIterable {
    case title, artist, album, recent, year, played, quality

    var label: String {
        switch self {
        case .title: String(localized: "Titre", comment: "Critère de tri")
        case .artist: String(localized: "Artiste", comment: "Critère de tri")
        case .album: String(localized: "Album", comment: "Critère de tri")
        case .recent: String(localized: "Ajout récent", comment: "Critère de tri")
        case .year: String(localized: "Année", comment: "Critère de tri")
        case .played: String(localized: "Plus écoutés", comment: "Critère de tri")
        case .quality: String(localized: "Qualité", comment: "Critère de tri")
        }
    }

    var key: String {
        switch self {
        case .title: "title"
        case .artist: "artist"
        case .album: "album"
        case .recent: "created_at"
        case .year: "year"
        case .played: "play_count"
        case .quality: "quality"
        }
    }

    var dir: String {
        switch self {
        case .title, .artist, .album: "asc"
        default: "desc"
        }
    }
}

nonisolated enum LibraryArtistSort: CaseIterable {
    case name, tracks, albums

    var label: String {
        switch self {
        case .name: String(localized: "Nom", comment: "Critère de tri")
        case .tracks: String(localized: "Nombre de titres", comment: "Critère de tri")
        case .albums: String(localized: "Nombre d'albums", comment: "Critère de tri")
        }
    }
}

// MARK: - Listes triées

/// Le plus grand d'abord, puis par nom (clé : le compte et le nom en minuscules).
nonisolated func libraryCountThenName(_ a: (Int64, String), _ b: (Int64, String)) -> Bool {
    a.0 != b.0 ? a.0 > b.0 : a.1 < b.1
}

/// Le plus grand premier compte d'abord, puis le plus grand second.
nonisolated private func twoCountsDescending(_ a: (Int64, Int64), _ b: (Int64, Int64)) -> Bool {
    (a.0, a.1) > (b.0, b.1)
}

nonisolated extension Array where Element == Playlist {
    func sortedFor(_ sort: LibraryPlaylistSort) -> [Playlist] {
        switch sort {
        case .order: self
        case .name: sortedByKey { $0.name.lowercased() }
        case .tracks: sortedByKey(by: libraryCountThenName) { ($0.trackCount, $0.name.lowercased()) }
        case .duration: sortedByKey(by: libraryCountThenName) { ($0.duration, $0.name.lowercased()) }
        }
    }
}

nonisolated extension Array where Element == Artist {
    func sortedFor(_ sort: LibraryArtistSort) -> [Artist] {
        switch sort {
        case .name: sortedByKey { $0.name.lowercased() }
        case .tracks: sortedByKey(by: >) { $0.totalTracks }
        case .albums: sortedByKey(by: twoCountsDescending) { ($0.totalAlbums, $0.totalTracks) }
        }
    }
}

nonisolated extension Array where Element == Genre {
    func sortedFor(_ sort: LibraryGenreSort) -> [Genre] {
        switch sort {
        case .tracks: sortedByKey(by: >) { $0.totalTracks }
        case .albums: sortedByKey(by: twoCountsDescending) { ($0.totalAlbums, $0.totalTracks) }
        case .name: sortedByKey { $0.name.lowercased() }
        }
    }
}

/// La lettre qui groupe les albums dans le tri `sort` ; nil : pas de groupes.
nonisolated func libraryAlbumLetter(_ sort: AlbumSort) -> ((Album) -> Character)? {
    switch sort {
    case .title: { $0.title.initial }
    case .artist: { $0.artist.initial }
    default: nil
    }
}
