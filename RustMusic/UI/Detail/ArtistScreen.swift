import SwiftUI

/// Les rayons de la discographie, dans l'ordre ; seuls ceux qui ont des albums s'affichent.
enum ArtistShelf: CaseIterable {
    case albums, singles, compilations, appears

    var label: String {
        switch self {
        case .albums: String(localized: "Albums", comment: "Rayon de la discographie d'un artiste")
        case .singles: String(localized: "Singles & EP", comment: "Rayon de la discographie d'un artiste")
        case .compilations: String(localized: "Compilations", comment: "Rayon de la discographie d'un artiste")
        case .appears: String(localized: "Participations", comment: "Rayon de la discographie : les albums d'autres artistes où il apparaît")
        }
    }

    /// Les albums du rayon, du plus récent au plus ancien.
    func albums(_ page: ArtistPage) -> [Album] {
        let list: [Album] = switch self {
        case .albums: page.albums.filter { !["single", "ep", "compilation"].contains($0.albumType.lowercased()) }
        case .singles: page.albums.filter { ["single", "ep"].contains($0.albumType.lowercased()) }
        case .compilations: page.albums.filter { $0.albumType.lowercased() == "compilation" }
        case .appears: page.appearsOn
        }
        return list.sortedByKey(by: >) { $0.year ?? 0 }
    }
}

/// Une page d'artiste chargée, avec ce que l'affichage en tire : calculé une fois au chargement,
/// pas à chaque rendu (rayons triés, titres mis en avant, genres, chiffres).
struct LoadedArtist {
    var page: ArtistPage
    var pinned: Bool
    /// Les rayons qui ont des albums, avec leurs albums triés.
    var shelves: [(shelf: ArtistShelf, albums: [Album])]
    /// Tous les titres, les plus écoutés d'abord (puis les autres, dans leur ordre) : les premiers
    /// sont mis en avant.
    var featured: [Track]
    /// Au moins un titre a été écouté : la section s'appelle « Les plus écoutés ».
    var hasPlays: Bool
    /// Les trois genres les plus présents.
    var genres: [String]
    /// « 12 albums · 140 titres · 9 h 30 min · 1991 – 2016 »
    var meta: String
    /// Les artistes similaires montrés (sans les « Various Artists »), dix au plus.
    var similar: [Artist]

    init(page: ArtistPage, pinned: Bool) {
        self.page = page
        self.pinned = pinned
        shelves = ArtistShelf.allCases.map { ($0, $0.albums(page)) }.filter { !$0.1.isEmpty }
        let played = page.topTracks.filter { $0.playCount > 0 }
        let playedIds = Set(played.map(\.id))
        featured = played + page.allTracks.filter { !playedIds.contains($0.id) }
        hasPlays = !played.isEmpty
        genres = topGenres(page.allTracks)
        meta = artistMeta(page)
        similar = Array(page.similar.filter {
            $0.name.range(of: "various", options: .caseInsensitive) == nil && $0.name.range(of: "divers", options: .caseInsensitive) == nil
        }.prefix(10))
    }
}

struct ArtistScreen: View {
    var library: Int64
    var id: String

    @Environment(Repository.self) private var repository
    @State private var loader = Loader<LoadedArtist>()
    /// Le portrait cherché en ligne, s'il manquait.
    @State private var portrait: String?
    @State private var menu = false
    @State private var showAll = false
    @State private var shelf = 0
    @State private var allAlbums = false

    var body: some View {
        let artist = loader.value
        DetailScaffold(artist?.page.artist.name ?? "", overImage: true, collapseAfter: 290, wideCollapseAfter: 120) {
            DetailLoadView(loader) { a in
                ArtistContent(artist: a, library: library, portrait: portrait, showAll: $showAll, shelf: $shelf, allAlbums: $allAlbums)
            }
        }
        .detailTopActions(likeAll: artist.map { likeAll($0.page) }, onMore: artist == nil ? nil : { menu = true })
        .load(loader, id: id, library: false) {
            let page = try await repository.artistPage(library: library, id: id)
            // Les épinglés de la bibliothèque de l'artiste, pas forcément l'active
            let pins = await repository.pins(library: library)
            return LoadedArtist(page: page, pinned: pins.contains { $0.kind.hasPrefix("artist") && $0.id == page.artist.id })
        }
        // Le portrait manquant est cherché en ligne à la visite (le serveur ne remplace jamais un portrait posé)
        .task(id: artist?.page.artist.id) {
            guard let a = artist?.page.artist, (a.thumbnailPath ?? "").trimmingCharacters(in: .whitespaces).isEmpty else { return }
            portrait = await repository.fetchArtistPortrait(library: library, artist: a)
        }
        .sheet(isPresented: $menu) {
            if let artist {
                ArtistMenuSheet(artist: artist.page.artist, tracks: artist.page.allTracks, pinned: artist.pinned, library: library) { on in
                    loader.update { $0.pinned = on }
                }
            }
        }
    }

