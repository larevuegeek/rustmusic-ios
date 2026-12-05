import SwiftUI

// MARK: - Morceaux paginés

/// Tous les morceaux de la bibliothèque, page par page, dans un tri du serveur. `reset` repart de
/// la première page (autre tri, autre bibliothèque, « tirer pour actualiser ») : une page encore
/// en route pour l'ancien tri est ignorée à son arrivée.
@Observable
final class SongsPager {
    private(set) var tracks: [Track] = []
    /// Les mêmes, numérotés pour la liste : complétés page par page, jamais recalculés en entier.
    private(set) var rows: [LibraryIndexedTrack] = []
    /// -1 tant que la première page n'est pas arrivée.
    private(set) var total = -1
    private(set) var loading = false
    private(set) var error: String?
    /// Change à chaque `reset` : de quoi relancer le premier chargement.
    private(set) var generation = 0

    @ObservationIgnored private(set) var sortBy: String
    @ObservationIgnored private(set) var sortDir: String
    @ObservationIgnored private var job: Task<Void, Never>?

    init(sortBy: String = "title", sortDir: String = "asc") {
        self.sortBy = sortBy
        self.sortDir = sortDir
    }

    func reset(sortBy: String, sortDir: String) {
        job?.cancel()
        job = nil
        self.sortBy = sortBy
        self.sortDir = sortDir
        generation += 1
        tracks = []
        rows = []
        total = -1
        loading = false
        error = nil
    }

    /// La page suivante, s'il en reste et qu'aucune n'est déjà en route. Après un échec
    /// (« Réessayer »), l'erreur s'efface : la liste montre l'attente, pas l'ancien message.
    func loadMore(_ repository: Repository) {
        if loading || (total >= 0 && tracks.count >= total) { return }
        loading = true
        error = nil
        let round = generation
        let offset = tracks.count
        let sortBy = sortBy, sortDir = sortDir
        job = Task { [weak self] in
            do {
                let page = try await repository.tracksPage(offset: offset, sortBy: sortBy, sortDir: sortDir)
                guard let self, round == self.generation else { return }
                self.rows += LibraryIndexedTrack.of(page.tracks, prefix: "s", from: self.tracks.count)
                self.tracks += page.tracks
                self.total = Int(page.total)
                self.error = nil
            } catch {
                guard let self, round == self.generation else { return }
                if !error.isCancellation { self.error = error.readable }
            }
            if let self, round == self.generation { self.loading = false }
        }
    }

    /// Tous les morceaux, dans l'ordre de la liste : les pages déjà là, puis le reste par grandes
    /// pages (le serveur en donne 1000 au plus), jusqu'à `cap` pour garder une file raisonnable.
    func all(_ repository: Repository, cap: Int = 5000) async throws -> [Track] {
        var all = tracks
        var known = total
        let sortBy = sortBy, sortDir = sortDir
        while all.count < cap && (known < 0 || all.count < known) {
            let page = try await repository.tracksPage(offset: all.count, limit: min(1000, cap - all.count), sortBy: sortBy, sortDir: sortDir)
            if page.tracks.isEmpty { break }
            all += page.tracks
            known = Int(page.total)
        }
        return all
    }
}

// MARK: - Lecture

/// Lire tous les morceaux (pas seulement les pages chargées), à partir de `start`.
func playAllSongs(_ pager: SongsPager, start: Int = 0, repository: Repository, player: Player, nav: Navigator) {
    Task {
        do {
            let all = try await pager.all(repository)
            if !all.isEmpty { player.play(all, startIndex: min(max(start, 0), all.count - 1)) }
        } catch {
            if !error.isCancellation { nav.show(error.readable) }
        }
    }
}

/// Tout au hasard : le mix « hasard » (toute la bibliothèque), mélangé.
func shuffleAllSongs(repository: Repository, player: Player, nav: Navigator) {
    Task {
        do {
            player.play(try await repository.mix(kind: "hasard"), shuffle: true)
        } catch {
            if !error.isCancellation { nav.show(error.readable) }
        }
    }
}

// MARK: - Liste

/// Les morceaux chargés ; les suivants arrivent à l'approche de la fin de la liste.
struct SongItems: View {
    var pager: SongsPager
    var details = false
    var onPlay: (Int) -> Void

    @Environment(Repository.self) private var repository

    var body: some View {
        let count = pager.rows.count
        ForEach(pager.rows) { t in
            TrackRow(t.track, divider: !details, details: details) { onPlay(t.index) }
                .onAppear { if t.index >= count - 20 { pager.loadMore(repository) } }
        }
        if let error = pager.error {
            ErrorState(error) { pager.loadMore(repository) }
        } else if pager.loading {
            CenteredProgress()
        } else if pager.total == 0 {
            EmptyState(String(localized: "Aucun morceau"), message: String(localized: "Cette bibliothèque est vide."), icon: "music.note")
        }
    }
}
