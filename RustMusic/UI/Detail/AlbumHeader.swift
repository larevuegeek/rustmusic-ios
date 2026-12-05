import SwiftUI

// L'en-tête de la page d'un album : centré sur téléphone (`AlbumHeader`), en affiche sur grand
// écran (`AlbumPoster`).

struct AlbumHeader: View {
    var page: AlbumPage
    @Environment(\.palette) private var rm

    var body: some View {
        let album = page.album
        DetailHero(
            kicker: albumKicker(album), title: album.title, titleSize: 30, longTitleSize: 25, longAfter: 32, titleLines: 3
        ) {
            BlurredBackdrop(album.cover, seed: album.title)
        } art: {
            SleeveCover(album: album, tracks: page.tracks, size: 228)
        } details: {
            AlbumArtistLink(page: page).padding(.top, 12)
            Text(page.meta)
                .rmStyle(.bodySmall)
                .foregroundStyle(rm.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
            AlbumQualityTag(best: page.best).padding(.top, 12)
        }
    }
}

/// L'en-tête des grands écrans, en affiche : le titre en très grand à gauche sur les couleurs de
/// la pochette, les boutons dessous, et la pochette avec son disque à droite.
struct AlbumPoster: View {
    var page: AlbumPage
    @Environment(Player.self) private var player
    @Environment(\.palette) private var rm

    /// Côté de la pochette.
    private let cover: CGFloat = 272

    var body: some View {
        let album = page.album
        let tracks = page.tracks
        PosterHeader(
            kicker: albumKicker(album), title: album.title,
            // La place du disque, qui sort davantage pendant la lecture
            artTrail: cover * 0.34
        ) {
            BlurredBackdrop(album.cover, seed: album.title)
        } art: {
            SleeveCover(album: album, tracks: tracks, size: cover)
        } details: {
            AlbumArtistLink(page: page).padding(.top, 14).offset(x: -4)
            // L'étiquette de qualité passe à la ligne quand la place manque (iPad en portrait)
            let meta = Text(page.meta).rmStyle(.bodyMedium).foregroundStyle(rm.secondary)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { meta; AlbumQualityTag(best: page.best) }
                VStack(alignment: .leading, spacing: 6) { meta; AlbumQualityTag(best: page.best) }
            }
            .padding(.top, 6)
            PosterButtons { player.play(tracks) } onShuffle: { player.play(tracks, shuffle: true) }
        }
    }
}

/// L'artiste de l'album : sa photo ronde et son nom, vers sa page.
private struct AlbumArtistLink: View {
    var page: AlbumPage
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm

    var body: some View {
        let album = page.album
        Button {
            if let id = album.artistId { nav.open(.artist(library: album.libraryId, id: id)) }
        } label: {
            HStack(spacing: 8) {
                Artwork(page.artistImage, seed: album.artist, shape: .circle, fallback: .icon("person.fill"))
                    .frame(width: 26, height: 26)
                Text(album.artist)
                    .font(.rm(.text, size: 15, weight: .semibold, relativeTo: .subheadline))
                    .foregroundStyle(rm.label)
                    .lineLimit(1)
            }
            .padding(.leading, 4)
            .padding(.trailing, 10)
            .padding(.vertical, 4)
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .disabled(album.artistId == nil)
    }
}

/// « Album · 1997 »
private func albumKicker(_ album: Album) -> String {
    [albumTypeLabel(album.albumType), album.year.map(String.init)].compactMap { $0 }.joined(separator: " · ")
}

private func albumTypeLabel(_ type: String) -> String {
    switch type.lowercased() {
    case "single": String(localized: "Single", comment: "Type d'album : un single")
    case "ep": "EP"
    case "compilation": String(localized: "Compilation", comment: "Type d'album : une compilation")
    default: String(localized: "Album", comment: "Type d'album : un album")
    }
}

/// La pochette posée devant son disque : le vinyle dépasse un peu à droite, sort davantage et
/// tourne quand l'album est en lecture (comme le lecteur plein écran).
private struct SleeveCover: View {
    var album: Album
    var tracks: [Track]
    var size: CGFloat

    var body: some View {
        VinylSleeve(tracks: tracks, size: size) {
            Artwork(album.cover, seed: album.title, shape: .circle)
        } art: {
            Artwork(album.cover, seed: album.title, shape: .rounded(14), full: true)
        }
    }
}

/// La meilleure qualité de l'album (`best` : son meilleur titre), en étiquette plate sur une
/// ligne : or Hi-Res, vert sans perte.
private struct AlbumQualityTag: View {
    var best: Track?
    @Environment(\.palette) private var rm

    var body: some View {
        if let best, let format = best.formatName {
            let q = best.quality
            let parts: [String?] = if q?.label == "DSD" {
                [format, best.sampleRate.flatMap { $0 > 0 ? "DSD\($0 / 44100)" : nil }]
            } else if q?.lossless == true {
                [format, best.bitsPerSample.flatMap { $0 > 1 ? "\($0) bit" : nil }, formatKhz(best.sampleRate).map { "\($0) kHz" }]
            } else {
                [format, kbps(best.bitrate).map { "\($0) kbps" }]
            }
            let (fg, bg): (Color, Color) = if q?.hiRes == true {
                (rm.gold, rm.goldBg)
            } else if q?.lossless == true {
                (rm.lossless, rm.losslessBg)
            } else {
                (rm.secondary, rm.label.opacity(0.07))
            }
            Text(parts.compactMap { $0 }.joined(separator: " · ").uppercased())
                .font(.rm(.mono, size: 10.5, weight: .semibold, relativeTo: .caption2))
                .tracking(10.5 * 0.05)
                .lineLimit(1)
                .foregroundStyle(fg)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(bg, in: .rect(cornerRadius: 6))
        }
    }
}
