import SwiftUI

private struct PlaylistPage {
    var playlist: Playlist
    var tracks: [Track]
}

/// Ce que le menu de la playlist demande une fois refermé.
private enum PlaylistMenuAction { case edit, delete }

struct PlaylistScreen: View {
    var id: Int64

    @Environment(Repository.self) private var repository
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm
    @State private var loader = Loader<PlaylistPage>()
    @State private var menu = false
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var afterMenu: PlaylistMenuAction?

    var body: some View {
        let page = loader.value
        let playlist = page?.playlist
        let color = Color(hexString: playlist?.color) ?? rm.accent
        let icon = playlist?.fallbackIcon ?? "music.note.list"
        let state: LoadState<[Track]> = switch loader.state {
        case .loading: .loading
        case .failed(let message): .failed(message)
        case .loaded(let p, let refreshing): .loaded(p.tracks, refreshing: refreshing)
        }
        TrackCollection(
            title: playlist?.name ?? "", state: state, onRetry: { loader.reload() }, kind: playlist?.kind,
            description: playlist?.description, color: color, emptyTitle: String(localized: "Playlist vide"),
            emptyMessage: String(localized: "Ajoutez des titres depuis leur menu « … » : « Ajouter à une playlist »."), emptyIcon: icon,
            // Une playlist intelligente se remplit par ses règles : on n'en retire rien à la main
            onRemove: playlist.flatMap { p in p.isSmart ? nil : { track, index in remove(track, at: index, from: p) } }
        ) { list in
            ListArt(tracks: list, color: color, icon: icon, seed: playlist?.name ?? "playlist")
        }
        .detailTopActions(onMore: page == nil ? nil : { menu = true })
        .load(loader, id: id, version: repository.playlistsVersion, library: false) {
            let (p, t) = try await repository.playlist(id)
            return PlaylistPage(playlist: p, tracks: t)
        }
        // Une feuille à la fois : la suivante s'ouvre une fois le menu refermé
        .sheet(isPresented: $menu, onDismiss: {
            switch afterMenu {
            case .edit: editing = true
            case .delete: confirmDelete = true
            case nil: break
            }
            afterMenu = nil
        }) {
            if let page {
                PlaylistMenuSheet(playlist: page.playlist, tracks: page.tracks, color: color, icon: icon) { afterMenu = $0 }
            }
        }
        .sheet(isPresented: $editing) {
            if let playlist { PlaylistEditSheet(playlist: playlist) }
        }
        .alert("Supprimer « \(playlist?.name ?? "") » ?", isPresented: $confirmDelete) {
            Button("Annuler", role: .cancel) {}
            Button("Supprimer", role: .destructive) { if let playlist { delete(playlist) } }
        } message: {
            Text("La playlist et ses \(playlist?.trackCount ?? 0) titres seront supprimés du serveur. Les fichiers restent dans la bibliothèque.")
        }
    }

    private func remove(_ track: Track, at index: Int, from playlist: Playlist) {
        Task {
            do {
                try await repository.removeFromPlaylist(playlist.id, track: track, index: index)
                nav.show(String(localized: "Retiré de « \(playlist.name) »", comment: "Un titre retiré d'une playlist"))
            } catch {
                nav.show(error.readable)
            }
        }
    }

    private func delete(_ playlist: Playlist) {
        Task {
            do {
                try await repository.deletePlaylist(playlist.id)
                nav.back()
                nav.show(String(localized: "Playlist supprimée"))
            } catch {
                nav.show(error.readable)
            }
        }
    }
}

private struct PlaylistMenuSheet: View {
    var playlist: Playlist
    var tracks: [Track]
    var color: Color
    var icon: String
    var onAction: (PlaylistMenuAction) -> Void

