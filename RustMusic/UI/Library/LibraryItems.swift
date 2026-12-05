import SwiftUI

// Les lignes et vignettes de la bibliothèque : morceaux, épinglés, artistes, genres, boutons de
// barre. Les playlists sont dans LibraryPlaylists.swift.

// MARK: - Morceaux

/// Un morceau d'une liste, avec sa position (identité stable même si un titre revient deux fois).
nonisolated struct LibraryIndexedTrack: Identifiable, Sendable {
    var id: String
    var index: Int
    var track: Track

    static func of(_ tracks: [Track], prefix: String, from start: Int = 0) -> [LibraryIndexedTrack] {
        tracks.enumerated().map { i, t in
            let index = start + i
            return LibraryIndexedTrack(id: "\(prefix)-\(t.id)#\(index)", index: index, track: t)
        }
    }
}

/// « 12 albums · 140 titres » : les deux compteurs d'un artiste ou d'un genre (deux clés au
/// pluriel, jointes d'un point médian).
private func libraryAlbumsAndTracks(_ albums: Int64, _ tracks: Int64) -> String {
    "\(String(localized: "\(albums) albums")) · \(String(localized: "\(tracks) titres"))"
}

// MARK: - Épinglés

/// Épinglés : albums (carrés) et artistes (ronds).
struct LibraryPinsRow: View {
    var pins: [LibraryPin]
    var libraryId: Int64
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 12) {
                // Un album et un artiste peuvent porter le même identifiant
                ForEach(pins, id: \.self) { p in
                    let artist = p.kind != "album"
                    Button {
                        nav.open(artist ? .artist(library: libraryId, id: p.id) : .album(library: libraryId, id: p.id))
                    } label: {
                        VStack(spacing: 6) {
                            Artwork(p.cover, seed: p.title, shape: artist ? .circle : .rounded(14), fallback: artist ? .icon("person.fill") : .music)
                                .frame(width: 64, height: 64)
                            Text(p.title)
                                .font(.rm(.text, size: 11, relativeTo: .caption2))
                                .foregroundStyle(rm.soft)
                                .lineLimit(1)
                        }
                        .frame(width: 72)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 4)
        }
    }
}

// MARK: - Artistes

/// Les colonnes de la galerie d'artistes : trois sur un téléphone, plus sur grand écran.
nonisolated func libraryArtistColumns(width: CGFloat) -> Int { gridColumns(3, minCell: 130, width: width) }

/// Les artistes (déjà triés) prêts à afficher, groupés par lettre si `grouped` : à calculer une
/// fois, pas à chaque `body`. `columns` : en galerie (avatars ronds), sinon nil.
nonisolated func libraryArtistLayout(_ sorted: [Artist], grouped: Bool, columns: Int?) -> LetterLayout<Artist> {
    letterLayout(
        sorted, letter: grouped ? { $0.name.initial } : nil, columns: columns,
        headerKey: { "h-\($0)" },
        rowKey: { row in "ar-" + (row.first?.id ?? "") },
        itemKey: { "a-" + $0.id }
    )
}

/// Les artistes en liste ou en galerie, selon `layout`.
struct LibraryArtistItems: View {
    var layout: LetterLayout<Artist>
    var endPadding: CGFloat = 20
    var onOpen: (Artist) -> Void

    var body: some View {
        LetterGroupedItems(layout, insets: EdgeInsets(top: 6, leading: 14, bottom: 6, trailing: endPadding - 6)) { a in
            ArtistCell(a) { onOpen(a) }
        } row: { a in
            LibraryArtistRow(artist: a, endPadding: endPadding) { onOpen(a) }
        }
    }
}

/// Un artiste en liste : portrait rond, nom, albums et titres.
private struct LibraryArtistRow: View {
    var artist: Artist
    var endPadding: CGFloat
    var action: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ArtistAvatar(artist).frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 1) {
                    Text(artist.name)
                        .font(.rm(.text, size: 16, weight: .semibold, relativeTo: .body))
                        .foregroundStyle(rm.label)
                        .lineLimit(1)
                    Text(libraryAlbumsAndTracks(artist.totalAlbums, artist.totalTracks))
                        .rmStyle(.bodySmall)
                        .foregroundStyle(rm.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 20)
            .padding(.trailing, endPadding)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }
}

// MARK: - Genres

/// Un genre en liste : vignette à sa couleur avec son icône duotone, comptes, pochettes en pile.
struct LibraryGenreRow: View {
    var genre: Genre
    var action: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        let g = genre
        let hue = hueOf(g.name)
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button(action: action) {
            HStack(spacing: 0) {
                ZStack {
                    LinearGradient(colors: [.hsv(hue, 0.42, 0.26), .hsv(hue, 0.35, 0.10)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    GenreIcon(g.name)
                        .foregroundStyle(Color.hsv(hue, 0.30, 0.96))
                        .frame(width: 30, height: 30)
                        .rotationEffect(.degrees(-10))
                }
                .frame(width: 56, height: 56)
                .clipShape(shape)
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(colors: [Color.hsv(hue, 0.30, 0.95).opacity(0.22), .clear], startPoint: .top, endPoint: .bottom),
                        lineWidth: 1
                    )
                )
                VStack(alignment: .leading, spacing: 1) {
                    Text(g.name)
                        .font(.rm(.text, size: 16, weight: .semibold, relativeTo: .body))
                        .foregroundStyle(rm.label)
                        .lineLimit(1)
                    Text(libraryAlbumsAndTracks(g.totalAlbums, g.totalTracks))
                        .rmStyle(.bodySmall)
                        .foregroundStyle(rm.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 14)
                // Les pochettes du genre en pile, la première devant
                let covers = Array(g.covers.prefix(3))
                if !covers.isEmpty {
                    let cover = RoundedRectangle(cornerRadius: 6, style: .continuous)
                    ZStack(alignment: .leading) {
                        ForEach(Array(covers.indices.reversed()), id: \.self) { i in
                            Artwork(covers[i], seed: g.name, shape: .rounded(6))
                                .frame(width: 34, height: 34)
                                .overlay(cover.strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
                                .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
                                .offset(x: 14 * CGFloat(i))
                        }
                    }
                    .frame(width: 34 + 14 * CGFloat(covers.count - 1), height: 34, alignment: .leading)
                    .padding(.leading, 10)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }
}

// MARK: - Boutons de barre

/// Lire et Aléatoire, compacts, au bout d'une barre : une pastille d'accent et une icône.
struct LibraryPlayShuffle: View {
    var playLabel: String
    var shuffleLabel: String
    var onPlay: () -> Void
    var onShuffle: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onPlay) {
                Image(systemName: Glyphs.play)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(rm.onAccent)
                    .frame(width: 36, height: 36)
                    .background(rm.accent, in: .circle)
                    .contentShape(Circle())
            }
            .buttonStyle(PressableStyle(scale: 0.9))
            .accessibilityLabel(playLabel)
            Button(action: onShuffle) {
                Image(systemName: Glyphs.shuffle)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(rm.label)
                    .frame(width: 38, height: 38)
                    .contentShape(Circle())
            }
            .buttonStyle(PressableStyle(scale: 0.9))
            .accessibilityLabel(shuffleLabel)
        }
    }
}
