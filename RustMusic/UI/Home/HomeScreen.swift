import SwiftUI

/// Tout ce que montre l'accueil, lu d'un coup.
nonisolated struct HomeData: Sendable {
    var recent: [RecentFile]
    var mixes: [Mix]
    var genres: [GenreMix]
    var genreCovers: [String: [String]]
    /// Pochette de chaque écoute récente (celle de son album si le fichier n'en a pas).
    var recentCovers: [String: String]
    var pins: [LibraryPin]
    var recentlyAdded: [Album]
    var playlists: [Playlist]
    var covers: [String: [String]]
    var libraryId: Int64
}

nonisolated extension HomeData {
    /// L'accueil assemblé à partir de ce que le serveur a rendu (logique pure) : les écoutes sans
    /// doublon (20 au plus) et leurs pochettes, les mix du jour, les dix genres les plus fournis,
    /// les 24 derniers albums ajoutés, les playlists épinglées d'abord.
    init(
        libraryId: Int64, recent allRecent: [RecentFile], genres: [GenreMix], pins: [LibraryPin], albums all: [Album],
        playlists: [Playlist], covers: [String: [String]], featured: [Mix]
    ) {
        var seen = Set<String>()
        let recent = Array(allRecent.filter { seen.insert($0.path).inserted }.prefix(20))
        let topGenres = Array(genres.filter { $0.tracks > 0 }.sortedByKey(by: >) { $0.tracks }.prefix(10))

        // La pochette d'une écoute sans la sienne : celle de son album (même titre et même artiste,
        // sinon même titre seulement)
        func same(_ a: String?, _ b: String?) -> Bool {
            guard let a, let b else { return false }
            return a.caseInsensitiveCompare(b) == .orderedSame
        }
        let covered = all.filter { $0.cover != nil }
        var recentCovers: [String: String] = [:]
        for r in recent {
            recentCovers[r.path] = r.thumbnailPath
                ?? covered.first { same($0.title, r.album) && (r.artist == nil || same($0.artist, r.artist)) }?.cover
                ?? covered.first { same($0.title, r.album) }?.cover
        }

        self.init(
            recent: recent,
            mixes: featured + dailyGenreMixes(genreMixes(genres: genres, albums: all)),
            genres: topGenres,
            genreCovers: Dictionary(topGenres.map { ($0.name, RustMusic.genreCovers(albums: all, genre: $0.name, count: 3)) }, uniquingKeysWith: { a, _ in a }),
            recentCovers: recentCovers,
            pins: pins,
            recentlyAdded: all.recentlyAdded(limit: 24),
            // Les épinglées d'abord (« Épingler à l'accueil »), puis les autres, comme sur le bureau
            playlists: playlists.filter(\.pinned) + playlists.filter { !$0.pinned },
            covers: covers,
            libraryId: libraryId
        )
    }

    /// Le même assemblage, hors du fil principal : il parcourt toute la bibliothèque (des milliers
    /// d'albums pour les genres, les pochettes et les ajouts récents).
    @concurrent
    static func assemble(
        libraryId: Int64, recent: [RecentFile], genres: [GenreMix], pins: [LibraryPin], albums: [Album],
        playlists: [Playlist], covers: [String: [String]], featured: [Mix]
    ) async -> HomeData {
        HomeData(
            libraryId: libraryId, recent: recent, genres: genres, pins: pins, albums: albums,
            playlists: playlists, covers: covers, featured: featured
        )
    }
}

/// Tout ce que montre l'accueil, lu en parallèle. Chaque partie peut manquer (sa section reste
/// vide, les écoutes viennent du cache hors ligne) ; seule la bibliothèque active est indispensable.
private func loadHome(_ repo: Repository) async throws -> HomeData {
    let libraryId = try await repo.libraryId()
    async let recent = repo.recent()
    async let genres = repo.mixGenres()
    async let pins = repo.pins()
    async let albums = (try? await repo.albums()) ?? []
    async let playlists = (try? await repo.playlists()) ?? []
    async let covers = repo.collectionCovers()
    async let featured = repo.featuredMixes()
    return await HomeData.assemble(
        libraryId: libraryId, recent: try await recent, genres: await genres, pins: await pins, albums: await albums,
        playlists: await playlists, covers: await covers, featured: await featured
    )
}

/// « Bonjour », « Bon après-midi » ou « Bonsoir », selon l'heure, suivi du prénom du profil s'il
/// y en a un (« Bonjour, Camille ») : une phrase entière par moment de la journée.
private func greeting(_ name: String?, _ date: Date = Date()) -> String {
    switch Calendar.current.component(.hour, from: date) {
    case 5...11:
        name.map { String(localized: "Bonjour, \($0)", comment: "Salutation du matin (5 h – 11 h) ; %@ : le nom du profil") }
            ?? String(localized: "Bonjour", comment: "Salutation du matin (5 h – 11 h), titre de l'accueil")
    case 12...17:
        name.map { String(localized: "Bon après-midi, \($0)", comment: "Salutation de l'après-midi (12 h – 17 h) ; %@ : le nom du profil") }
            ?? String(localized: "Bon après-midi", comment: "Salutation de l'après-midi (12 h – 17 h), titre de l'accueil")
    default:
        name.map { String(localized: "Bonsoir, \($0)", comment: "Salutation du soir et de la nuit ; %@ : le nom du profil") }
            ?? String(localized: "Bonsoir", comment: "Salutation du soir et de la nuit, titre de l'accueil")
    }
}

