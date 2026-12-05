import SwiftUI

/// Une ligne de morceau. `number` remplace la pochette (pages d'album) ; le morceau en cours est
/// signalé par un égaliseur animé (et un fond d'accent doux avec un numéro). Le bouton « … » et
/// l'appui long ouvrent les actions du morceau ; `onRemove` y ajoute « Retirer de la playlist ».
///
/// ```swift
/// ForEach(Array(tracks.enumerated()), id: \.element.id) { i, t in
///     TrackRow(t, number: t.trackNumber ?? i + 1, showQuality: mixedQuality) { player.play(tracks, startIndex: i) }
/// }
/// ```
struct TrackRow: View {
    var track: Track
    var number: Int?
    var showArtist = true
    var showArtwork = true
    var subtitle: String?
    var divider = true
    /// Ligne complète : « artiste · album · année », durée et format à droite.
    var details = false
    /// Étiquette Hi-Res sous le titre (inutile sur un album où tous les titres se valent).
    var showQuality = true
    var onRemove: (() -> Void)?
    var action: () -> Void

    @Environment(Player.self) private var player
    @Environment(Repository.self) private var repository
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm

    init(
        _ track: Track, number: Int? = nil, showArtist: Bool = true, showArtwork: Bool = true, subtitle: String? = nil,
        divider: Bool = true, details: Bool = false, showQuality: Bool = true, onRemove: (() -> Void)? = nil,
        action: @escaping () -> Void
    ) {
        self.track = track
        self.number = number
        self.showArtist = showArtist
        self.showArtwork = showArtwork
        self.subtitle = subtitle
        self.divider = divider
        self.details = details
        self.showQuality = showQuality
        self.onRemove = onRemove
        self.action = action
    }