    /// Cœur : aimer ou retirer tous les titres, après confirmation.
    private func likeAll(_ page: ArtistPage) -> LikeAll {
        let name = page.artist.name
        let n = page.allTracks.count
        return LikeAll(
            tracks: page.allTracks,
            texts: LikeAllTexts(
                likeLabel: String(localized: "Aimer tous les titres"),
                dialogTitle: { $0 ? String(localized: "Aimer tous les titres ?") : String(localized: "Retirer des titres aimés ?") },
                dialogText: {
                    $0 ? String(localized: "Les \(n) titres de \(name) rejoindront vos titres aimés.")
                        : String(localized: "Les \(n) titres de \(name) ne seront plus dans vos titres aimés.")
                },
                done: {
                    $0 ? String(localized: "Titres de \(name) aimés")
                        : String(localized: "Titres de \(name) retirés des titres aimés")
                }
            ),
            askToLike: true
        )
    }
}

/// Le contenu de la page, sous le scaffold (qui donne la largeur de l'écran).
private struct ArtistContent: View {
    var artist: LoadedArtist
    var library: Int64
    var portrait: String?
    @Binding var showAll: Bool
    @Binding var shelf: Int
    @Binding var allAlbums: Bool

    @Environment(Player.self) private var player
    @Environment(Navigator.self) private var nav
    @Environment(\.isWide) private var wide
    @Environment(\.contentWidth) private var width

    /// Albums montrés avant « Toute la discographie ».
    private let albumsPreview = 6

    var body: some View {
        let tracks = artist.page.allTracks
        let image = portrait ?? artist.page.artist.thumbnailPath
        if wide {
            ArtistPoster(artist: artist, image: image)
        } else {
            ArtistHero(artist: artist, image: image)
            PlayShuffleButtons { player.play(tracks) } onShuffle: { player.play(tracks, shuffle: true) }
                .padding(.bottom, 6)
        }
        trackSection
        discography
        similarArtists
        Spacer().frame(height: 12)
    }

    // MARK: Titres

    /// Les plus écoutés s'il y a des écoutes, sinon les premiers titres ; « tous les titres »
    /// déplie la liste.
    @ViewBuilder
    private var trackSection: some View {
        let all = artist.page.allTracks
        if !all.isEmpty {
            // Six sur grand écran (deux colonnes de trois), cinq sur téléphone
            let top = Array(artist.featured.prefix(wide ? 6 : 5))
            let shown = showAll ? all : top
            // Clés stables : en dépliant, les titres déjà là gardent leur ligne
            let keys = occurrenceKeys(shown.map(\.id))
            SectionHeader(artist.hasPlays && !showAll
                ? String(localized: "Les plus écoutés")
                : String(localized: "Titres", comment: "Section des titres d'un artiste"))
            let row = { (i: Int, divider: Bool) in
                let t = shown[i]
                return TrackRow(t, showArtist: false, subtitle: dotJoined(t.album, yearText(t.year)), divider: divider) {
                    player.play(shown, startIndex: i)
                }
            }
            // Grand écran : sur deux colonnes, comme dans un livret
            if useBooklet(shown.count, width: width) {
                Booklet(count: shown.count, key: { keys[$0] }) { i, last in row(i, !last) }
            } else {
                ForEach(Array(zip(shown.indices, keys)), id: \.1) { i, _ in row(i, i < shown.count - 1) }
            }
            if all.count > top.count {
                let more = String(localized: "Tous les titres · \(all.count)")
                ExpandToggle(text: showAll ? String(localized: "Réduire") : more, expanded: showAll) {
                    withAnimation(.snappy) { showAll.toggle() }
                }
            }
        }
    }

    // MARK: Discographie

