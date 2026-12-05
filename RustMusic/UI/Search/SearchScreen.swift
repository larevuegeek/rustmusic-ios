import SwiftUI

private enum SearchFilter: CaseIterable {
    case all, tracks, albums, artists

    var label: String {
        switch self {
        case .all: String(localized: "Tout", comment: "Filtre de recherche : tous les types de résultats")
        case .tracks: String(localized: "Morceaux")
        case .albums: String(localized: "Albums")
        case .artists: String(localized: "Artistes")
        }
    }

    var type: String? {
        switch self {
        case .all: nil
        case .tracks: "track"
        case .albums: "album"
        case .artists: "artist"
        }
    }
}

/// Les résultats d'une recherche, avec la saisie qui les a donnés.
private struct SearchFound {
    var query: String
    var results: [SearchResult]
    /// Les morceaux trouvés, en fiches complètes : mêmes lignes que la Bibliothèque (qualité, année).
    var trackOf: [String: Track]
}

/// L'échec d'une recherche, pour la saisie qui l'a lancée.
private struct SearchFailure {
    var query: String
    var message: String
}

/// L'onglet Rechercher (rôle `.search` de la barre d'onglets) : le champ de recherche natif ;
/// sans recherche, les recherches récentes puis les genres à parcourir ; sinon le meilleur résultat, puis artistes, albums et
/// morceaux, ou un seul type avec les onglets de filtre.
struct SearchScreen: View {
    @Environment(Repository.self) private var repository
    @Environment(Player.self) private var player
    @Environment(Navigator.self) private var nav
    @Environment(SessionStore.self) private var store

    @State private var filter = SearchFilter.all
    /// Les derniers résultats : ceux d'une saisie précédente restent affichés pendant que la
    /// nouvelle est cherchée.
    @State private var found: SearchFound?
    @State private var failure: SearchFailure?
    @State private var genres = Loader<[Genre]>()
    @State private var history = SearchHistory()

