import SwiftUI

/// Une page d'album chargée, avec ce que l'affichage en tire : calculé une fois au chargement,
/// pas à chaque rendu (les tags des fichiers sont du JSON en texte).
struct AlbumPage {
    var album: Album
    var tracks: [Track]
    var artistImage: String?
    var more: [Album]
    var similar: [Album]
    /// Les titres par disque.
    var discs: [AlbumDisc]
    /// Les étiquettes de qualité par titre ne servent que si les titres ne se valent pas.
    var mixedQuality: Bool
    /// Le titre de meilleure qualité, pour l'étiquette de l'en-tête.
    var best: Track?
    /// « Genre · 12 titres · 48 min · 1,2 Go »
    var meta: String
    var release: AlbumRelease

    init(album: Album, tracks: [Track], artistImage: String?, more: [Album], similar: [Album]) {
        self.album = album
        self.tracks = tracks
        self.artistImage = artistImage
        self.more = more
        self.similar = similar
        discs = albumDiscs(tracks)
        mixedQuality = Set(tracks.map { $0.quality?.label }).count > 1
        best = tracks.max { qualityScore($0) < qualityScore($1) }
        meta = [album.genre, tracksMeta(tracks)].compactMap { $0 }.joined(separator: " · ")
        release = AlbumRelease(tracks: tracks)
    }
}

/// Les titres d'un disque : son numéro et la position de ses titres dans la liste de l'album.
nonisolated struct AlbumDisc: Identifiable, Equatable, Sendable {
    var id: Int
    var indices: [Int]
}

/// Les titres par disque, les disques dans l'ordre de leur première apparition.
nonisolated func albumDiscs(_ tracks: [Track]) -> [AlbumDisc] {
    var order: [Int] = []
    var byDisc: [Int: [Int]] = [:]
    for (i, t) in tracks.enumerated() {
        if byDisc[t.discNumber] == nil { order.append(t.discNumber) }
        byDisc[t.discNumber, default: []].append(i)
    }
    return order.map { AlbumDisc(id: $0, indices: byDisc[$0] ?? []) }
}

/// Le rang d'une qualité : Hi-Res, puis sans perte, puis compressé, puis inconnue.
private func qualityScore(_ t: Track) -> Int {
    guard let q = t.quality else { return -1 }
    return (q.hiRes ? 4 : 0) + (q.lossless ? 2 : 0)
}

struct AlbumScreen: View {
    var library: Int64
    var id: String

    @Environment(Repository.self) private var repository
    @State private var loader = Loader<AlbumPage>()
    @State private var menu = false

    var body: some View {
        let page = loader.value
        DetailScaffold(page?.album.title ?? "", overImage: true, collapseAfter: 340, wideCollapseAfter: 120) {
            DetailLoadView(loader) { page in AlbumContent(page: page) }
        }
        .detailTopActions(likeAll: page.map(likeAll), onMore: page == nil ? nil : { menu = true })
        .load(loader, id: id, library: false) { try await load() }
        .sheet(isPresented: $menu) {
            if let page { AlbumMenuSheet(album: page.album, tracks: page.tracks) }
        }
    }

    /// En haut à droite : aimer tout l'album (cœur), sans confirmation pour aimer.
    private func likeAll(_ page: AlbumPage) -> LikeAll {
        let title = page.album.title
        let n = page.tracks.count
        return LikeAll(
            tracks: page.tracks,
            texts: LikeAllTexts(
                likeLabel: String(localized: "Aimer l'album"),
                dialogTitle: { _ in String(localized: "Retirer l'album des titres aimés ?") },
                dialogText: { _ in String(localized: "Les \(n) titres de « \(title) » ne seront plus dans vos titres aimés.") },
                done: { $0 ? String(localized: "Album ajouté aux titres aimés") : String(localized: "Album retiré des titres aimés") }
            ),
            askToLike: false
        )
    }

    private func load() async throws -> AlbumPage {
        let (album, tracks) = try await repository.album(library: library, id: id)
        async let more = moreAlbums(album)
        async let artistImage = artistImage(album)
        async let similar = similarAlbums(album)
        return AlbumPage(album: album, tracks: tracks, artistImage: await artistImage, more: await more, similar: await similar)
    }

    /// Les autres albums de l'artiste (sans ses participations), du plus récent au plus ancien.
    private func moreAlbums(_ album: Album) async -> [Album] {
        guard let artistId = album.artistId else { return [] }
        let list = (try? await repository.client.artistAlbums(library: library, id: artistId).data) ?? []
        return list.filter { $0.id != album.id && !$0.participation }.sortedByKey(by: >) { $0.year ?? 0 }
    }

    /// L'artiste seul, dans la bibliothèque de l'album (pas toute la liste de l'active).
    private func artistImage(_ album: Album) async -> String? {
        guard let artistId = album.artistId else { return nil }
        return try? await repository.artist(library: library, id: artistId).thumbnailPath
    }

