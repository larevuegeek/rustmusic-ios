import SwiftUI

// L'en-tête de la page d'un artiste : centré sur téléphone (`ArtistHero`), en affiche sur grand
// écran (`ArtistPoster`). `image` : son portrait (celui cherché en ligne s'il manquait).

struct ArtistHero: View {
    var artist: LoadedArtist
    var image: String?
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm

    var body: some View {
        let page = artist.page
        DetailHero(
            kicker: String(localized: "Artiste", comment: "Surtitre de la page d'un artiste"), title: page.artist.name,
            titleSize: 36, longTitleSize: 28, longAfter: 22, titleLines: 2, artGap: 24
        ) {
            BlurredBackdrop(image ?? page.albums.first?.cover, seed: page.artist.name)
        } art: {
            HeroPortrait(image: image, name: page.artist.name, size: 196)
        } details: {
            Text(artist.meta)
                .rmStyle(.bodySmall)
                .foregroundStyle(rm.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 10)
            if !artist.genres.isEmpty {
                // Les genres principaux, chacun vers sa page
                DotLinks(artist.genres, style: .bodySmall) { nav.open(.genre(name: artist.genres[$0])) }
                    .padding(.top, 6)
            }
        }
    }
}

/// Grand écran : l'en-tête en affiche, le nom en très grand et le portrait rond à droite.
struct ArtistPoster: View {
    var artist: LoadedArtist
    var image: String?
    @Environment(Player.self) private var player
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm

    var body: some View {
        let page = artist.page
        PosterHeader(kicker: String(localized: "Artiste", comment: "Surtitre de la page d'un artiste"), title: page.artist.name, artTrail: 24) {
            BlurredBackdrop(image ?? page.albums.first?.cover, seed: page.artist.name)
        } art: {
            HeroPortrait(image: image, name: page.artist.name, size: 248)
        } details: {
            Text(artist.meta)
                .rmStyle(.bodyMedium)
                .foregroundStyle(rm.secondary)
                .padding(.top, 12)
            if !artist.genres.isEmpty {
                DotLinks(artist.genres, style: .bodyMedium) { nav.open(.genre(name: artist.genres[$0])) }
                    .padding(.top, 4)
                    .offset(x: -2)
            }
            PosterButtons { player.play(page.allTracks) } onShuffle: { player.play(page.allTracks, shuffle: true) }
        }
    }
}

/// Le portrait des en-têtes : grand, ombré, au liseré plus lumineux.
private struct HeroPortrait: View {
    var image: String?
    var name: String
    var size: CGFloat

    var body: some View {
        ArtistPortrait(image, name: name, rimTop: 0.30, rimBottom: 0.04, shadow: 28, full: true)
            .frame(width: size, height: size)
    }
}