    @State private var query = ""
    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        RootScaffold(String(localized: "Rechercher")) {
            if found != nil && trimmed.count >= 2 {
                let all = SearchFilter.allCases
                TextTabs(all.map(\.label), selected: all.firstIndex(of: filter) ?? 0) { filter = all[$0] }
                    .padding(.top, 4)
                    .padding(.bottom, 2)
            }
            content
        }
        .searchable(text: $query, prompt: "Artistes, albums, morceaux…")
        // Une saisie validée au clavier entre dans l'historique
        .onSubmit(of: .search) {
            if trimmed.count >= 2 { remember(.query(trimmed)) }
        }
        .load(genres) { Array(try await repository.genres().sortedByKey(by: >) { $0.totalTracks }.prefix(24)) }
        .task(id: trimmed) { await search(trimmed) }
    }

    @ViewBuilder
    private var content: some View {
        // Lus une fois : l'état peut changer pendant la construction
        let q = trimmed
        let found = found
        let shown = found?.results.filter { filter.type == nil || $0.type == filter.type } ?? []
        if q.count < 2 {
            let recent = history.entries(profil: profil)
            if !recent.isEmpty {
                SectionHeader(String(localized: "Recherches récentes"), action: String(localized: "Effacer", comment: "Vider l'historique des recherches")) {
                    withAnimation(.snappy) { history.clear(profil: profil) }
                }
                ForEach(recent.prefix(8)) { entry in
                    SearchHistoryRow(entry: entry) {
                        pick(entry)
                    } onRemove: {
                        withAnimation(.snappy) { history.remove(entry, profil: profil) }
                    }
                }
            }
            SectionHeader(String(localized: "Parcourir par genre"))
            LoadView(genres) { list in
                GenreGrid(list) { nav.open(.genre(name: $0.name)) }
            }
        } else if let failure, failure.query == q {
            EmptyState(String(localized: "Recherche impossible"), message: failure.message, icon: "exclamationmark.magnifyingglass")
        } else if let found, !shown.isEmpty {
            if filter == .all {
                let top = searchTopResult(shown, query: found.query)
                SearchTopResult(result: top) { open(top, trackOf: found.trackOf) } onPlay: { remember(.result(top)); play(top, trackOf: found.trackOf) }
                ForEach([("artist", SearchFilter.artists), ("album", .albums), ("track", .tracks)], id: \.0) { type, kind in
                    let group = shown.filter { $0.type == type && $0 != top }
                    if !group.isEmpty {
                        SectionHeader(kind.label)
                        SearchResultItems(list: group, trackOf: found.trackOf, onPlayed: { remember(.result($0)) }) { open($0, trackOf: found.trackOf) }
                    }
                }
            } else {
                Color.clear.frame(height: 6)
                SearchResultItems(list: shown, trackOf: found.trackOf, onPlayed: { remember(.result($0)) }) { open($0, trackOf: found.trackOf) }
            }
        } else if let found, found.query == q {
            // « Aucun résultat » seulement pour la saisie affichée, pas pendant qu'on la cherche
            EmptyState(String(localized: "Aucun résultat"), message: String(localized: "Rien ne correspond à « \(q) ».", comment: "%@ : la recherche saisie"), icon: "magnifyingglass")
        } else {
            CenteredProgress()
        }
    }

    // MARK: Recherche

    /// Une frappe relance la tâche (`task(id:)`) et annule la recherche en cours : l'annulation
    /// n'est jamais montrée comme une erreur ni suivie d'une écriture. De retour sur l'onglet (la
    /// tâche repart à l'apparition), une saisie déjà cherchée n'est pas redemandée.
    private func search(_ q: String) async {
        if q.count < 2 {
            found = nil
            failure = nil
            return
        }
        if found?.query == q { return }
        try? await Task.sleep(for: .milliseconds(280))
        if Task.isCancelled { return }
        do {
            let r = try await repository.search(q)
            let kept = searchWithArtistArt(r.filter { ["track", "album", "artist"].contains($0.type) })
            let paths = kept.filter { $0.type == "track" }.compactMap(\.path)
            let tracks = (try? await repository.tracksByPaths(paths)) ?? []
            // Par sûreté : une réponse d'une ancienne saisie n'écrase jamais la nouvelle
            guard !Task.isCancelled, trimmed == q else { return }
            found = SearchFound(query: q, results: kept, trackOf: Dictionary(tracks.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a }))
            failure = nil
        } catch {
            guard !Task.isCancelled, !error.isCancellation, trimmed == q else { return }
            failure = SearchFailure(query: q, message: error.readable)
        }
    }

    // MARK: Historique

    private var profil: Int64? { store.scope.profilId }

    private func remember(_ entry: SearchHistoryEntry) {
        history.add(entry, profil: profil)
    }

    /// Une recherche récente touchée : la saisie est reprise, le résultat rouvert (et remonte).
    private func pick(_ entry: SearchHistoryEntry) {
        if let r = entry.result {
            open(r, trackOf: [:])
        } else if let q = entry.query {
            query = q
            remember(entry)
        }
    }

    private func open(_ r: SearchResult, trackOf: [String: Track]) {
        remember(.result(r))
        let lib = r.libraryId
        switch r.type {
        case "album": if let lib { nav.open(.album(library: lib, id: r.id)) }
        case "artist": if let lib { nav.open(.artist(library: lib, id: r.id)) }
        case "track":
            if let path = r.path, let t = trackOf[path] {
                player.play([t])
                return
            }
            Task {
                do {
                    let t: Track?
                    if let lib { t = try await repository.track(library: lib, id: r.id) } else {
                        t = try await repository.tracksByPaths([r.path].compactMap { $0 }).first
                    }
                    if let t { player.play([t]) }
                } catch {
                    if !error.isCancellation { nav.show(error.readable) }
                }
            }
        default: break
        }
    }

    private func play(_ r: SearchResult, trackOf: [String: Track]) {
        guard r.type != "track", let lib = r.libraryId else { open(r, trackOf: trackOf); return }
        Task {
            do {
                let tracks = r.type == "album"
                    ? try await repository.album(library: lib, id: r.id).1
                    : try await repository.artistPage(library: lib, id: r.id).topTracks
                if !tracks.isEmpty { player.play(tracks) }
            } catch {
                if !error.isCancellation { nav.show(error.readable) }
            }
        }
    }
}

