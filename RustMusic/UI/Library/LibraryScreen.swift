import SwiftUI

// MARK: - Sections

/// Les sections de la bibliothèque ; `rawValue` : le nom de la route et de l'onglet (« Albums »…),
/// gardé dans la session : jamais traduit. `label` : le nom affiché.
enum LibrarySection: String, CaseIterable {
    case albums = "Albums", artists = "Artists", songs = "Songs", playlists = "Playlists", genres = "Genres", folders = "Folders"

    var label: String {
        switch self {
        case .albums: String(localized: "Albums")
        case .artists: String(localized: "Artistes")
        case .songs: String(localized: "Morceaux")
        case .playlists: String(localized: "Playlists")
        case .genres: String(localized: "Genres")
        case .folders: String(localized: "Dossiers")
        }
    }
}

// MARK: - Écrans

/// L'onglet Bibliothèque : toutes les sections, choisies par les onglets en texte.
struct LibraryScreen: View {
    var body: some View { LibraryContent(fixed: nil) }
}

/// Une section de la bibliothèque seule, quand elle est choisie comme onglet du bas (ou ouverte
/// depuis l'accueil). `section` : « Albums », « Artists », « Songs », « Playlists », « Genres »
/// ou « Folders ».
struct LibrarySectionScreen: View {
    var section: String
    var body: some View { LibraryContent(fixed: LibrarySection(rawValue: section) ?? .albums) }
}

private struct LibraryContent: View {
    var fixed: LibrarySection?

    @Environment(Repository.self) private var repository
    @Environment(Player.self) private var player
    @Environment(Navigator.self) private var nav
    @Environment(SessionStore.self) private var store
    @Environment(\.profil) private var profil

    @State private var section: LibrarySection
    @State private var sort = AlbumSort.recent
    @State private var grid = true
    @State private var artistSort = LibraryArtistSort.name
    @State private var artistGrid = false
    @State private var playlistSort = LibraryPlaylistSort.order
    @State private var playlistGrid = true
    @State private var genreSort = LibraryGenreSort.tracks
    @State private var genreGrid = true
    @State private var songSort = LibrarySongSort.title
    // Tiré vers le bas : les morceaux repartent de la première page
    @State private var songsRound = 0
    @State private var songs = SongsPager()
    @State private var creating = false
    @State private var width: CGFloat = 390
    // Dossiers : le chemin ouvert (nil : la racine), chargé seulement dans cette section
    @State private var folderPath: String?
    @State private var folderMode = FolderMode.covers
    @State private var folderSort = FolderSort.name

    @State private var albums = Loader<[Album]>()
    // La bibliothèque des artistes vient avec eux : leurs pages s'ouvrent même sans les épinglés
    @State private var artists = Loader<(Int64, [Artist])>()
    @State private var pins = Loader<(Int64, [LibraryPin])>()
    @State private var playlists = Loader<([Playlist], [String: [String]])>()
    @State private var genres = Loader<[Genre]>()
    @State private var folder = Loader<FolderView>()

    // Les listes triées et groupées, calculées une fois (pas à chaque `body`), et seulement pour
    // la section affichée
    @State private var albumMemo = LibraryMemo<LetterLayout<Album>>()
    @State private var artistMemo = LibraryMemo<LetterLayout<Artist>>()
    @State private var playlistMemo = LibraryMemo<[Playlist]>()
    @State private var genreMemo = LibraryMemo<[Genre]>()
    @State private var folderMemo = LibraryMemo<FolderContent>()

    init(fixed: LibrarySection?) {
        self.fixed = fixed
        _section = State(initialValue: fixed ?? .albums)
    }

    /// Profil et bibliothèque : en changer repart de la racine des dossiers et de la première page.
    private var sessionKey: String { "\(store.scope.profilId ?? 0):\(store.scope.libraryId ?? 0)" }

    private var title: String { fixed?.label ?? String(localized: "Bibliothèque") }

