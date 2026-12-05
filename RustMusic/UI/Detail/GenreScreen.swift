import SwiftUI

/// Une page de genre chargée, avec ce que l'en-tête en tire (calculé une fois au chargement).
private struct GenrePage {
    var libraryId: Int64
    var genre: Genre?
    var albums: [Album]
    /// Les artistes du genre, du plus présent (albums du genre) au moins présent.
    var artists: [Artist]
    var tracks: [Track]
    /// Les pochettes de la mosaïque : celles du genre, sinon les quatre premières de ses albums.
    var covers: [String]
    /// « 24 albums · 310 titres · 12 artistes · 1965 – 2019 »
    var meta: String

    init(libraryId: Int64, genre: Genre?, albums: [Album], artists: [Artist], tracks: [Track]) {
        self.libraryId = libraryId
        self.genre = genre
        self.albums = albums
        self.artists = artists
        self.tracks = tracks
        if let c = genre?.covers, c.count >= 4 {
            covers = c
        } else {
            covers = Array(albums.compactMap(\.cover).uniqued().prefix(4))
        }
        let albumCount = albums.isEmpty ? (genre?.totalAlbums ?? 0) : Int64(albums.count)
        meta = [
            String(localized: "\(albumCount) albums"),
            String(localized: "\(tracks.count) titres"),
            artists.isEmpty ? nil : String(localized: "\(artists.count) artistes"),
            yearRange(albums.compactMap(\.year).filter { (1900...2100).contains($0) }),
        ].compactMap { $0 }.joined(separator: " · ")
    }
}

private enum GenreTab: CaseIterable {
    case albums, artists, tracks

    var label: String {
        switch self {
        case .albums: String(localized: "Albums", comment: "Onglet de la page d'un genre")
        case .artists: String(localized: "Artistes", comment: "Onglet de la page d'un genre")
        case .tracks: String(localized: "Morceaux", comment: "Onglet de la page d'un genre")
        }
    }
}

private let genreAlbumSorts: [AlbumSort] = [.year, .recent, .title, .artist, .quality]

/// Page d'un genre, comme l'album et la playlist : la mosaïque de ses pochettes devant un disque
/// à l'étiquette du genre (son icône du bureau), titre, chiffres, artistes phares en liens ; le
/// mix du genre et l'aléatoire ; albums, artistes et morceaux en onglets de texte.
struct GenreScreen: View {
    var name: String

    @Environment(Repository.self) private var repository
    @State private var loader = Loader<GenrePage>()
    @State private var tab = GenreTab.albums
    @State private var albumSort = AlbumSort.year
    @State private var grid = true
    @State private var trackSort = TrackSort.title

    var body: some View {
        DetailScaffold(name, overImage: true, collapseAfter: 300) {
            GenreContent(
                name: name, loader: loader, tab: $tab, albumSort: $albumSort, grid: $grid, trackSort: $trackSort
            )
        }
        .load(loader, id: name) { try await load() }
    }