    /// Albums du même genre, d'autres artistes : un tirage stable pour cet album, dans sa
    /// bibliothèque (celle de la liste en cache si c'est l'active).
    private func similarAlbums(_ album: Album) async -> [Album] {
        guard let genre = album.genre else { return [] }
        let pool: [Album]
        do {
            if try await repository.libraryId() == library {
                pool = try await repository.albums()
            } else {
                pool = try await repository.client.albums(library: library).unwrap()
            }
        } catch {
            return []
        }
        var rng = SeededRandom(seed: UInt64(bitPattern: Int64(javaHashCode(album.id))))
        let picked = pool
            .filter { $0.genre == genre && $0.id != album.id && $0.artistId != album.artistId && !$0.participation }
            .shuffled(using: &rng)
            .sortedByKey { $0.cover == nil ? 1 : 0 } // les pochettes d'abord
        return Array(picked.prefix(12))
    }
}

/// Le contenu de la page, sous le scaffold (qui donne la largeur de l'écran).
private struct AlbumContent: View {
    var page: AlbumPage

    @Environment(Player.self) private var player
    @Environment(Navigator.self) private var nav
    @Environment(\.isWide) private var wide
    @Environment(\.contentWidth) private var width

    var body: some View {
        let album = page.album
        let tracks = page.tracks
        let multiDisc = page.discs.count > 1
        if wide {
            AlbumPoster(page: page)
        } else {
            AlbumHeader(page: page)
            PlayShuffleButtons { player.play(tracks) } onShuffle: { player.play(tracks, shuffle: true) }
                .padding(.bottom, 14)
        }
        let row = { (index: Int, divider: Bool) in
            let track = tracks[index]
            return TrackRow(
                track, number: track.trackNumber ?? (index + 1),
                showArtist: track.artist != nil && track.artist != album.artist,
                divider: divider, showQuality: page.mixedQuality
            ) { player.play(tracks, startIndex: index) }
        }
        ForEach(page.discs) { disc in
            if multiDisc { DiscHeader(disc: disc.id, count: disc.indices.count) }
            // Grand écran : les titres sur deux colonnes, comme dans un livret
            if useBooklet(disc.indices.count, width: width) {
                Booklet(count: disc.indices.count, key: { "\(disc.id)-\($0)" }) { i, last in row(disc.indices[i], !last) }
            } else {
                // La liste ne change qu'avec un nouveau chargement : la position suffit comme clé
                ForEach(disc.indices, id: \.self) { i in row(i, true) }
            }
        }
        AlbumFooter(album: album, release: page.release)
        if !page.more.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(String(localized: "Autres albums de \(album.artist)"), onSeeAll: album.artistId.map { id in
                    { nav.open(.artist(library: album.libraryId, id: id)) }
                })
                AlbumCarousel(albums: page.more, showArtist: false) { nav.open(.album(library: $0.libraryId, id: $0.id)) }
            }
        }
        if !page.similar.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(String(localized: "Albums similaires"))
                AlbumCarousel(albums: page.similar, showArtist: true) { nav.open(.album(library: $0.libraryId, id: $0.id)) }
            }
        }
    }
}

// MARK: - Disques

private struct DiscHeader: View {
    var disc: Int
    var count: Int
    @Environment(\.palette) private var rm

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: Glyphs.album)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(rm.accentText)
            Overline(String(localized: "Disque \(disc)", comment: "Numéro du disque d'un album"))
            Text("\(count) titres").rmStyle(.bodySmall).foregroundStyle(rm.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Menu de l'album

private struct AlbumMenuSheet: View {
    var album: Album
    var tracks: [Track]

    @Environment(Navigator.self) private var nav
    @Environment(\.dismiss) private var dismiss
    @State private var pickPlaylist = false

    var body: some View {
        CollectionMenuSheet(
            title: album.title,
            subtitle: [album.artist.isEmpty ? nil : album.artist, String(localized: "\(tracks.count) titres")].compactMap { $0 }.joined(separator: " · "),
            tracks: tracks, nextToast: String(localized: "L'album sera lu ensuite"), queueToast: String(localized: "Album ajouté à la file d'attente"),
            queue: !pickPlaylist, oneLineSubtitle: true
        ) {
            Artwork(album.cover, seed: album.title, shape: .rounded(8))
        } content: {
            if !pickPlaylist {
                Grouped {
                    MenuRow(String(localized: "Ajouter à une playlist…"), icon: Glyphs.addToPlaylist) {
                        withAnimation(.snappy) { pickPlaylist = true }
                    }
                    if let artistId = album.artistId {
                        Separator(start: 52)
                        MenuRow(String(localized: "Voir l'artiste"), icon: Glyphs.artist) {
                            dismiss()
                            nav.open(.artist(library: album.libraryId, id: artistId))
                        }
                    }
                }
            } else {
                PlaylistPicker(tracks: tracks) { message in
                    dismiss()
                    if let message { nav.show(message) }
                }
            }
        }
    }
}