private struct HomeVersion: Hashable {
    var playlists: Int
    var pins: Int
}

/// L'onglet « Écouter » : la reprise, les raccourcis, les mix pour vous, les ajouts récents, vos
/// playlists et les genres. La barre de marque (logo, profil) devient la barre de navigation ;
/// la salutation, le grand titre.
struct HomeScreen: View {
    @Environment(Repository.self) private var repository
    @Environment(Player.self) private var player
    @Environment(Navigator.self) private var nav
    @Environment(SessionStore.self) private var store
    @Environment(\.profil) private var profil

    @State private var home = Loader<HomeData>()
    /// Mode édition des raccourcis : les tuiles tremblent, « − » pour masquer.
    @State private var editing = false

    var body: some View {
        RootScaffold(greeting(profil?.name), onRefresh: { await home.refresh() }) {
            LibrarySwitcher()
                .padding(.horizontal, 20)
            LoadView(home) { data in
                if data.recent.isEmpty && data.recentlyAdded.isEmpty {
                    EmptyState(
                        String(localized: "Bibliothèque vide"),
                        message: String(localized: "Ajoutez des dossiers de musique depuis l'interface web du serveur, puis lancez un scan."),
                        icon: "headphones"
                    )
                } else {
                    content(data)
                }
            }
        }
        .toolbar {
            // Barre de marque : logo et nom à gauche, profil à droite
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: 9) {
                    RustMusicIcon(size: 30)
                    RustMusicWordmark(fontSize: 18)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "RustMusic"))
            }
            .sharedBackgroundVisibility(.hidden)
            ProfileToolbarItem(profil: profil) { nav.open(.settings) }
        }
        .load(home, version: HomeVersion(playlists: repository.playlistsVersion, pins: repository.pinsVersion)) {
            try await loadHome(repository)
        }
        .onDisappear { editing = false }
    }

    private func content(_ data: HomeData) -> some View {
        let session = store.session
        let profilKey = session.profilId ?? 0
        let hidden = session.hiddenShortcuts
        return HomeContent(
            data: data,
            shortcuts: homeShortcuts(data, profil: profilKey, hidden: hidden),
            hiddenCount: hidden.count(where: { $0.hasPrefix("\(profilKey)|") }),
            editing: $editing,
            onResume: { resume(data) },
            onShortcut: { open($0, data) },
            onHide: { s in store.update { $0.hiddenShortcuts.insert(hiddenShortcutKey(profil: profilKey, key: s.key)) } },
            onRestore: { store.update { $0.hiddenShortcuts = $0.hiddenShortcuts.filter { !$0.hasPrefix("\(profilKey)|") } } }
        )
    }

    private func open(_ s: Shortcut, _ data: HomeData) {
        switch s.target {
        case .liked: nav.open(.liked)
        case .album(let library, let id): nav.open(.album(library: library, id: id))
        case .artist(let library, let id): nav.open(.artist(library: library, id: id))
        case .playlist(let id): nav.open(.playlist(id: id))
        case .recent(let i): playRecent(data.recent, i)
        }
    }

    /// Lit les écoutes récentes à partir de `index` ; `resume` : à la position où elle en était.
    private func playRecent(_ list: [RecentFile], _ index: Int, resume: Bool = false) {
        Task {
            do {
                let tracks = try await repository.tracksByPaths(list.map(\.path))
                guard !tracks.isEmpty else { return }
                let found = tracks.firstIndex { $0.path == list[index].path }
                // Morceau introuvable : on part du premier, depuis son début (pas à la position d'un autre)
                let position = resume && found != nil ? list[index].lastPosition : 0
                player.play(tracks, startIndex: found ?? 0, startPosition: position)
            } catch {
                if !error.isCancellation { nav.show(error.readable) }
            }
        }
    }

    private func resume(_ data: HomeData) {
        guard let last = data.recent.first else { return }
        // Déjà chargée dans le lecteur (en pause) : reprendre là où elle en est
        if player.currentPath == last.path {
            if !player.isPlaying { player.togglePlay() }
            return
        }
        let repository = repository
        Task {
            // La file gardée sur l'iPhone, si elle s'arrêtait sur ce morceau : on la retrouve telle
            // quelle (même sans réseau), à la position exacte ; sinon les écoutes du serveur
            let local = await Task.detached { repository.localResume() }.value
            if let local, local.tracks.indices.contains(local.index), local.tracks[local.index].path == last.path {
                player.play(local.tracks, startIndex: local.index, startPosition: Double(local.positionMs) / 1000)
            } else {
                playRecent(data.recent, 0, resume: true)
            }
        }
    }
}