    /// Une section seule (onglet du bas) ne lit que ses propres données ; l'onglet Bibliothèque
    /// les lit toutes, pour passer d'une section à l'autre sans attendre.
    private func shows(_ s: LibrarySection) -> Bool { fixed == nil || fixed == s }

    var body: some View {
        let albumGroups = section == .albums ? albums.value.map { all in
            let columns = grid ? gridColumns(2, minCell: 170, width: width) : nil
            return albumMemo([all, sort, columns]) {
                albumLayout(all.filter { !$0.participation }.sortedFor(sort), letter: libraryAlbumLetter(sort), columns: columns)
            }
        } : nil
        let artistGroups = section == .artists ? artists.value.map { value in
            let columns = artistGrid ? libraryArtistColumns(width: width) : nil
            return artistMemo([value.1, artistSort, columns]) {
                libraryArtistLayout(value.1.filter { $0.totalTracks > 0 }.sortedFor(artistSort), grouped: artistSort == .name, columns: columns)
            }
        } : nil

        ScrollViewReader { proxy in
            RootScaffold(title, onRefresh: { await refresh() }) {
                LibrarySwitcher()
                    .padding(.horizontal, 20)
                    .id("lib-top")
                if fixed == nil {
                    TextTabs(LibrarySection.allCases.map(\.label), selected: LibrarySection.allCases.firstIndex(of: section) ?? 0) { i in
                        section = LibrarySection.allCases[i]
                    }
                    .padding(.top, 4)
                    // Épinglés (albums, artistes) : seulement s'il y en a ; les titres aimés sont dans Playlists
                    if let pinned = pins.value, !pinned.1.isEmpty {
                        LibraryPinsRow(pins: pinned.1, libraryId: pinned.0)
                    }
                }
                Color.clear.frame(height: 10)
                sectionContent(albumGroups: albumGroups, artistGroups: artistGroups)
            }
            .overlay(alignment: .trailing) {
                // Une seule des deux listes existe : celle de la section affichée
                if let artistGroups {
                    alphabet(artistGroups, proxy: proxy)
                } else if let albumGroups {
                    alphabet(albumGroups, proxy: proxy)
                }
            }
            .onChange(of: folderPath) {
                withAnimation { proxy.scrollTo("lib-top", anchor: .top) }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .toolbar { toolbar }
        .libraryCreatePlaylist(isPresented: $creating)
        .load(albums, when: shows(.albums)) { try await repository.albums() }
        .load(artists, when: shows(.artists)) { (try await repository.libraryId(), try await repository.artists()) }
        // Les épinglés ne s'affichent qu'au-dessus des onglets de l'onglet Bibliothèque
        .load(pins, when: fixed == nil, version: repository.pinsVersion) {
            let lib = try await repository.libraryId()
            return (lib, await repository.pins(library: lib))
        }
        .load(playlists, when: shows(.playlists), version: repository.playlistsVersion, library: false) {
            (try await repository.playlists(), await repository.collectionCovers())
        }
        .load(genres, when: shows(.genres)) { try await repository.genres().sortedFor(.tracks) }
        .background {
            // Le dossier ouvert ne se charge que dans sa section
            if section == .folders {
                let path = folderPath
                Color.clear.load(folder, id: path) { try await repository.folder(path) }
            }
        }
        .task(id: section) {
            if section == .playlists { await repository.refreshLikes() }
        }
        .onChange(of: sessionKey) { folderPath = nil }
        .onChange(of: "\(sessionKey)|\(songSort.key)|\(songsRound)") {
            songs.reset(sortBy: songSort.key, sortDir: songSort.dir)
        }
    }

    // MARK: Barre du haut

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if fixed == nil || fixed == .playlists {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Nouvelle playlist", systemImage: "plus") { creating = true }
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
        }
        ProfileToolbarItem(profil: profil) { nav.open(.settings) }
    }

    // MARK: Alphabet

    /// L'alphabet du bord, quand la liste est groupée par lettre (artistes par nom, albums par
    /// titre ou par artiste) : sans groupes, `letters` est vide.
    @ViewBuilder
    private func alphabet<T>(_ layout: LetterLayout<T>, proxy: ScrollViewProxy) -> some View {
        if !layout.letters.isEmpty {
            AlphabetBar(letters: layout.letters) { l in
                if let key = layout.anchor(for: l) { proxy.scrollTo(key, anchor: .top) }
            }
            .padding(.vertical, 16)
        }
    }

    // MARK: Sections

    @ViewBuilder
    private func sectionContent(albumGroups: LetterLayout<Album>?, artistGroups: LetterLayout<Artist>?) -> some View {
        switch section {
        case .albums: albumsSection(albumGroups)
        case .artists: artistsSection(artistGroups)
        case .songs: songsSection
        case .playlists: playlistsSection
        case .genres: genresSection
        case .folders: foldersSection
        }
    }

    @ViewBuilder
    private func albumsSection(_ groups: LetterLayout<Album>?) -> some View {
        LoadView(albums) { _ in
            if let layout = groups {
                ListToolbar(
                    count: String(localized: "\(layout.size) albums"), sortLabel: sort.label, sorts: AlbumSort.allCases.map(\.label),
                    onSort: { sort = AlbumSort.allCases[$0] }, grid: grid, onGrid: { grid = $0 }
                )
                if layout.size == 0 {
                    EmptyState(String(localized: "Aucun album"), message: String(localized: "Lancez un scan depuis l'interface web du serveur."), icon: Glyphs.album)
                }
                AlbumItems(layout, endPadding: libraryAlbumLetter(sort) != nil ? 30 : 20) {
                    nav.open(.album(library: $0.libraryId, id: $0.id))
                }
            }
        }
    }

    @ViewBuilder
    private func artistsSection(_ groups: LetterLayout<Artist>?) -> some View {
        LoadView(artists) { value in
            if let layout = groups {
                let sorts = LibraryArtistSort.allCases
                ListToolbar(
                    count: String(localized: "\(layout.size) artistes"), sortLabel: artistSort.label, sorts: sorts.map(\.label),
                    onSort: { artistSort = sorts[$0] }, grid: artistGrid, onGrid: { artistGrid = $0 }
                )
                LibraryArtistItems(layout: layout, endPadding: artistSort == .name ? 30 : 20) {
                    nav.open(.artist(library: value.0, id: $0.id))
                }
            }
        }
    }

    @ViewBuilder
    private var songsSection: some View {
        let sorts = LibrarySongSort.allCases
        ListToolbar(
            count: songs.total > 0 ? String(localized: "\(songs.total) morceaux") : "", sortLabel: songSort.label,
            sorts: sorts.map(\.label), onSort: { songSort = sorts[$0] }
        ) {
            LibraryPlayShuffle(
                playLabel: String(localized: "Lire", comment: "VoiceOver : lire tous les morceaux"),
                shuffleLabel: String(localized: "Lecture aléatoire")
            ) {
                playAllSongs(songs, repository: repository, player: player, nav: nav)
            } onShuffle: {
                shuffleAllSongs(repository: repository, player: player, nav: nav)
            }
            .padding(.leading, 8)
        }
        .task(id: songs.generation) { songs.loadMore(repository) }
        SongItems(pager: songs, details: true) { i in
            playAllSongs(songs, start: i, repository: repository, player: player, nav: nav)
        }
    }

    @ViewBuilder
    private var playlistsSection: some View {
        LoadView(playlists) { value in
            let list = playlistMemo([value.0, playlistSort]) { value.0.sortedFor(playlistSort) }
            let sorts = LibraryPlaylistSort.allCases
            let liked = repository.liked.count
            let likedSub = liked == 0 ? String(localized: "Vos favoris") : String(localized: "\(liked) titres")
            ListToolbar(
                count: String(localized: "\(list.count + 1) playlists"), sortLabel: playlistSort.label, sorts: sorts.map(\.label),
                onSort: { playlistSort = sorts[$0] }, grid: playlistGrid, onGrid: { playlistGrid = $0 }
            )
            if playlistGrid {
                LibraryPlaylistSleeves(playlists: list, covers: value.1, likedSubtitle: likedSub, width: width)
            } else {
                LibraryPlaylistRows(playlists: list, covers: value.1, likedSubtitle: likedSub)
            }
        }
    }

    @ViewBuilder
    private var genresSection: some View {
        LoadView(genres) { all in
            let list = genreMemo([all, genreSort]) { all.sortedFor(genreSort) }
            let sorts = LibraryGenreSort.allCases
            ListToolbar(
                count: String(localized: "\(list.count) genres"), sortLabel: genreSort.label, sorts: sorts.map(\.label),
                onSort: { genreSort = sorts[$0] }, grid: genreGrid, onGrid: { genreGrid = $0 }
            )
            if list.isEmpty {
                EmptyState(String(localized: "Aucun genre"), message: String(localized: "Les genres viennent des tags de vos fichiers."), icon: "music.note")
            }
            if genreGrid {
                GenreGrid(list) { nav.open(.genre(name: $0.name)) }
            } else {
                ForEach(list) { g in
                    LibraryGenreRow(genre: g) { nav.open(.genre(name: g.name)) }
                }
            }
        }
    }

    @ViewBuilder
    private var foldersSection: some View {
        LoadView(folder) { view in
            let content = folderMemo([view, folderSort]) { FolderContent(view, sort: folderSort) }
            FolderBar(view: view, mode: $folderMode, sort: $folderSort, onOpen: { folderPath = $0 }) { shuffle in
                if let path = view.path { playFolder(path, shuffle: shuffle) }
            }
            FolderItems(content: content, mode: folderMode, onOpen: { folderPath = $0 }) { i in
                player.play(view.tracks, startIndex: i)
            }
        }
    }

    // MARK: Actions

    private func playFolder(_ path: String, shuffle: Bool) {
        Task {
            do {
                let tracks = try await repository.folderTracks(path)
                if tracks.isEmpty { nav.show(String(localized: "Aucun morceau dans ce dossier")) } else { player.play(tracks, shuffle: shuffle) }
            } catch {
                if !error.isCancellation { nav.show(error.readable) }
            }
        }
    }

    /// « Tirer pour actualiser » : les listes de l'écran relues en parallèle (albums et artistes
    /// passent outre le cache du dépôt). Serveur en erreur : les listes gardent ce qu'elles
    /// montrent, l'appli ne tombe pas.
    private func refresh() async {
        songsRound += 1
        let repository = repository
        let (albums, artists, pins, playlists, genres, folder) = (albums, artists, pins, playlists, genres, folder)
        await withTaskGroup(of: Void.self) { group in
            if shows(.albums) {
                group.addTask { @MainActor in
                    _ = try? await repository.albums(force: true)
                    await albums.refresh()
                }
            }
            if shows(.artists) {
                group.addTask { @MainActor in
                    _ = try? await repository.artists(force: true)
                    await artists.refresh()
                }
            }
            if fixed == nil { group.addTask { @MainActor in await pins.refresh() } }
            if shows(.playlists) { group.addTask { @MainActor in await playlists.refresh() } }
            if shows(.genres) { group.addTask { @MainActor in await genres.refresh() } }
            if section == .folders { group.addTask { @MainActor in await folder.refresh() } }
        }
    }
}

// MARK: - Chargement conditionnel

private extension View {
    /// `load(_:version:library:_:)` seulement si `needed` (constant pour un écran donné : la
    /// structure de la vue ne change pas).
    @ViewBuilder
    func load<Value>(
        _ loader: Loader<Value>, when needed: Bool, version: AnyHashable? = nil, library: Bool = true,
        _ block: @escaping () async throws -> Value
    ) -> some View {
        if needed {
            load(loader, version: version, library: library, block)
        } else {
            self
        }
    }
}
