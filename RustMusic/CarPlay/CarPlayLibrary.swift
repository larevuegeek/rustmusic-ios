import Foundation

/// Ce qu'un choix dans la voiture fait jouer : un conteneur se lit en entier ; un morceau lit son
/// conteneur à partir de lui (voir `CarPlayLibrary.resolve`).
///
/// Android range ces conteneurs dans des identifiants texte (« album|lib|id », « playlist|id »…),
/// parce qu'Android Auto les garde et les renvoie au service. CarPlay garde nos objets dans le même
/// processus : un type suffit.
nonisolated enum CarPlayContainer: Hashable, Sendable {
    /// Les écoutes récentes (« Écouter »).
    case recent
    /// Les titres aimés.
    case liked
    case album(library: Int64, id: String)
    case playlist(Int64)
    case artist(library: Int64, id: String)
    case genre(String)
    case mix(kind: String, genre: String?, decade: Int?)
    /// Un de vos mix (playlist auto).
    case perso(Int64)
    /// Un morceau seul, par son chemin.
    case path(String)
}

/// Une liste à parcourir dans la voiture.
nonisolated enum CarPlayNode: Hashable, Sendable {
    // Les quatre onglets
    case home, mixes, playlists, library
    // Bibliothèque
    case recentlyAdded, artists, genres
    /// Le contenu d'un conteneur : les albums d'un artiste ou d'un genre, sinon ses morceaux.
    case container(CarPlayContainer)
}

/// Ce que fait une ligne touchée.
nonisolated enum CarPlayAction: Hashable, Sendable {
    /// Ouvrir une liste (titre de la nouvelle page, liste).
    case browse(title: String, node: CarPlayNode)
    /// Lire un conteneur, en entier ou à partir d'un morceau (son index noté et son chemin).
    case play(CarPlayContainer, from: CarPlayStart? = nil)
}

/// Le morceau choisi dans une liste : le chemin compte, pas l'index (« recent » ou « liked » sont
/// relus, et ont pu changer d'ordre).
nonisolated struct CarPlayStart: Hashable, Sendable {
    var index: Int
    var path: String
}

/// Une ligne de liste.
nonisolated struct CarPlayRow: Hashable, Sendable {
    var title: String
    var subtitle: String?
    /// Chemin de la pochette (ou du portrait) sur le serveur.
    var art: String?
    /// Symbole montré sans pochette (et le temps qu'elle arrive).
    var placeholder: String
    var action: CarPlayAction
    /// Le chemin d'un morceau : de quoi marquer la ligne de celui qui joue.
    var trackPath: String?
}

/// Un groupe de lignes, avec son titre (le « group title » d'Android Auto).
nonisolated struct CarPlaySection: Hashable, Sendable {
    var header: String?
    var rows: [CarPlayRow]
}

/// La bibliothèque vue de CarPlay : quatre onglets (Écouter, Mix, Playlists, Bibliothèque), puis
/// albums, artistes, genres et leurs morceaux. Port de `AutoLibrary` d'Android.
struct CarPlayLibrary {
    let repo: Repository

    /// Le contenu d'une liste.
    func children(_ node: CarPlayNode) async throws -> [CarPlaySection] {
        switch node {
        case .home: return try await home()
        case .mixes: return try await mixes()
        case .playlists: return try await playlists()
        case .library:
            return [CarPlaySection(header: nil, rows: [
                CarPlayRow(title: String(localized: "Ajoutés récemment", comment: "Albums ajoutés récemment"), art: nil,
                           placeholder: "square.grid.2x2.fill",
                           action: .browse(title: String(localized: "Ajoutés récemment", comment: "Albums ajoutés récemment"), node: .recentlyAdded)),
                CarPlayRow(title: String(localized: "Artistes"), art: nil, placeholder: "music.microphone",
                           action: .browse(title: String(localized: "Artistes"), node: .artists)),
                CarPlayRow(title: String(localized: "Genres", comment: "Genres musicaux"), art: nil, placeholder: "guitars.fill",
                           action: .browse(title: String(localized: "Genres", comment: "Genres musicaux"), node: .genres)),
            ])]
        case .recentlyAdded:
            let rows = try await repo.recentlyAdded(limit: 60).map { a in
                let subtitle = [a.artist.isEmpty ? nil : a.artist, a.year.map(String.init)].compactMap { $0 }.joined(separator: " · ")
                return albumRow(a, subtitle: subtitle)
            }
            return [CarPlaySection(header: nil, rows: rows)]
        case .artists:
            // La clé de tri calculée une fois par artiste, pas à chaque comparaison
            let list = try await repo.artists().filter { $0.totalTracks > 0 }
                .map { (key: $0.name.lowercased(), artist: $0) }
                .sorted { $0.key < $1.key }
                .map(\.artist)
            let lib = try await repo.libraryId()
            let rows = list.map { a in
                CarPlayRow(title: a.name, subtitle: String(localized: "\(a.totalAlbums) albums"), art: a.thumbnailPath,
                           placeholder: "music.microphone",
                           action: .browse(title: a.name, node: .container(.artist(library: lib, id: a.id))))
            }
            return [CarPlaySection(header: nil, rows: rows)]
        case .genres:
            let rows = try await repo.genres().sorted { $0.totalTracks > $1.totalTracks }.map { g in
                CarPlayRow(title: g.name, subtitle: String(localized: "\(g.totalAlbums) albums"), art: g.covers.first,
                           placeholder: "guitars.fill", action: .browse(title: g.name, node: .container(.genre(g.name))))
            }
            return [CarPlaySection(header: nil, rows: rows)]
        case .container(let container):
            return try await self.container(container)
        }
    }