/// Le contenu chargé de l'accueil (sous le scaffold, qui en donne la largeur).
private struct HomeContent: View {
    var data: HomeData
    var shortcuts: [Shortcut]
    var hiddenCount: Int
    @Binding var editing: Bool
    var onResume: () -> Void
    var onShortcut: (Shortcut) -> Void
    var onHide: (Shortcut) -> Void
    var onRestore: () -> Void

    @Environment(Repository.self) private var repository
    @Environment(Player.self) private var player
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm
    @Environment(\.contentWidth) private var width

    var body: some View {
        let last = data.recent.first
        let large = width >= 1000
        Group {
            if let last, !shortcuts.isEmpty, large {
                // Tablette à l'horizontale : la reprise à gauche, les raccourcis sur deux colonnes à
                // droite, à la même hauteur (trois rangées)
                HStack(alignment: .top, spacing: 12) {
                    ResumeHero(last: last, wide: true, onResume: onResume)
                        .padding(.leading, 20)
                        .padding(.top, 7)
                    grid(columns: 2)
                }
                .padding(.top, 12)
                .padding(.bottom, 4)
            } else {
                if let last {
                    ResumeHero(last: last, wide: false, onResume: onResume)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                }
                if !shortcuts.isEmpty { grid(columns: nil).padding(.leading, 20) }
            }
            if !data.playlists.isEmpty && !editing {
                AllPlaylistsLink { nav.open(.playlists) }
                    .padding(.leading, 20)
                    .padding(.top, 6)
                    .transition(.opacity)
            }
        }
        .animation(.snappy, value: editing)
        .animation(.snappy, value: shortcuts)

        if !data.mixes.isEmpty {
            SectionHeader(String(localized: "Mix pour vous"))
            mixes(large: large)
        }

        if !data.recentlyAdded.isEmpty {
            SectionHeader(String(localized: "Ajoutés récemment", comment: "Section de l'accueil : les derniers albums ajoutés")) { nav.open(.albums) }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(data.recentlyAdded) { a in
                        AlbumCard(
                            title: a.title, subtitle: a.artist.trimmingCharacters(in: .whitespaces).isEmpty ? nil : a.artist,
                            cover: a.cover, width: 148, badge: a.quality, year: a.year
                        ) { nav.open(.album(library: a.libraryId, id: a.id)) }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
        }

        if !data.playlists.isEmpty {
            SectionHeader(String(localized: "Vos playlists")) { nav.open(.playlists) }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(data.playlists) { p in
                        PlaylistSleeve(
                            p.name, subtitle: p.isSmart ? String(localized: "Playlist intelligente") : nil, count: p.isSmart ? nil : Int(p.trackCount),
                            color: Color(hexString: p.color) ?? rm.accent,
                            covers: playlistCovers(p, in: data.covers)
                        ) { nav.open(.playlist(id: p.id)) }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
        }

        if !data.genres.isEmpty {
            SectionHeader(String(localized: "Explorer par genre"))
            HomeGenreGrid(genres: data.genres, covers: data.genreCovers) { nav.open(.genre(name: $0)) }
        }
    }

    private func grid(columns: Int?) -> some View {
        ShortcutGrid(
            items: shortcuts, editing: $editing, hiddenCount: hiddenCount, columns: columns,
            onOpen: onShortcut, onHide: onHide, onRestore: onRestore
        )
    }

    @ViewBuilder
    private func mixes(large: Bool) -> some View {
        if large {
            // Tablette à l'horizontale : les mix se partagent toute la largeur (cinq places,
            // laissées vides s'il en manque, pour ne pas étirer les cartes)
            GridRowView(Array(data.mixes.prefix(5)), columns: 5, spacing: 14) { mix in
                card(mix, width: nil)
            }
            .padding(.horizontal, 20)
        } else {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(data.mixes) { card($0, width: 164) }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
        }
    }

    private func card(_ mix: Mix, width: CGFloat?) -> some View {
        MixCard(
            mix: mix, width: width,
            onPlay: { Task { await playMix(mix, repository: repository, player: player, nav: nav) } },
            onOpen: { nav.open(.mix(mix.route)) }
        )
    }
}

/// Genres en tuiles teintées, comme sur le bureau : deux colonnes sur un téléphone, trois ou plus
/// sur tablette.
private struct HomeGenreGrid: View {
    var genres: [GenreMix]
    var covers: [String: [String]]
    var onOpen: (String) -> Void
    @Environment(\.contentWidth) private var width

    var body: some View {
        let inner = width - 40
        let columns = inner >= 560 ? max(3, Int(inner / 200)) : 2
        GridRows(genres, columns: columns, spacing: 12, insets: EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20)) { g in
            GenreTile(g.name, subtitle: String(localized: "\(g.tracks) titres"), covers: covers[g.name] ?? []) { onOpen(g.name) }
        }
    }
}

/// « Toutes les playlists › » sous les raccourcis : une capsule discrète.
private struct AllPlaylistsLink: View {
    var action: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "music.note.list")
                    .font(.system(size: 13, weight: .semibold))
                Text("Toutes les playlists")
                    .font(.rm(.text, size: 14, weight: .semibold, relativeTo: .subheadline))
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(rm.label.opacity(0.72))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(rm.label.opacity(0.06), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(PressableStyle())
    }
}