// MARK: - Logique (testée dans BrowseScreensTests)

/// Le meilleur résultat : correspondance exacte, puis début d'un mot du nom (artiste > album >
/// morceau), sinon l'ordre du serveur. `shown` n'est jamais vide.
nonisolated func searchTopResult(_ shown: [SearchResult], query q: String) -> SearchResult {
    let rank = ["artist": 0, "album": 1, "track": 2]
    if let exact = shown.first(where: { $0.title.caseInsensitiveCompare(q) == .orderedSame }) { return exact }
    let starts = shown.filter { r in
        r.title.split(separator: " ").contains { $0.range(of: q, options: [.caseInsensitive, .anchored]) != nil }
    }
    return starts.min { (rank[$0.type] ?? 3) < (rank[$1.type] ?? 3) } ?? shown[0]
}

/// Le serveur ne renvoie pas d'image pour un artiste sans portrait : on lui prête la pochette
/// d'un de ses albums ou morceaux présents dans les résultats.
nonisolated func searchWithArtistArt(_ results: [SearchResult]) -> [SearchResult] {
    results.map { r in
        guard r.type == "artist", r.thumbnailPath == nil else { return r }
        var r = r
        r.thumbnailPath = results.first { o in
            o.type != "artist" && o.thumbnailPath != nil && o.subtitle?.range(of: r.title, options: .caseInsensitive) != nil
        }?.thumbnailPath
        return r
    }
}

// MARK: - Vues

/// Le surtitre du meilleur résultat, avec son type : une phrase entière par type.
private func searchTopKicker(_ r: SearchResult) -> String {
    switch r.type {
    case "artist": String(localized: "MEILLEUR RÉSULTAT · ARTISTE", comment: "Surtitre en capitales du meilleur résultat de recherche, un artiste")
    case "album": String(localized: "MEILLEUR RÉSULTAT · ALBUM", comment: "Surtitre en capitales du meilleur résultat de recherche, un album")
    default: String(localized: "MEILLEUR RÉSULTAT · MORCEAU", comment: "Surtitre en capitales du meilleur résultat de recherche, un morceau")
    }
}

/// Les résultats d'un groupe : les morceaux avec les lignes de la Bibliothèque (toucher en lance
/// la lecture à partir de lui), albums et artistes en lignes simples.
private struct SearchResultItems: View {
    var list: [SearchResult]
    var trackOf: [String: Track]
    /// Un morceau lancé depuis sa ligne (pour l'historique).
    var onPlayed: (SearchResult) -> Void
    var onOpen: (SearchResult) -> Void
    @Environment(Player.self) private var player

    var body: some View {
        let playable = list.compactMap { $0.path.flatMap { trackOf[$0] } }
        ForEach(list, id: \.rowKey) { r in
            if r.type == "track", let track = r.path.flatMap({ trackOf[$0] }) {
                TrackRow(track, divider: false, details: true) {
                    onPlayed(r)
                    player.play(playable, startIndex: playable.firstIndex(of: track) ?? 0)
                }
            } else {
                SearchResultRow(result: r) { onOpen(r) }
            }
        }
    }
}

private extension SearchResult {
    var rowKey: String { "\(type)-\(id)" }
}

/// « Meilleur résultat » : la carte de « Reprendre l'écoute » (pochette floutée en fond, voile
/// sombre, liseré clair), le type en petit titre vert, et Écouter.
private struct SearchTopResult: View {
    var result: SearchResult
    var onOpen: () -> Void
    var onPlay: () -> Void