    /// Le contenu d'un conteneur : les albums d'un artiste ou d'un genre, sinon ses morceaux.
    /// Android Auto lit un dossier « jouable » par son propre bouton ; une ligne CarPlay n'a qu'une
    /// action (l'ouvrir) : la première ligne, « Lire », fait jouer tout le conteneur.
    private func container(_ container: CarPlayContainer) async throws -> [CarPlaySection] {
        let rows: [CarPlayRow]
        switch container {
        case .artist(let lib, let id):
            rows = try await repo.artistPage(library: lib, id: id).albums.map { albumRow($0, subtitle: $0.year.map(String.init)) }
        case .genre(let name):
            rows = try await repo.albums()
                .filter { !$0.participation && $0.genre?.caseInsensitiveCompare(name) == .orderedSame }
                .sorted { ($0.year ?? 0) > ($1.year ?? 0) }
                .map { albumRow($0, subtitle: $0.artist) }
        default:
            rows = try await tracks(container).enumerated().map { i, t in trackRow(t, index: i, in: container) }
        }
        guard !rows.isEmpty else { return [] }
        let play = CarPlayRow(title: String(localized: "Lire", comment: "Ligne CarPlay : lancer la lecture de tout le contenu"), subtitle: nil, art: nil, placeholder: "play.fill", action: .play(container))
        return [CarPlaySection(header: nil, rows: [play]), CarPlaySection(header: nil, rows: rows)]
    }

    /// Écouter : la reprise, puis les morceaux écoutés récemment.
    private func home() async throws -> [CarPlaySection] {
        let rows = try await tracks(.recent).enumerated().map { i, t in trackRow(t, index: i, in: .recent) }
        guard let first = rows.first else { return [] }
        var sections = [CarPlaySection(header: String(localized: "Reprendre l'écoute"), rows: [first])]
        if rows.count > 1 { sections.append(CarPlaySection(header: String(localized: "Écoutés récemment", comment: "Morceaux écoutés récemment"), rows: Array(rows.dropFirst()))) }
        return sections
    }

    /// Mix, comme l'onglet de l'app : pour vous, vos mix, par genre, par décennie.
    private func mixes() async throws -> [CarPlaySection] {
        let repo = repo
        async let genres = repo.mixGenres()
        async let albumsResult = carPlayResult { try await repo.albums() }
        async let featured = repo.featuredMixes()
        async let customs = (try? await repo.customMixes()) ?? []
        let albums = await albumsResult
        let byGenre = genreMixes(genres: await genres, albums: (try? albums.get()) ?? [])
        let daily = dailyGenreMixes(byGenre)

        func row(_ m: Mix) -> CarPlayRow {
            // « 120 titres · 14 artistes » : seulement les artistes, comme Android
            let subtitle = m.artists.map { String(localized: "\($0) artistes") } ?? m.subtitle
            return CarPlayRow(title: m.title, subtitle: subtitle, art: m.covers.first, placeholder: "opticaldisc.fill",
                              action: .play(.mix(kind: m.kind, genre: m.genre, decade: m.decade)))
        }
        let sections = [
            CarPlaySection(header: String(localized: "Pour vous"), rows: daily.map(row) + (await featured).map(row)),
            CarPlaySection(header: String(localized: "Vos mix"), rows: (await customs).map { p in
                CarPlayRow(title: p.name, subtitle: String(localized: "Votre mix"), art: p.cover, placeholder: "opticaldisc.fill", action: .play(.perso(p.id)))
            }),
            CarPlaySection(header: String(localized: "Par genre", comment: "Mix rangés par genre musical"), rows: byGenre.filter { g in !daily.contains { $0.genre == g.genre } }.map(row)),
            CarPlaySection(header: String(localized: "Au fil des décennies"), rows: decadeMixes(albums: (try? albums.get()) ?? []).map(row)),
        ].filter { !$0.rows.isEmpty }
        // Rien du tout, la bibliothèque injoignable : c'est une erreur, pas une liste vide
        if sections.isEmpty, case .failure(let error) = albums { throw error }
        return sections
    }

