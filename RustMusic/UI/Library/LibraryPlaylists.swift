import SwiftUI

// Les playlists de la bibliothèque : en lignes simples (écran Playlists), en pochettes de disque
// ou en liste (section Playlists), « Titres aimés » en tête.

// MARK: - Playlists (écran Playlists)

/// Les pochettes d'une playlist : celles que le serveur a réunies (`collectionCovers`), sinon la
/// sienne.
nonisolated func playlistCovers(_ p: Playlist, in covers: [String: [String]]) -> [String] {
    covers["playlist:\(p.id)"] ?? [p.cover].compactMap { $0 }
}

/// Les playlists en lignes simples, mosaïque à gauche (écran Playlists).
struct LibraryPlaylistLinks: View {
    var playlists: [Playlist]
    var covers: [String: [String]]
    @Environment(Navigator.self) private var nav

    var body: some View {
        if playlists.isEmpty {
            EmptyState(String(localized: "Aucune playlist"), message: otherPlaylistsEmpty, icon: "music.note.list")
        }
        ForEach(playlists) { p in
            LibraryPlaylistLink(title: p.name, subtitle: p.subtitle()) { nav.open(.playlist(id: p.id)) } art: {
                Mosaic(playlistCovers(p, in: covers), seed: p.name, fallback: .icon(p.fallbackIcon))
            }
        }
    }
}

/// Ligne simple de l'écran Playlists : vignette de 60 pt, nom, sous-titre et chevron.
struct LibraryPlaylistLink<Art: View>: View {
    var title: String
    var subtitle: String
    var action: () -> Void
    @ViewBuilder var art: Art
    @Environment(\.palette) private var rm

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                art.frame(width: 60, height: 60)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).rmStyle(.bodyLarge).foregroundStyle(rm.label).lineLimit(1)
                    Text(subtitle).rmStyle(.bodySmall).foregroundStyle(rm.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                DisclosureChevron()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }
}

// MARK: - Playlists (bibliothèque)

private var otherPlaylistsEmpty: String {
    String(localized: "Créez-en une avec le bouton +, ou depuis le menu « … » d'un morceau.")
}

/// Les mesures de la grille de pochettes pour une largeur `width` (marges déduites).
private struct SleeveGrid {
    var columns: Int
    var cell: CGFloat
    var sleeve: CGFloat

    init(width: CGFloat) {
        columns = max(2, Int(width / 190))
        cell = width / CGFloat(columns)
        sleeve = max(1, (cell - 12) / 1.45)
    }
}

/// Les playlists en pochettes de disque (celles de l'accueil), « Titres aimés » en premier :
/// deux par ligne sur un téléphone, plus sur tablette. `width` : la largeur de l'écran.
struct LibraryPlaylistSleeves: View {
    var playlists: [Playlist]
    var covers: [String: [String]]
    var likedSubtitle: String
    var width: CGFloat

    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm

    private struct SleeveRow: Identifiable {
        var id: String
        /// nil : « Titres aimés ».
        var items: [Playlist?]
    }

    var body: some View {
        // Marges : 20 pt à gauche, 8 à droite (le disque qui dépasse fait la marge)
        let grid = SleeveGrid(width: max(width - 28, 0))
        let entries: [Playlist?] = [nil] + playlists
        let rows = stride(from: 0, to: entries.count, by: grid.columns).map { start in
            let items = Array(entries[start..<min(start + grid.columns, entries.count)])
            let first = items.first.flatMap { $0 }?.id
            return SleeveRow(id: "sleeves-" + (first.map { String($0) } ?? "liked"), items: items)
        }
        ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
            HStack(alignment: .top, spacing: 0) {
                // nil : « Titres aimés », seul de son espèce
                ForEach(row.items, id: \.?.id) { p in
                    sleeve(p, grid: grid).frame(width: grid.cell, alignment: .leading)
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.top, i == 0 ? 6 : 18)
        }
        if playlists.isEmpty {
            EmptyState(String(localized: "Aucune autre playlist"), message: otherPlaylistsEmpty, icon: "music.note.list")
        }
    }

    @ViewBuilder
    private func sleeve(_ p: Playlist?, grid: SleeveGrid) -> some View {
        if let p {
            PlaylistSleeve(
                p.name, subtitle: p.subtitle(), color: Color(hexString: p.color) ?? rm.accent,
                covers: playlistCovers(p, in: covers), sleeve: grid.sleeve, icon: p.fallbackIcon
            ) { nav.open(.playlist(id: p.id)) }
        } else {
            PlaylistSleeve(String(localized: "Titres aimés"), subtitle: likedSubtitle, color: rm.accent, covers: [], sleeve: grid.sleeve, icon: Glyphs.liked) {
                nav.open(.liked)
            }
        }
    }
}

/// Les playlists en liste : petite pochette d'où dépasse le disque, nom, titres et durée.
struct LibraryPlaylistRows: View {
    var playlists: [Playlist]
    var covers: [String: [String]]
    var likedSubtitle: String

    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm

    var body: some View {
        LibraryPlaylistRow(name: String(localized: "Titres aimés"), subtitle: likedSubtitle, duration: nil, color: rm.accent, covers: [], icon: Glyphs.liked) {
            nav.open(.liked)
        }
        ForEach(playlists) { p in
            LibraryPlaylistRow(
                name: p.name, subtitle: p.subtitle(),
                duration: p.duration > 0 && !p.isSmart ? formatLongDuration(Double(p.duration), compact: true) : nil,
                color: Color(hexString: p.color) ?? rm.accent,
                covers: playlistCovers(p, in: covers), icon: p.fallbackIcon
            ) { nav.open(.playlist(id: p.id)) }
        }
        if playlists.isEmpty {
            EmptyState(String(localized: "Aucune autre playlist"), message: otherPlaylistsEmpty, icon: "music.note.list")
        }
    }
}

private struct LibraryPlaylistRow: View {
    var name: String
    var subtitle: String
    var duration: String?
    var color: Color
    var covers: [String]
    var icon: String
    var action: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                LibraryPlaylistThumb(color: color, covers: covers, seed: name, icon: icon, size: 56)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                        .font(.rm(.text, size: 16, weight: .semibold, relativeTo: .body))
                        .foregroundStyle(rm.label)
                        .lineLimit(1)
                    Text(subtitle).rmStyle(.bodySmall).foregroundStyle(rm.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 14)
                if let duration {
                    Text(duration).rmStyle(.bodySmall).foregroundStyle(rm.secondary).lineLimit(1).padding(.leading, 10)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }
}

/// La pochette de playlist en petit : mosaïque ou couleur, le disque qui dépasse à droite.
private struct LibraryPlaylistThumb: View {
    var color: Color
    var covers: [String]
    var seed: String
    var icon: String
    var size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        ZStack(alignment: .leading) {
            VinylDisc(size: size - 4, color: color)
                .offset(x: size * 0.32)
            ZStack {
                if covers.isEmpty {
                    LinearGradient(colors: [color.lerp(.black, 0.15), color.lerp(.black, 0.65)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: icon)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: size / 2.6, height: size / 2.6)
                } else {
                    Mosaic(covers, seed: seed, shape: .square)
                }
                LinearGradient(colors: [.white.opacity(0.10), .clear, .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .frame(width: size, height: size)
            .clipShape(shape)
            .coverShadow(radius: 8)
        }
        .frame(width: size * 1.32, height: size, alignment: .leading)
    }
}