    var body: some View {
        let isCurrent = player.current?.id == track.id
        let liked = repository.isLiked(track)
        let alpha = track.isAvailable ? 1.0 : 0.45
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button(action: action) {
                    HStack(spacing: 0) {
                        leading(isCurrent)
                        texts(isCurrent, alpha: alpha)
                        if liked {
                            Image(systemName: Glyphs.liked)
                                .font(.system(size: 13))
                                .foregroundStyle(rm.accentText)
                                .padding(.leading, 6)
                                .accessibilityLabel("Aimé")
                        }
                        trailing
                    }
                    .frame(minHeight: 60)
                    .padding(.leading, 20)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowPressStyle())
                Button { nav.trackMenu(track, onRemoved: onRemove) } label: {
                    Image(systemName: Glyphs.more)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(rm.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 4)
                .accessibilityLabel("Plus d'options")
            }
            if divider { Separator() }
        }
        .background(isCurrent && number != nil ? rm.accentSoft : .clear)
        .contentShape(Rectangle())
        .contextMenu { TrackContextMenu(track: track, onRemove: onRemove) }
    }

    @ViewBuilder
    private func leading(_ isCurrent: Bool) -> some View {
        if let number {
            Group {
                if isCurrent {
                    NowPlayingBars(playing: player.isPlaying, color: rm.accent).frame(width: 15, height: 15)
                } else {
                    Text("\(number)")
                        .font(.rm(.mono, size: 13, weight: .medium, relativeTo: .footnote))
                        .foregroundStyle(rm.secondary)
                }
            }
            .frame(minWidth: 28, alignment: .leading)
            .padding(.trailing, 12)
        } else if showArtwork {
            Artwork(track.thumbnailPath, seed: track.album ?? track.title, shape: .rounded(6))
                .frame(width: 46, height: 46)
                .overlay {
                    if isCurrent {
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.black.opacity(0.5))
                        NowPlayingBars(playing: player.isPlaying, color: .white).frame(width: 16, height: 16)
                    }
                }
                .padding(.trailing, 12)
        }
    }

    private func texts(_ isCurrent: Bool, alpha: Double) -> some View {
        let sub: String? = subtitle ?? (details ? dotJoined(track.artist, track.album) : showArtist ? track.artist : nil)
        let q = details || !showQuality ? nil : track.quality
        // L'année reste visible : c'est l'album qui se raccourcit
        let year = details ? yearText(track.year) : nil
        return VStack(alignment: .leading, spacing: 2) {
            Text(track.title)
                .rmStyle(.bodyLarge)
                .foregroundStyle((isCurrent ? rm.accentText : rm.label).opacity(alpha))
                .lineLimit(1)
            if sub != nil || q?.hiRes == true || year != nil {
                HStack(spacing: 0) {
                    if let sub { Text(sub).lineLimit(1) }
                    if let year { Text((sub != nil ? " · " : "") + year).lineLimit(1).fixedSize() }
                    if q?.hiRes == true { QualityTag(q).padding(.leading, sub != nil ? 6 : 0).fixedSize() }
                }
                .rmStyle(.bodySmall)
                .foregroundStyle(rm.secondary.opacity(alpha))
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var trailing: some View {
        if details {
            VStack(alignment: .trailing, spacing: 4) {
                if let d = track.duration {
                    Text(formatTime(d)).font(.rm(.mono, size: 12, weight: .medium, relativeTo: .caption))
                }
                FormatTag(track)
            }
            .foregroundStyle(rm.secondary)
            .padding(.leading, 8)
        } else if let d = track.duration {
            Text(formatTime(d))
                .rmStyle(.mono)
                .foregroundStyle(rm.secondary)
                .padding(.leading, 8)
        }
    }
}

/// Les actions rapides d'un morceau, pour `.contextMenu` (appui long) : lire ensuite, file
/// d'attente, j'aime, album, artiste, et « Plus… » qui ouvre la feuille complète (playlists).
struct TrackContextMenu: View {
    var track: Track
    var onRemove: (() -> Void)?

    @Environment(Player.self) private var player
    @Environment(Repository.self) private var repository
    @Environment(Navigator.self) private var nav

    var body: some View {
        let liked = repository.isLiked(track)
        Section {
            Button("Lire ensuite", systemImage: Glyphs.playNext) {
                player.playNext([track])
                nav.show(String(localized: "Lu ensuite", comment: "Message bref : le titre sera lu juste après celui en cours"))
            }
            Button("Ajouter à la file d'attente", systemImage: Glyphs.addToQueue) {
                player.addToQueue([track])
                nav.show(String(localized: "Ajouté à la file d'attente"))
            }
        }
        Section {
            Button(liked ? "Retirer des favoris" : "J'aime", systemImage: liked ? Glyphs.liked : Glyphs.like) {
                toggleLike(track, liked: liked, repository: repository, nav: nav)
            }
            // La feuille complète : ajout à une playlist, et le reste
            Button("Plus d'options…", systemImage: "ellipsis.circle") {
                nav.trackMenu(track, onRemoved: onRemove)
            }
        }
        if let lib = track.libraryId, track.albumId != nil || track.artistId != nil {
            Section {
                if let album = track.albumId {
                    Button("Voir l'album", systemImage: Glyphs.album) { nav.open(.album(library: lib, id: album)) }
                }
                if let artist = track.artistId {
                    Button("Voir l'artiste", systemImage: Glyphs.artist) { nav.open(.artist(library: lib, id: artist)) }
                }
            }
        }
        if let onRemove {
            Button("Retirer de la playlist", systemImage: Glyphs.remove, role: .destructive, action: onRemove)
        }
    }
}

/// J'aime / je n'aime plus, hors de la vue : la feuille ou le menu se ferment aussitôt, et leur
/// disparition ne doit pas annuler la requête.
func toggleLike(_ track: Track, liked: Bool, repository: Repository, nav: Navigator) {
    Task {
        do { try await repository.setLiked(track, !liked) } catch { nav.show(error.readable) }
    }
}

extension View {
    /// Glissements d'une ligne de morceau dans une `List` : « Lire ensuite » vers la droite,
    /// « File d'attente » vers la gauche (et « Retirer » si `onRemove`).
    func trackSwipeActions(_ track: Track, onRemove: (() -> Void)? = nil) -> some View {
        modifier(TrackSwipeActions(track: track, onRemove: onRemove))
    }
}

private struct TrackSwipeActions: ViewModifier {
    var track: Track
    var onRemove: (() -> Void)?
    @Environment(Player.self) private var player
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .leading) {
                Button("Lire ensuite", systemImage: Glyphs.playNext) {
                    player.playNext([track])
                    nav.show(String(localized: "Lu ensuite", comment: "Message bref : le titre sera lu juste après celui en cours"))
                }
                .tint(rm.accent)
            }
            .swipeActions(edge: .trailing) {
                if let onRemove {
                    Button("Retirer", systemImage: Glyphs.remove, role: .destructive, action: onRemove)
                }
                Button("File d'attente", systemImage: Glyphs.addToQueue) {
                    player.addToQueue([track])
                    nav.show(String(localized: "Ajouté à la file d'attente"))
                }
                .tint(.indigo)
            }
    }
}
