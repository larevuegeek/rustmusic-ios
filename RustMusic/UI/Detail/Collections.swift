import SwiftUI

// Les listes de titres qui ne sont pas des playlists : les titres aimés et les mix.

struct LikedScreen: View {
    @Environment(Repository.self) private var repository
    @Environment(\.palette) private var rm
    @State private var loader = Loader<[Track]>()

    var body: some View {
        // Un morceau retiré des favoris disparaît de la liste
        let state: LoadState<[Track]> = switch loader.state {
        case .loaded(let list, let refreshing): .loaded(list.filter { repository.liked.contains($0.path) }, refreshing: refreshing)
        case let other: other
        }
        let accent = rm.accent
        TrackCollection(
            title: String(localized: "Titres aimés"), state: state, onRetry: { loader.reload() },
            kind: String(localized: "Collection", comment: "Surtitre de la page des titres aimés"), color: accent,
            emptyTitle: String(localized: "Aucun titre aimé"), emptyMessage: String(localized: "Touchez le cœur d'un titre pour le retrouver ici."),
            emptyIcon: Glyphs.liked, orderLabel: String(localized: "Date d'ajout", comment: "Tri des titres aimés : l'ordre où ils ont été aimés")
        ) { _ in
            ZStack {
                LinearGradient(colors: [accent.lerp(.white, 0.08), accent.lerp(.black, 0.45)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: Glyphs.liked)
                    .font(.system(size: 80, weight: .medium))
                    .foregroundStyle(.white)
                LinearGradient(colors: [.white.opacity(0.10), .clear, .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .accessibilityHidden(true)
        }
        .load(loader, library: false) { try await repository.likedTracks() }
    }
}

struct MixScreen: View {
    var route: MixRoute

    @Environment(Repository.self) private var repository
    @Environment(Navigator.self) private var nav
    @State private var loader = Loader<[Track]>()
    /// Chaque nouveau tirage relit le mix sans passer par le cache.
    @State private var round = 0
    @State private var menu = false

    private var kindLabel: String {
        switch route.kind {
        case "genre": String(localized: "Mix · genre", comment: "Surtitre d'un mix : le mix d'un genre musical")
        case "decennie": String(localized: "Mix · décennie", comment: "Surtitre d'un mix : le mix d'une décennie")
        case "perso": String(localized: "Votre mix", comment: "Surtitre d'un mix créé par l'utilisateur")
        default: String(localized: "mix.one", defaultValue: "Mix", comment: "Nature d'une playlist, au singulier : un mix (sélection automatique de titres)")
        }
    }

    private var description: String {
        let text: String?
        if route.kind == "genre" {
            // « 160 titres · 7 artistes » ferait doublon avec le compte du tirage
            text = route.artists.map { String(localized: "Tiré parmi \($0) artistes, renouvelé chaque jour") }
        } else {
            text = route.subtitle
        }
        guard let text, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return String(localized: "Renouvelé chaque jour") }
        return text
    }

    var body: some View {
        let color = Color.hsv(route.hue, 0.55, 0.6)
        let fresh = round > 0
        let route = route
        TrackCollection(
            title: route.title, state: loader.state, onRetry: { loader.reload() }, kind: kindLabel, description: description,
            color: color, emptyTitle: String(localized: "Mix vide"), emptyMessage: String(localized: "Pas assez de titres pour ce mix."),
            emptyIcon: Glyphs.shuffle, orderLabel: String(localized: "Ordre du mix", comment: "Tri des titres : l'ordre du mix")
        ) { list in
            ListArt(tracks: list, color: color, icon: Glyphs.shuffle, seed: route.title)
        }
        .detailTopActions(moreLabel: String(localized: "Actions du mix")) { menu = true }
        .load(
            loader,
            id: "mix:\(route.kind):\(route.genre ?? "-"):\(route.decade.map(String.init) ?? "-"):\(route.playlist.map(String.init) ?? "-"):\(round)",
            // Vos mix : relus après une modification de leurs ingrédients
            version: route.playlist != nil ? repository.playlistsVersion : 0
        ) {
            try await repository.mix(kind: route.kind, genre: route.genre, decade: route.decade, fresh: fresh, playlist: route.playlist)
        }
        .sheet(isPresented: $menu) {
            MixMenuSheet(
                title: route.title, tag: nil, tracks: loader.value ?? [],
                onRedraw: {
                    round += 1
                    nav.show(String(localized: "Nouveau tirage", comment: "Un mix vient d'être tiré à nouveau"))
                },
                onEdit: route.playlist.map { id in { nav.open(.mixEditor(id: id)) } },
                onDelete: route.playlist.map { id in
                    {
                        try await repository.deletePlaylist(id)
                        nav.show(String(localized: "Mix supprimé"))
                        nav.back()
                    }
                }
            )
        }
    }
}
