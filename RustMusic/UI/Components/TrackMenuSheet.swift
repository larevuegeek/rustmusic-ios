import SwiftUI

/// Les actions d'un morceau (appui long, bouton « … »), en feuille du bas. Présentée par la
/// coquille (`nav.trackMenu(track, onRemoved:)`) ; `onRemove` ajoute « Retirer de la playlist ».
struct TrackMenuSheet: View {
    var track: Track
    var onRemove: (() -> Void)?

    @Environment(Player.self) private var player
    @Environment(Repository.self) private var repository
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm
    @Environment(\.dismiss) private var dismiss
    @State private var pickPlaylist = false

    init(track: Track, onRemove: (() -> Void)?) {
        self.track = track
        self.onRemove = onRemove
    }

    var body: some View {
        let liked = repository.isLiked(track)
        RmSheet {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Artwork(track.thumbnailPath, seed: track.album ?? track.title, shape: .rounded(6))
                        .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(track.title).rmStyle(.titleMedium).lineLimit(1)
                        Text([track.artist, track.album].compactMap { $0 }.joined(separator: " — "))
                            .rmStyle(.bodySmall)
                            .foregroundStyle(rm.secondary)
                            .lineLimit(1)
                        QualityBadge(track.quality).padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(20)

                if pickPlaylist {
                    PlaylistPicker(tracks: [track]) { message in
                        dismiss()
                        if let message { nav.show(message) }
                    }
                    .transition(.opacity)
                } else {
                    actions(liked: liked).transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: pickPlaylist)
        }
    }

    @ViewBuilder
    private func actions(liked: Bool) -> some View {
        VStack(spacing: 12) {
            Grouped {
                MenuRow(String(localized: "Lire ensuite"), icon: Glyphs.playNext) {
                    player.playNext([track])
                    dismiss()
                    nav.show(String(localized: "Lu ensuite", comment: "Message bref : le titre sera lu juste après celui en cours"))
                }
                Separator(start: 52)
                MenuRow(String(localized: "Ajouter à la file d'attente"), icon: Glyphs.addToQueue) {
                    player.addToQueue([track])
                    dismiss()
                    nav.show(String(localized: "Ajouté à la file d'attente"))
                }
            }
            Grouped {
                MenuRow(liked ? String(localized: "Retirer des favoris") : String(localized: "J'aime", comment: "Action : ajouter le titre aux favoris"), icon: liked ? Glyphs.liked : Glyphs.like) {
                    toggleLike(track, liked: liked, repository: repository, nav: nav)
                    dismiss()
                }
                Separator(start: 52)
                MenuRow(String(localized: "Ajouter à une playlist…"), icon: Glyphs.addToPlaylist) { pickPlaylist = true }
            }
            if let lib = track.libraryId, track.albumId != nil || track.artistId != nil {
                Grouped {
                    if let album = track.albumId {
                        MenuRow(String(localized: "Voir l'album"), icon: Glyphs.album) {
                            dismiss()
                            nav.open(.album(library: lib, id: album))
                        }
                    }
                    if track.albumId != nil && track.artistId != nil { Separator(start: 52) }
                    if let artist = track.artistId {
                        MenuRow(String(localized: "Voir l'artiste"), icon: Glyphs.artist) {
                            dismiss()
                            nav.open(.artist(library: lib, id: artist))
                        }
                    }
                }
            }
            if let onRemove {
                Grouped {
                    MenuRow(String(localized: "Retirer de la playlist"), icon: Glyphs.remove, tint: rm.danger) {
                        dismiss()
                        onRemove()
                    }
                }
            }
        }
    }
}

/// Choix de la playlist où ajouter `tracks` (ou création d'une nouvelle), à poser dans une
/// feuille ; `onDone` reçoit le message à afficher (ajout réussi ou erreur).
struct PlaylistPicker: View {
    var tracks: [Track]
    var onDone: (String?) -> Void

    @Environment(Repository.self) private var repository
    @Environment(\.palette) private var rm
    @State private var playlists: [Playlist]?
    @State private var error: String?
    @State private var creating = false
    @State private var busy = false

    init(tracks: [Track], onDone: @escaping (String?) -> Void) {
        self.tracks = tracks
        self.onDone = onDone
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Ajouter à une playlist")
                .rmStyle(.titleMedium)
                .padding(.leading, 20)
                .padding(.bottom, 8)
            Grouped {
                MenuRow(String(localized: "Nouvelle playlist…"), icon: "plus") { creating = true }
            }
            .padding(.bottom, 12)
            if let error {
                Text(error).foregroundStyle(rm.secondary).padding(20)
            } else if let playlists {
                LazyVStack(spacing: 2) {
                    ForEach(playlists) { p in
                        Button { add(to: p) } label: {
                            HStack(spacing: 12) {
                                Artwork(p.cover, seed: p.name, shape: .rounded(5)).frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(p.name).rmStyle(.bodyLarge).lineLimit(1)
                                    Text(p.trackCount == 0 ? String(localized: "Vide", comment: "Une playlist sans aucun titre") : String(localized: "\(p.trackCount) morceaux"))
                                        .rmStyle(.bodySmall)
                                        .foregroundStyle(rm.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(RowPressStyle())
                        .disabled(busy)
                    }
                }
            } else {
                ProgressView().tint(rm.accent).frame(maxWidth: .infinity).padding(.vertical, 40)
            }
        }
        .task {
            do { playlists = try await repository.playlists().filter { !$0.isSmart } } catch { self.error = error.readable }
        }
        .newPlaylistAlert(isPresented: $creating) { name in create(name) }
    }

    private func add(to p: Playlist) {
        busy = true
        // Hors de la vue : la feuille se ferme pendant l'ajout
        Task {
            do {
                try await repository.addToPlaylist(p.id, tracks: tracks)
                onDone(String(localized: "Ajouté à « \(p.name) »", comment: "Message bref : les titres ont été ajoutés à la playlist nommée"))
            } catch {
                onDone(error.readable)
            }
        }
    }

    private func create(_ name: String) {
        busy = true
        Task {
            do {
                var id = try await repository.createPlaylist(name: name)
                if id == nil { id = try await repository.playlists().last { $0.name == name }?.id }
                guard let id else { throw ApiError.server(String(localized: "Playlist introuvable")) }
                try await repository.addToPlaylist(id, tracks: tracks)
                onDone(String(localized: "Ajouté à « \(name) »", comment: "Message bref : les titres ont été ajoutés à la playlist nommée"))
            } catch {
                onDone(error.readable)
            }
        }
    }
}

extension View {
    /// Nouvelle playlist : son nom (deux caractères au moins), puis « Créer ». Alerte native
    /// partagée par les écrans qui en créent ; `onCreate` reçoit le nom sans espaces autour.
    func newPlaylistAlert(isPresented: Binding<Bool>, onCreate: @escaping (String) -> Void) -> some View {
        modifier(NewPlaylistAlert(isPresented: isPresented, onCreate: onCreate))
    }
}

private struct NewPlaylistAlert: ViewModifier {
    @Binding var isPresented: Bool
    var onCreate: (String) -> Void
    @State private var name = ""

    func body(content: Content) -> some View {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        content
            .alert("Nouvelle playlist", isPresented: $isPresented) {
                TextField("Titre", text: $name)
                Button("Annuler", role: .cancel) { name = "" }
                Button("Créer") {
                    onCreate(trimmed)
                    name = ""
                }
                .disabled(trimmed.count < 2)
            }
    }
}
