import SwiftUI

// MARK: - Albums

/// Pochette d'album avec son titre, son sous-titre (et l'année, toujours visible) et l'étiquette
/// Hi-Res. `width` nil : la carte prend la largeur de sa case (grilles). `covers` : une mosaïque
/// au lieu de la pochette.
struct AlbumCard: View {
    var title: String
    var subtitle: String?
    var cover: String?
    var width: CGFloat? = 150
    var badge: Quality?
    var covers: [String]?
    /// Toujours visible après le sous-titre, qui se raccourcit à sa place.
    var year: Int?
    var action: () -> Void
    @Environment(\.palette) private var rm

    init(
        title: String, subtitle: String?, cover: String?, width: CGFloat? = 150, badge: Quality? = nil,
        covers: [String]? = nil, year: Int? = nil, action: @escaping () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.cover = cover
        self.width = width
        self.badge = badge
        self.covers = covers
        self.year = year
        self.action = action
    }

    /// La carte d'un album de la bibliothèque : artiste, année et badge Hi-Res.
    init(_ album: Album, width: CGFloat? = nil, showArtist: Bool = true, action: @escaping () -> Void) {
        self.init(
            title: album.title, subtitle: showArtist && !album.artist.isEmpty ? album.artist : nil, cover: album.cover,
            width: width, badge: album.quality, year: album.year, action: action
        )
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    if let covers { Mosaic(covers, seed: title) } else { Artwork(cover, seed: title) }
                }
                .aspectRatio(1, contentMode: .fit)
                .coverShadow()
                Text(title)
                    .font(.rm(.text, size: 14, weight: .semibold, relativeTo: .subheadline))
                    .lineLimit(1)
                    .padding(.top, 8)
                HStack(spacing: 0) {
                    if let subtitle {
                        Text(subtitle).lineLimit(1).layoutPriority(0)
                    }
                    if let year {
                        Text((subtitle != nil ? " · " : "") + String(year)).lineLimit(1).fixedSize().layoutPriority(1)
                    }
                    if badge?.hiRes == true {
                        QualityTag(badge).padding(.leading, 6).fixedSize().layoutPriority(1)
                    }
                }
                .rmStyle(.bodySmall)
                .foregroundStyle(rm.secondary)
                .padding(.top, 2)
            }
            .frame(width: width, alignment: .leading)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

/// Grille de pochettes (deux colonnes sur un téléphone, plus sur iPad), dans un scaffold.
struct AlbumGrid: View {
    var albums: [Album]
    var onOpen: (Album) -> Void
    @Environment(\.contentWidth) private var width

    init(_ albums: [Album], onOpen: @escaping (Album) -> Void) {
        self.albums = albums
        self.onOpen = onOpen
    }

    var body: some View {
        GridRows(albums, columns: gridColumns(2, minCell: 170, width: width), spacing: 14,
                 insets: EdgeInsets(top: 9, leading: 20, bottom: 9, trailing: 20)) { a in
            AlbumCard(a) { onOpen(a) }
        }
    }
}

/// Album en liste : titre, « artiste · année » et Hi-Res ; nombre de titres et durée à droite.
struct AlbumListRow: View {
    var album: Album
    var endPadding: CGFloat = 20
    var action: () -> Void
    @Environment(\.palette) private var rm

    init(_ album: Album, endPadding: CGFloat = 20, action: @escaping () -> Void) {
        self.album = album
        self.endPadding = endPadding
        self.action = action
    }

    var body: some View {
        let a = album
        Button(action: action) {
            HStack(spacing: 0) {
                Artwork(a.cover, seed: a.title, shape: .rounded(8)).frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.title).font(.rm(.text, size: 15, weight: .semibold, relativeTo: .body)).lineLimit(1)
                    HStack(spacing: 0) {
                        Text(a.artist).lineLimit(1)
                        if let y = a.year { Text((a.artist.isEmpty ? "" : " · ") + String(y)).lineLimit(1).fixedSize() }
                        if a.quality?.hiRes == true { QualityTag(a.quality).padding(.leading, 6).fixedSize() }
                    }
                    .rmStyle(.bodySmall)
                    .foregroundStyle(rm.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 14)
                if a.totalTracks > 0 {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(String(localized: "\(a.totalTracks) titres")).rmStyle(.bodySmall).foregroundStyle(rm.secondary)
                        if a.totalDuration > 0 {
                            Text(formatLongDuration(a.totalDuration, compact: true))
                                .font(.rm(.text, size: 11.5, relativeTo: .caption))
                                .foregroundStyle(rm.secondary.opacity(0.7))
                        }
                    }
                    .lineLimit(1)
                    .padding(.leading, 10)
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, endPadding)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }
}

// MARK: - Artistes

/// Portrait rond d'un artiste, avec son liseré clair.
struct ArtistAvatar: View {
    var artist: Artist

    init(_ artist: Artist) { self.artist = artist }

    var body: some View { ArtistPortrait(artist.thumbnailPath, name: artist.name) }
}

/// Un artiste en galerie : grand avatar rond, nom et nombre de titres centrés.
struct ArtistCell: View {
    var artist: Artist
    var action: () -> Void
    @Environment(\.palette) private var rm

    init(_ artist: Artist, action: @escaping () -> Void) {
        self.artist = artist
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                ArtistAvatar(artist).aspectRatio(1, contentMode: .fit)
                Text(artist.name)
                    .font(.rm(.text, size: 14, weight: .semibold, relativeTo: .callout))
                    .lineLimit(1)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
                Text(String(localized: "\(artist.totalTracks) titres"))
                    .font(.rm(.text, size: 11.5, relativeTo: .caption))
                    .foregroundStyle(rm.secondary)
                    .lineLimit(1)
            }
            .padding(6)
            .frame(maxWidth: .infinity)
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(PressableStyle())
    }
}