    private func load() async throws -> GenrePage {
        let name = name
        async let genres = (try? await repository.genres()) ?? []
        async let albums = repository.albums()
        async let artists = repository.artists()
        async let tracks = repository.genreTracks(name)
        let own = try await albums.filter { !$0.participation && $0.genre?.caseInsensitiveCompare(name) == .orderedSame }
        let allArtists = try await artists
        let byId = Dictionary(allArtists.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let byName = Dictionary(allArtists.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        // Les artistes par nombre d'albums du genre (à égalité, dans l'ordre des albums)
        var order: [String] = []
        var groups: [String: [Album]] = [:]
        for a in own {
            let key = a.artistId ?? a.artist.lowercased()
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(a)
        }
        var seen = Set<String>()
        let ranked = order.sortedByKey(by: >) { groups[$0]?.count ?? 0 }
            .compactMap { key in byId[key] ?? groups[key]?.first.flatMap { byName[$0.artist.lowercased()] } }
            .filter { seen.insert($0.id).inserted }
        return GenrePage(
            libraryId: try await repository.libraryId(),
            genre: await genres.first { $0.name.caseInsensitiveCompare(name) == .orderedSame },
            albums: own,
            artists: ranked,
            tracks: try await tracks
        )
    }
}

/// Le contenu de la page, sous le scaffold (qui donne la largeur de l'écran).
private struct GenreContent: View {
    var name: String
    var loader: Loader<GenrePage>
    @Binding var tab: GenreTab
    @Binding var albumSort: AlbumSort
    @Binding var grid: Bool
    @Binding var trackSort: TrackSort

    @Environment(Repository.self) private var repository
    @Environment(Player.self) private var player
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm
    @Environment(\.contentWidth) private var width

    var body: some View {
        let hue = hueOf(name)
        let color = Color.hsv(hue, 0.55, 0.62)
        header(hue: hue, color: color, page: loader.value)
        switch loader.state {
        case .loading:
            CenteredProgress()
        case .failed(let message):
            ErrorState(message) { loader.reload() }
        case .loaded(let page, _):
            PlayShuffleButtons(playLabel: String(localized: "Lancer le mix")) { playMix(page) } onShuffle: { player.play(page.tracks, shuffle: true) }
            TextTabs(GenreTab.allCases.map(\.label), selected: GenreTab.allCases.firstIndex(of: tab) ?? 0) {
                tab = GenreTab.allCases[$0]
            }
            .padding(.top, 18)
            // Chaque onglet trie dans sa propre vue : le tri n'est refait que quand ses entrées changent
            switch tab {
            case .albums: GenreAlbums(albums: page.albums, color: color, sort: $albumSort, grid: $grid)
            case .artists: artists(page)
            case .tracks: GenreTracks(tracks: page.tracks, color: color, sort: $trackSort)
            }
        }
    }

    // MARK: En-tête

    @ViewBuilder
    private func header(hue: Double, color: Color, page: GenrePage?) -> some View {
        let ink = Color.hsv(hue, 0.3, 0.96)
        DetailHero(
            kicker: String(localized: "Genre", comment: "Surtitre de la page d'un genre musical"), title: name,
            titleSize: 34, longTitleSize: 28, longAfter: 22, titleLines: 2
        ) {
            // Lueur de la couleur du genre, comme sa tuile
            LinearGradient(
                stops: [
                    .init(color: .hsv(hue, 0.5, 0.34), location: 0),
                    .init(color: .hsv(hue, 0.45, 0.16).opacity(0.55), location: 0.55),
                    .init(color: rm.background, location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
        } art: {
            let covers = page?.covers ?? []
            VinylSleeve(tracks: page?.tracks ?? [], size: 220) {
                ZStack {
                    Rectangle().fill(vinylLabel(color, darken: 0.45))
                    GenreIcon(name)
                        .foregroundStyle(Color.hsv(hue, 0.25, 0.98))
                        .scaleEffect(0.5)
                        .rotationEffect(.degrees(-12))
                }
            } art: {
                if !covers.isEmpty {
                    Mosaic(covers, seed: name, shape: .square)
                } else {
                    LinearGradient(colors: [.hsv(hue, 0.45, 0.4), .hsv(hue, 0.55, 0.14)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay {
                            GenreIcon(name)
                                .foregroundStyle(ink)
                                .frame(width: 84, height: 84)
                                .rotationEffect(.degrees(-12))
                        }
                }
            }
        } kickerIcon: {
            // L'icône du genre (celle de sa tuile) devant l'étiquette
            GenreIcon(name)
                .foregroundStyle(ink)
                .frame(width: 18, height: 18)
                .rotationEffect(.degrees(-12))
        } details: {
            if let page { headerDetails(page) }
        }
    }

    @ViewBuilder
    private func headerDetails(_ page: GenrePage) -> some View {
        Text(page.meta)
            .rmStyle(.bodySmall)
            .foregroundStyle(rm.secondary)
            .multilineTextAlignment(.center)
            .padding(.top, 10)
        // Les artistes phares, chacun vers sa page
        let top = Array(page.artists.prefix(3))
        if !top.isEmpty {
            DotLinks(top.map(\.name), style: .bodySmall) { nav.open(.artist(library: page.libraryId, id: top[$0].id)) }
                .padding(.top, 6)
        }
    }

    // MARK: Onglets

    @ViewBuilder
    private func artists(_ page: GenrePage) -> some View {
        Text("\(page.artists.count) artistes · du plus présent au moins présent")
            .rmStyle(.bodySmall)
            .foregroundStyle(rm.secondary)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 6)
        GridRows(
            page.artists, columns: gridColumns(3, minCell: 130, width: width),
            insets: EdgeInsets(top: 4, leading: 14, bottom: 4, trailing: 14)
        ) { a in
            ArtistCell(a) { nav.open(.artist(library: page.libraryId, id: a.id)) }
        }
    }

    private func playMix(_ page: GenrePage) {
        Task {
            do {
                let mix = try await repository.mix(kind: "genre", genre: name)
                if !mix.isEmpty { player.play(mix) } else { player.play(page.tracks, shuffle: true) }
            } catch {
                nav.show(error.readable)
            }
        }
    }
}

/// L'onglet Albums du genre, au tri et à l'affichage (grille ou liste) choisis.
private struct GenreAlbums: View {
    var albums: [Album]
    var color: Color
    @Binding var sort: AlbumSort
    @Binding var grid: Bool
    @Environment(Navigator.self) private var nav
    @Environment(\.contentWidth) private var width

    var body: some View {
        if albums.isEmpty {
            CollectionEmpty(
                title: String(localized: "Aucun album"), message: String(localized: "Aucun album n'est classé dans ce genre."),
                icon: Glyphs.album, color: color
            )
        } else {
            ListToolbar(
                count: String(localized: "\(albums.count) albums"), sortLabel: sort.label,
                sorts: genreAlbumSorts.map(\.label), onSort: { sort = genreAlbumSorts[$0] },
                grid: grid, onGrid: { grid = $0 }
            )
            let layout = albumLayout(
                albums.sortedFor(sort), letter: nil, columns: grid ? gridColumns(2, minCell: 170, width: width) : nil
            )
            AlbumItems(layout) { nav.open(.album(library: $0.libraryId, id: $0.id)) }
        }
    }
}

/// L'onglet Morceaux du genre. Pas d'ordre propre ici : le titre sert de premier tri.
private struct GenreTracks: View {
    var tracks: [Track]
    var color: Color
    @Binding var sort: TrackSort
    @Environment(Player.self) private var player

    /// Les tris proposés : tous sauf « l'ordre de la liste ».
    private let sorts = Array(TrackSort.allCases.dropFirst())

    var body: some View {
        if tracks.isEmpty {
            CollectionEmpty(
                title: String(localized: "Aucun morceau"), message: String(localized: "Ce genre est vide."), icon: "music.note", color: color
            )
        } else {
            ListToolbar(
                count: String(localized: "\(tracks.count) titres"), sortLabel: sort.label(order: ""),
                sorts: sorts.map { $0.label(order: "") }, onSort: { sort = sorts[$0] }
            )
            // « "Heroes" » et « ...Baby One More Time » se rangent à leur première lettre
            let shown = tracks.sortedFor(
                sort == .order ? .title : sort,
                title: { t in String(t.title.drop { !$0.isLetter && !$0.isNumber }).lowercased() }
            ) { $0 }
            let keys = occurrenceKeys(shown.map(\.id))
            ForEach(Array(zip(shown.indices, keys)), id: \.1) { i, _ in
                TrackRow(shown[i], divider: i < shown.count - 1) { player.play(shown, startIndex: i) }
            }
        }
    }
}
