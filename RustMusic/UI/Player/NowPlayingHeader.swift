import SwiftUI

// Les textes du lecteur plein écran : la barre du haut, le titre sous la pochette, et l'en-tête
// réduit au-dessus d'un panneau. Des vues à part : glisser le lecteur pour le fermer ne les
// redessine pas à chaque image.

/// Fermer, « Écouter sur… », l'album du morceau, minuterie, menu du morceau : boutons ronds en verre.
struct PlayerTopBar: View {
    var track: Track
    var onClose: () -> Void
    var onOutput: () -> Void
    var onSleep: () -> Void
    var onMenu: () -> Void
    @Environment(Player.self) private var player
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm

    var body: some View {
        let output = player.output
        let remote = output != nil
        HStack(spacing: 0) {
            GlassCircle("chevron.down", label: String(localized: "Fermer le lecteur"), iconSize: 19, action: onClose)
            // « Écouter sur… » à gauche, face à la lune à droite : le titre reste centré
            GlassCircle(outputIcon(remote), label: String(localized: "Écouter sur…"), iconSize: 17, tint: remote ? rm.accentText : onPlayer, action: onOutput)
                .padding(.leading, 8)
            Button { nav.openAlbum(of: track) } label: {
                VStack(spacing: 2) {
                    Overline(
                        output.map { String(localized: "Sur \($0.name)", comment: "L'appareil du réseau qui joue la musique") }
                            ?? String(localized: "Extrait de l'album"),
                        tracking: 0.16, size: 10)
                        .lineLimit(1)
                    Text(track.album ?? track.title)
                        .font(.rm(.text, size: 14, weight: .semibold, relativeTo: .subheadline))
                        .foregroundStyle(onPlayer)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .contentShape(.rect)
            }
            .buttonStyle(PressableStyle())
            .disabled(track.albumId == nil)
            .padding(.horizontal, 10)
            SleepButton(action: onSleep)
            GlassCircle(Glyphs.more, label: String(localized: "Plus d'actions"), iconSize: 18, action: onMenu)
                .padding(.leading, 8)
        }
        .frame(height: 60)
    }
}

/// Titre, artiste, album et année (qui mènent à leur page), et « J'aime ».
struct PlayerTitleRow: View {
    var track: Track
    @Environment(Repository.self) private var repository
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm

    var body: some View {
        let liked = repository.isLiked(track)
        let year = yearText(track.year)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                PlayerMarquee(text: track.title, font: .rm(.text, size: 26, weight: .extraBold, relativeTo: .title), tracking: -0.78, color: onPlayer)
                Button { nav.openArtist(of: track) } label: {
                    PlayerMarquee(text: track.artist ?? "", font: .rm(.text, size: 16, weight: .medium, relativeTo: .body), color: onPlayer.opacity(0.68))
                }
                .buttonStyle(PressableStyle())
                .disabled(track.artistId == nil)
                // L'album et l'année, qui mènent à la page de l'album
                if track.album != nil || year != nil {
                    Button { nav.openAlbum(of: track) } label: {
                        HStack(spacing: 0) {
                            if let album = track.album {
                                Text(album).lineLimit(1)
                            }
                            if let year {
                                Text((track.album != nil ? "  ·  " : "") + year).lineLimit(1).fixedSize()
                            }
                        }
                        .font(.rm(.text, size: 14, relativeTo: .subheadline))
                        .foregroundStyle(onPlayer.opacity(0.5))
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(track.albumId == nil)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            GlassCircle(
                liked ? Glyphs.liked : Glyphs.like, label: liked ? String(localized: "Retirer des favoris") : String(localized: "J'aime"),
                size: 46, iconSize: 21, tint: liked ? rm.accentText : onPlayer
            ) {
                toggleLike(track, liked: liked, repository: repository, nav: nav)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: liked)
        }
        .padding(.top, 14)
        .padding(.bottom, 10)
    }
}

/// En-tête réduit au-dessus d'un panneau : petite pochette, titre et artiste.
struct CompactHeader: View {
    var track: Track

    var body: some View {
        HStack(spacing: 14) {
            Artwork(track.thumbnailPath, seed: track.album ?? track.title, shape: .rounded(10))
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 1) {
                Text(track.title)
                    .font(.rm(.text, size: 17, weight: .bold, relativeTo: .headline))
                    .foregroundStyle(onPlayer)
                    .lineLimit(1)
                Text(track.artist ?? "")
                    .font(.rm(.bodyMedium))
                    .foregroundStyle(onPlayer.opacity(0.65))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 10)
    }
}

extension Navigator {
    /// La page de l'album du morceau (le lecteur se referme), s'il est connu.
    fileprivate func openAlbum(of track: Track) {
        guard let lib = track.libraryId, let album = track.albumId else { return }
        open(.album(library: lib, id: album))
    }

    /// La page de l'artiste du morceau (le lecteur se referme), s'il est connu.
    fileprivate func openArtist(of track: Track) {
        guard let lib = track.libraryId, let artist = track.artistId else { return }
        open(.artist(library: lib, id: artist))
    }
}
