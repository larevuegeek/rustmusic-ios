import SwiftUI

/// Menu d'un mix (onglet et page) : lire, lire ensuite, file, nouveau tirage, garder en playlist
/// (le tirage figé dans une playlist « Nom · date »). Vos mix (`onEdit`, `onDelete`) : modifier
/// les ingrédients, supprimer. À présenter avec `.sheet` ; chaque action referme la feuille.
///
/// ```swift
/// .sheet(isPresented: $menu) {
///     MixMenuSheet(title: route.title, tag: nil, tracks: tracks,
///                  onRedraw: { round += 1; nav.show("Nouveau tirage") },
///                  onEdit: route.playlist.map { id in { nav.open(.mixEditor(id: id)) } },
///                  onDelete: route.playlist.map { id in { try await repository.deletePlaylist(id); nav.back() } })
/// }
/// ```
struct MixMenuSheet: View {
    var title: String
    var tag: String?
    var tracks: [Track]
    var onRedraw: () async -> Void
    var onEdit: (() -> Void)?
    var onDelete: (() async throws -> Void)?

    @Environment(Repository.self) private var repository
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    @State private var busy = false

    init(
        title: String, tag: String?, tracks: [Track], onRedraw: @escaping () async -> Void,
        onEdit: (() -> Void)? = nil, onDelete: (() async throws -> Void)? = nil
    ) {
        self.title = title
        self.tag = tag
        self.tracks = tracks
        self.onRedraw = onRedraw
        self.onEdit = onEdit
        self.onDelete = onDelete
    }

    var body: some View {
        CollectionMenuSheet(
            title: title, subtitle: subtitle, tracks: tracks, nextToast: String(localized: "Le mix sera lu ensuite"),
            queue: !tracks.isEmpty, playRow: true
        ) {
            Mosaic(tracks.compactMap(\.thumbnailPath), seed: title, shape: .rounded(8), fallback: .icon("shuffle"))
        } content: {
            Grouped {
                MenuRow(String(localized: "Nouveau tirage", comment: "Action : tirer à nouveau les titres du mix"), icon: "arrow.clockwise") {
                    run {
                        await onRedraw()
                        dismiss()
                    }
                }
                if !tracks.isEmpty {
                    Separator(start: 52)
                    MenuRow(String(localized: "Garder en playlist", comment: "Action : enregistrer le tirage actuel du mix dans une nouvelle playlist"), icon: Glyphs.addToPlaylist) { keep() }
                }
            }
            // Vos mix : modifier les ingrédients, supprimer
            if onEdit != nil || onDelete != nil {
                Grouped {
                    if let onEdit {
                        MenuRow(String(localized: "Modifier le mix"), icon: "slider.horizontal.3") {
                            dismiss()
                            onEdit()
                        }
                    }
                    if onEdit != nil && onDelete != nil { Separator(start: 52) }
                    if onDelete != nil {
                        MenuRow(String(localized: "Supprimer le mix"), icon: "trash", tint: rm.danger) { confirmDelete = true }
                    }
                }
            }
        }
        .disabled(busy)
        .alert("Supprimer « \(title) » ?", isPresented: $confirmDelete) {
            Button("Supprimer", role: .destructive) { delete() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Le mix et ses ingrédients seront supprimés. Les playlists gardées depuis ce mix restent.")
        }
    }

    /// « Mix du jour · 50 titres · 3 h 12 min »
    private var subtitle: String {
        var parts: [String] = []
        if let tag, !tag.isEmpty { parts.append(tag.lowercased().capitalizedFirst) }
        if !tracks.isEmpty { parts.append(mixPreview(tracks).meta) }
        return parts.joined(separator: " · ")
    }

    /// Une action à la fois : la feuille ne répond plus pendant qu'elle tourne.
    private func run(_ block: @escaping () async -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            await block()
            busy = false
        }
    }

    private func keep() {
        let name = "\(title) · \(mixKeptDay(Date()))"
        let tracks = tracks
        run {
            do {
                // Sans identifiant dans la réponse, la playlist existe quand même : on la retrouve par son nom
                let created = try await repository.createPlaylist(name: name)
                let found = created == nil ? try await repository.playlists().last { $0.name == name }?.id : nil
                guard let id = created ?? found else { throw ApiError.invalid(String(localized: "Playlist non créée")) }
                try await repository.addToPlaylist(id, tracks: tracks)
                dismiss()
                nav.show(String(localized: "\(tracks.count) titres gardés dans « \(name) »", comment: "Message : %lld titres du mix enregistrés dans la playlist %@"))
            } catch {
                dismiss()
                if !error.isCancellation { nav.show(error.readable) }
            }
        }
    }

    private func delete() {
        guard let onDelete else { return }
        run {
            do {
                try await onDelete()
            } catch {
                if !error.isCancellation { nav.show(error.readable) }
            }
            dismiss()
        }
    }
}

/// Le jour d'un tirage gardé en playlist : « 5 déc. 2026 » en français, comme Android ; ailleurs,
/// l'ordre et les abréviations de la langue de l'appareil (« Dec 5, 2026 »).
nonisolated func mixKeptDay(_ date: Date, locale: Locale = .autoupdatingCurrent) -> String {
    let f = DateFormatter()
    f.locale = locale
    f.setLocalizedDateFormatFromTemplate("dMMMyyyy")
    return f.string(from: date)
}

private extension String {
    /// « Mix du jour » depuis « MIX DU JOUR » : la première lettre en capitale.
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