    var body: some View {
        let r = result
        BlurredCard(art: r.thumbnailPath, seed: r.title, actionLabel: String(localized: "Ouvrir"), action: onOpen) {
            VStack(alignment: .leading, spacing: 16) {
                BlurredCardHead(title: r.title, subtitle: r.subtitle.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }) {
                    Overline(searchTopKicker(r)).lineLimit(1)
                } art: {
                    if r.type == "artist" {
                        ArtistPortrait(r.thumbnailPath, name: r.title, rimTop: 0.26, shadow: 16)
                    } else {
                        Artwork(r.thumbnailPath, seed: r.title, shape: .rounded(14), fallback: .icon(Glyphs.album))
                            .coverShadow(radius: 16)
                    }
                }
                BlurredCardButton(String(localized: "Écouter", comment: "Bouton : lire le meilleur résultat de recherche"), action: onPlay)
            }
            .padding(16)
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 4)
    }
}

/// Album ou artiste trouvé : pochette (ou portrait rond à liseré), nom, sous-titre.
private struct SearchResultRow: View {
    var result: SearchResult
    var action: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        let r = result
        let artist = r.type == "artist"
        Button(action: action) {
            HStack(spacing: 14) {
                Group {
                    if artist {
                        ArtistPortrait(r.thumbnailPath, name: r.title)
                    } else {
                        Artwork(r.thumbnailPath, seed: r.title, shape: .rounded(8), fallback: .icon(Glyphs.album))
                    }
                }
                .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 1) {
                    Text(r.title)
                        .font(.rm(.text, size: 16, weight: .semibold, relativeTo: .body))
                        .foregroundStyle(rm.label)
                        .lineLimit(1)
                    if let sub = artist ? String(localized: "Artiste") : r.subtitle, !sub.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text(sub).rmStyle(.bodySmall).foregroundStyle(rm.secondary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }
}

/// Une recherche récente : le résultat ouvert (pochette ou portrait, nom, type) ou la saisie
/// (loupe), et une croix pour la retirer.
private struct SearchHistoryRow: View {
    var entry: SearchHistoryEntry
    var action: () -> Void
    var onRemove: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        HStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 14) {
                    art.frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.result?.title ?? entry.query ?? "")
                            .font(.rm(.text, size: 15, weight: .semibold, relativeTo: .body))
                            .foregroundStyle(rm.label)
                            .lineLimit(1)
                        if let sub = subtitle {
                            Text(sub).rmStyle(.bodySmall).foregroundStyle(rm.secondary).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, 20)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(rm.secondary.opacity(0.8))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .padding(.trailing, 8)
            .accessibilityLabel(String(localized: "Retirer de l'historique"))
        }
    }

    @ViewBuilder private var art: some View {
        if let r = entry.result {
            if r.type == "artist" {
                ArtistPortrait(r.thumbnailPath, name: r.title)
            } else {
                Artwork(r.thumbnailPath, seed: r.title, shape: .rounded(6), fallback: .icon(r.type == "album" ? Glyphs.album : "music.note"))
            }
        } else {
            Circle()
                .fill(rm.label.opacity(0.07))
                .overlay(Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .semibold)).foregroundStyle(rm.secondary))
        }
    }

    /// Le type du résultat, suivi de son sous-titre (l'artiste) quand il en a un.
    private var subtitle: String? {
        guard let r = entry.result else { return nil }
        let detail = r.subtitle.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        switch r.type {
        case "artist": return String(localized: "Artiste")
        case "album": return detail.map { String(localized: "Album · \($0)", comment: "Recherche récente : un album, puis son artiste") } ?? String(localized: "Album")
        default: return detail.map { String(localized: "Morceau · \($0)", comment: "Recherche récente : un morceau, puis son artiste") } ?? String(localized: "Morceau")
        }
    }
}