    @ViewBuilder
    private var discography: some View {
        let shelves = artist.shelves
        if !shelves.isEmpty {
            let selected = min(max(shelf, 0), shelves.count - 1)
            let current = shelves[selected]
            SectionHeader(String(localized: "Discographie"))
            if shelves.count > 1 {
                TextTabs(shelves.map { "\($0.shelf.label) \($0.albums.count)" }, selected: selected) {
                    shelf = $0
                }
                .padding(.bottom, 10)
            }
            let showArtist = current.shelf == .appears
            GridRows(
                allAlbums ? current.albums : Array(current.albums.prefix(albumsPreview)),
                columns: gridColumns(2, minCell: 170, width: width), spacing: 14,
                insets: EdgeInsets(top: 0, leading: 20, bottom: 18, trailing: 20)
            ) { a in
                AlbumCard(
                    title: a.title, subtitle: showArtist && !a.artist.isEmpty ? a.artist : nil, cover: a.cover, width: nil,
                    badge: a.quality, year: a.year
                ) { nav.open(.album(library: a.libraryId, id: a.id)) }
            }
            if current.albums.count > albumsPreview {
                let more = String(localized: "Toute la discographie · \(current.albums.count)")
                ExpandToggle(text: allAlbums ? String(localized: "Réduire") : more, expanded: allAlbums) {
                    withAnimation(.snappy) { allAlbums.toggle() }
                }
            }
        }
    }

    // MARK: Artistes similaires

    @ViewBuilder
    private var similarArtists: some View {
        if !artist.similar.isEmpty {
            SectionHeader(String(localized: "Artistes similaires"))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(artist.similar) { a in
                        SimilarArtist(artist: a) { nav.open(.artist(library: library, id: a.id)) }
                    }
                }
            }
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollClipDisabled()
        }
    }
}

// MARK: - Chiffres

/// « 12 albums · 140 titres · 9 h 30 min · 1991 – 2016 »
private func artistMeta(_ page: ArtistPage) -> String {
    let own = page.albums
    return [
        own.isEmpty ? nil : String(localized: "\(own.count) albums"),
        String(localized: "\(page.allTracks.count) titres"),
        formatLongDuration(page.allTracks.reduce(0) { $0 + ($1.duration ?? 0) }),
        yearRange(own.compactMap(\.year).filter { $0 > 0 }),
    ].compactMap { $0 }.joined(separator: " · ")
}

/// Les trois genres les plus présents dans `tracks` (à égalité, dans l'ordre d'apparition).
nonisolated func topGenres(_ tracks: [Track]) -> [String] {
    var order: [String] = []
    var counts: [String: Int] = [:]
    for t in tracks {
        guard let g = t.genre, !g.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
        if counts[g] == nil { order.append(g) }
        counts[g, default: 0] += 1
    }
    return Array(order.sortedByKey(by: >) { counts[$0] ?? 0 }.prefix(3))
}

// MARK: - Éléments

/// « Tout afficher » en texte d'accent avec son chevron.
private struct ExpandToggle: View {
    var text: String
    var expanded: Bool
    var action: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(text).rmStyle(.labelLarge)
                Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 13, weight: .bold))
            }
            .foregroundStyle(rm.accentText)
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(PressableStyle())
        .padding(.leading, 12)
        .padding(.top, 4)
    }
}

private struct SimilarArtist: View {
    var artist: Artist
    var action: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                ArtistAvatar(artist).frame(width: 96, height: 96)
                Text(artist.name)
                    .font(.rm(.text, size: 14, weight: .semibold, relativeTo: .callout))
                    .lineLimit(1)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
                Text("\(artist.totalTracks) titres")
                    .font(.rm(.text, size: 11.5, relativeTo: .caption))
                    .foregroundStyle(rm.secondary)
                    .lineLimit(1)
            }
            .frame(width: 104)
            .padding(.vertical, 4)
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - Menu

private struct ArtistMenuSheet: View {
    var artist: Artist
    var tracks: [Track]
    var pinned: Bool
    var library: Int64
    var onPinned: (Bool) -> Void

    @Environment(Repository.self) private var repository
    @Environment(Navigator.self) private var nav
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        CollectionMenuSheet(
            title: artist.name, subtitle: String(localized: "\(tracks.count) titres"), tracks: tracks,
            nextToast: String(localized: "Les titres de \(artist.name) seront lus ensuite")
        ) {
            Artwork(artist.thumbnailPath, seed: artist.name, shape: .circle, fallback: .icon("person.fill"))
        } content: {
            Grouped {
                let text = pinned ? String(localized: "Retirer de l'accueil") : String(localized: "Épingler à l'accueil")
                MenuRow(text, icon: pinned ? "pin.fill" : "pin") { togglePin() }
            }
        }
    }

    private func togglePin() {
        let on = !pinned
        let id = artist.id
        dismiss()
        Task {
            do {
                // Le dépôt fait relire leurs épinglés à l'accueil et à la bibliothèque
                try await repository.setArtistPinned(library: library, id: id, pinned: on)
                onPinned(on)
                nav.show(on
                    ? String(localized: "Épinglé à l'accueil", comment: "Un artiste")
                    : String(localized: "Retiré de l'accueil", comment: "Un artiste"))
            } catch {
                nav.show(error.readable)
            }
        }
    }
}
