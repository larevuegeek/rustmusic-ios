import SwiftUI

// Les écrans d'une section seule, hors de l'onglet Bibliothèque (« Tout voir » de l'accueil).

struct AlbumsScreen: View {
    @Environment(Repository.self) private var repository
    @Environment(Navigator.self) private var nav
    @State private var loaded = Loader<[Album]>()
    @State private var sort = AlbumSort.recent
    @State private var hiResOnly = false
    // Filtrée et triée une fois, pas à chaque `body`
    @State private var memo = LibraryMemo<[Album]>()

    var body: some View {
        let list = loaded.value.map { all in
            memo([all, sort, hiResOnly]) {
                all.filter { !$0.participation && (!hiResOnly || $0.quality != nil) }.sortedFor(sort)
            }
        }
        RootScaffold(String(localized: "Albums"), onRefresh: {
            _ = try? await repository.albums(force: true)
            await loaded.refresh()
        }) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AlbumSort.allCases) { s in
                        FilterPill(s.label, selected: sort == s) { sort = s }
                    }
                    FilterPill("Hi-Res", selected: hiResOnly) { hiResOnly.toggle() }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            LoadView(loaded) { _ in
                if let list {
                    if list.isEmpty {
                        EmptyState(String(localized: "Aucun album"), message: String(localized: "Rien à afficher avec ces filtres."), icon: Glyphs.album)
                    }
                    AlbumGrid(list) { nav.open(.album(library: $0.libraryId, id: $0.id)) }
                }
            }
        }
        .load(loaded) { try await repository.albums() }
    }
}

struct PlaylistsScreen: View {
    @Environment(Repository.self) private var repository
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm
    @State private var loaded = Loader<([Playlist], [String: [String]])>()
    @State private var creating = false

    var body: some View {
        RootScaffold(String(localized: "Playlists"), onRefresh: { await loaded.refresh() }) {
            LibraryPlaylistLink(title: String(localized: "Titres aimés"), subtitle: String(localized: "Vos favoris")) { nav.open(.liked) } art: {
                ZStack {
                    rm.accent
                    Image(systemName: Glyphs.liked)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(rm.onAccent)
                }
                .clipShape(.rect(cornerRadius: 10, style: .continuous))
            }
            LoadView(loaded) { value in
                LibraryPlaylistLinks(playlists: value.0, covers: value.1)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Nouvelle playlist", systemImage: "plus") { creating = true }
            }
        }
        .libraryCreatePlaylist(isPresented: $creating)
        .load(loaded, version: repository.playlistsVersion, library: false) {
            (try await repository.playlists(), await repository.collectionCovers())
        }
    }
}

extension View {
    /// « Nouvelle playlist » : son nom, puis la playlist créée, vide (les listes se relisent
    /// d'elles-mêmes, `playlistsVersion` ayant changé).
    func libraryCreatePlaylist(isPresented: Binding<Bool>) -> some View {
        modifier(LibraryCreatePlaylist(isPresented: isPresented))
    }
}

private struct LibraryCreatePlaylist: ViewModifier {
    @Binding var isPresented: Bool
    @Environment(Repository.self) private var repository
    @Environment(Navigator.self) private var nav

    func body(content: Content) -> some View {
        content.newPlaylistAlert(isPresented: $isPresented) { name in
            Task {
                do {
                    try await repository.createPlaylist(name: name)
                } catch {
                    if !error.isCancellation { nav.show(error.readable) }
                }
            }
        }
    }
}