    @Environment(Repository.self) private var repository
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        CollectionMenuSheet(
            title: playlist.name, subtitle: String(localized: "\(tracks.count) titres"), tracks: tracks,
            nextToast: String(localized: "La playlist sera lue ensuite"), queue: !tracks.isEmpty
        ) {
            ListArt(tracks: tracks, color: color, icon: icon, seed: playlist.name)
                .clipShape(.rect(cornerRadius: 8))
        } content: {
            Grouped {
                if !playlist.isSmart {
                    MenuRow(String(localized: "Modifier…"), icon: "pencil") {
                        onAction(.edit)
                        dismiss()
                    }
                    Separator(start: 52)
                }
                let pin = playlist.pinned ? String(localized: "Retirer de l'accueil") : String(localized: "Épingler à l'accueil")
                MenuRow(pin, icon: playlist.pinned ? "pin.fill" : "pin") {
                    togglePin()
                }
            }
            Grouped {
                MenuRow(String(localized: "Supprimer la playlist"), icon: "trash", tint: rm.danger) {
                    onAction(.delete)
                    dismiss()
                }
            }
        }
    }

    private func togglePin() {
        let pinned = playlist.pinned
        let id = playlist.id
        dismiss()
        Task {
            do {
                try await repository.setPlaylistPinned(id, pinned: !pinned)
                nav.show(pinned
                    ? String(localized: "Retirée de l'accueil", comment: "Une playlist")
                    : String(localized: "Épinglée à l'accueil", comment: "Une playlist"))
            } catch {
                nav.show(error.readable)
            }
        }
    }
}

/// Nom, description et couleur de la playlist (les couleurs d'accent de l'app ; l'icône de la
/// playlist est gardée telle quelle, comme sur Android).
private struct PlaylistEditSheet: View {
    var playlist: Playlist

    @Environment(Repository.self) private var repository
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var description: String
    @State private var color: String
    @State private var busy = false

    init(playlist: Playlist) {
        self.playlist = playlist
        _name = State(initialValue: playlist.name)
        _description = State(initialValue: playlist.description ?? "")
        _color = State(initialValue: (Color(hexString: playlist.color) ?? accentPresets[0].1).hexString)
    }

    var body: some View {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        NavigationStack {
            Form {
                Section {
                    VinylDisc(size: 104, color: Color(hexString: color) ?? rm.accent, hole: 5)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        .accessibilityHidden(true)
                }
                Section {
                    TextField("Nom", text: $name)
                        .onChange(of: name) { if name.count > 128 { name = String(name.prefix(128)) } }
                    TextField("Description", text: $description, axis: .vertical)
                        .lineLimit(1...4)
                        .onChange(of: description) { if description.count > 500 { description = String(description.prefix(500)) } }
                }
                Section("Couleur") {
                    HStack(spacing: 0) {
                        ForEach(accentPresets, id: \.0) { label, swatch in
                            swatchButton(label, swatch)
                            if label != accentPresets.last?.0 { Spacer(minLength: 2) }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .navigationTitle("Modifier la playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if busy {
                        ProgressView()
                    } else {
                        Button("Enregistrer") { save(trimmed) }.disabled(trimmed.isEmpty)
                    }
                }
            }
        }
        .tint(rm.accent)
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(busy)
    }

    private func swatchButton(_ label: String, _ swatch: Color) -> some View {
        let active = swatch.hexString == color
        return Button {
            withAnimation(.snappy(duration: 0.2)) { color = swatch.hexString }
        } label: {
            Circle()
                .fill(swatch)
                .padding(active ? 4 : 0)
                .overlay(Circle().strokeBorder(active ? rm.label : .clear, lineWidth: 2))
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func save(_ name: String) {
        busy = true
        Task {
            do {
                try await repository.updatePlaylist(
                    playlist.id, name: name, description: description.trimmingCharacters(in: .whitespacesAndNewlines),
                    color: color.lowercased(), icon: playlist.icon
                )
                dismiss()
                nav.show(String(localized: "Playlist enregistrée"))
            } catch {
                busy = false
                nav.show(error.readable)
            }
        }
    }
}