    /// « Titres aimés » d'abord, puis les playlists.
    private func playlists() async throws -> [CarPlaySection] {
        let liked = CarPlayRow(title: String(localized: "Titres aimés"), subtitle: String(localized: "Vos favoris"), art: nil,
                               placeholder: "heart.fill", action: .browse(title: String(localized: "Titres aimés"), node: .container(.liked)))
        let covers = await repo.collectionCovers()
        let rows = try await repo.playlists().map { p in
            CarPlayRow(title: p.name, subtitle: String(localized: "\(p.trackCount) titres"),
                       art: p.cover ?? covers["playlist:\(p.id)"]?.first, placeholder: "music.note.list",
                       action: .browse(title: p.name, node: .container(.playlist(p.id))))
        }
        return [CarPlaySection(header: nil, rows: [liked] + rows)]
    }

    // MARK: Lecture

    /// Les morceaux qu'un conteneur fait jouer.
    func tracks(_ container: CarPlayContainer) async throws -> [Track] {
        switch container {
        case .recent:
            var seen = Set<String>()
            let paths = try await repo.recent().map(\.path).filter { seen.insert($0).inserted }.prefix(30)
            return try await repo.tracksInOrder(Array(paths))
        case .liked: return try await repo.likedTracks()
        case .album(let lib, let id): return try await repo.album(library: lib, id: id).1
        case .playlist(let id): return try await repo.playlist(id).1
        case .artist(let lib, let id):
            let page = try await repo.artistPage(library: lib, id: id)
            return page.allTracks.isEmpty ? page.topTracks : page.allTracks
        case .genre(let name): return try await repo.genreTracks(name).shuffled()
        case .mix(let kind, let genre, let decade):
            return try await repo.mix(kind: kind, genre: genre?.isEmpty == true ? nil : genre, decade: decade)
        case .perso(let id): return try await repo.mix(kind: "perso", playlist: id)
        case .path(let path): return try await repo.tracksByPaths([path])
        }
    }

    /// Ce que lance un choix dans la voiture : un morceau joue sa liste à partir de lui.
    func resolve(_ container: CarPlayContainer, from start: CarPlayStart?) async throws -> (tracks: [Track], index: Int) {
        let tracks = try await tracks(container)
        guard let start else { return (tracks, 0) }
        // Le même morceau à l'index noté, sinon là où il est passé ; sorti de la liste : lui seul
        if tracks.indices.contains(start.index), tracks[start.index].path == start.path { return (tracks, start.index) }
        if let at = tracks.firstIndex(where: { $0.path == start.path }) { return (tracks, at) }
        return (try await repo.tracksByPaths([start.path]), 0)
    }

    // MARK: Lignes

    private func albumRow(_ a: Album, subtitle: String?) -> CarPlayRow {
        CarPlayRow(title: a.title, subtitle: subtitle?.isEmpty == true ? nil : subtitle, art: a.cover, placeholder: "opticaldisc",
                   action: .browse(title: a.title, node: .container(.album(library: a.libraryId, id: a.id))))
    }

    private func trackRow(_ t: Track, index: Int, in container: CarPlayContainer) -> CarPlayRow {
        CarPlayRow(title: t.title, subtitle: t.artist, art: t.thumbnailPath, placeholder: "music.note",
                   action: .play(container, from: CarPlayStart(index: index, path: t.path)), trackPath: t.path)
    }
}

/// Le résultat d'un appel, erreur comprise (le `catching` d'Android).
private func carPlayResult<T>(_ work: () async throws -> T) async -> Result<T, Error> {
    do { return .success(try await work()) } catch { return .failure(error) }
}
