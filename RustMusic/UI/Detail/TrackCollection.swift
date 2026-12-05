import SwiftUI

/// Des clés stables et uniques pour les lignes d'une liste de titres : l'id, suivi de son rang
/// d'apparition (« id#1 », puis « id#2 » quand un même titre revient dans une file ou une
/// playlist). Retirer un titre ne change pas la clé des suivants, contrairement à leur position :
/// SwiftUI anime le retrait au lieu de recréer toutes les lignes d'après.
nonisolated func occurrenceKeys(_ ids: [String]) -> [String] {
    var seen: [String: Int] = [:]
    return ids.map { id in
        let n = seen[id, default: 0] + 1
        seen[id] = n
        return "\(id)#\(n)"
    }
}

/// Les tris d'une liste de titres ; le premier garde l'ordre de la liste.
enum TrackSort: CaseIterable {
    case order, title, artist, album, duration

    func label(order: String) -> String {
        switch self {
        case .order: order
        case .title: String(localized: "Titre", comment: "Tri des titres : par titre")
        case .artist: String(localized: "Artiste", comment: "Tri des titres : par artiste")
        case .album: String(localized: "Album", comment: "Tri des titres : par album")
        case .duration: String(localized: "Durée", comment: "Tri des titres : par durée")
        }
    }
}

nonisolated extension Array {
    /// Les éléments dans l'ordre `sort`, chacun lu comme le titre `track`. `title` : la clé du
    /// tri par titre (en minuscules par défaut). Les clés sont calculées une fois par élément,
    /// pas à chaque comparaison.
    func sortedFor(_ sort: TrackSort, title: (Track) -> String = { $0.title.lowercased() }, track: (Element) -> Track) -> [Element] {
        switch sort {
        case .order:
            return self
        case .title:
            return sortedByKey { title(track($0)) }
        case .artist:
            return sortedByKey(by: { ($0.0, $0.1, $0.2) < ($1.0, $1.1, $1.2) }) { e in
                let t = track(e)
                return (t.artist?.lowercased() ?? "", t.album?.lowercased() ?? "", t.trackNumber ?? 0)
            }
        case .album:
            return sortedByKey(by: { ($0.0, $0.1, $0.2) < ($1.0, $1.1, $1.2) }) { e in
                let t = track(e)
                return (t.album?.lowercased() ?? "", t.discNumber, t.trackNumber ?? 0)
            }
        case .duration:
            return sortedByKey(by: >) { track($0).duration ?? 0 }
        }
    }
}

/// Page d'une liste de titres (playlist, titres aimés, mix) : la pochette devant son disque sur
/// le fond flouté, titre, lecture, tri et titres. `onRemove` reçoit le titre et sa position
/// d'origine. Les boutons de la barre du haut se posent avec `.detailTopActions` sur la vue.
struct TrackCollection<Art: View>: View {
    var title: String
    var state: LoadState<[Track]>
    var onRetry: () -> Void
    var kind: String?
    var description: String?
    var color: Color
    var emptyTitle = String(localized: "Aucun titre")
    var emptyMessage = String(localized: "Cette liste est vide pour l'instant.")
    var emptyIcon = "music.note"
    var orderLabel = String(localized: "Ordre de la playlist", comment: "Tri des titres : l'ordre de la playlist")
    var onRemove: ((Track, Int) -> Void)?
    var art: ([Track]) -> Art

    @State private var sort = TrackSort.order

    init(
        title: String, state: LoadState<[Track]>, onRetry: @escaping () -> Void, kind: String?, description: String? = nil,
        color: Color, emptyTitle: String = String(localized: "Aucun titre"),
        emptyMessage: String = String(localized: "Cette liste est vide pour l'instant."), emptyIcon: String = "music.note",
        orderLabel: String = String(localized: "Ordre de la playlist", comment: "Tri des titres : l'ordre de la playlist"),
        onRemove: ((Track, Int) -> Void)? = nil,
        @ViewBuilder art: @escaping ([Track]) -> Art
    ) {
        self.title = title
        self.state = state
        self.onRetry = onRetry
        self.kind = kind
        self.description = description
        self.color = color
        self.emptyTitle = emptyTitle
        self.emptyMessage = emptyMessage
        self.emptyIcon = emptyIcon
        self.orderLabel = orderLabel
        self.onRemove = onRemove
        self.art = art
    }

    var body: some View {
        DetailScaffold(title, overImage: true, collapseAfter: 330, wideCollapseAfter: 120) {
            TrackCollectionContent(collection: self, sort: $sort)
        }
    }
}

/// Le contenu, sous le scaffold : il lit la largeur de l'écran (affiche ou en-tête centré).
private struct TrackCollectionContent<Art: View>: View {
    var collection: TrackCollection<Art>
    @Binding var sort: TrackSort

    @Environment(Player.self) private var player
    @Environment(\.palette) private var rm
    @Environment(\.isWide) private var wide
    @Environment(\.contentWidth) private var width

    private struct Entry: Identifiable {
        var id: String
        var origin: Int
        var track: Track
    }

    var body: some View {
        let c = collection
        let tracks = c.state.value ?? []
        header(tracks)
        switch c.state {
        case .loading:
            CenteredProgress()
        case .failed(let message):
            ErrorState(message, onRetry: c.onRetry)
        case .loaded(let list, _):
            if list.isEmpty {
                CollectionEmpty(title: c.emptyTitle, message: c.emptyMessage, icon: c.emptyIcon, color: c.color)
            } else {
                tracksList(list)
            }
        }
    }

    @ViewBuilder
    private func header(_ tracks: [Track]) -> some View {
        let c = collection
        let sleeve = { (size: CGFloat) in
            VinylSleeve(tracks: tracks, size: size) {
                Rectangle().fill(vinylLabel(c.color))
            } art: {
                c.art(tracks)
            }
        }
        if wide {
            PosterHeader(kicker: c.kind, title: c.title, artTrail: 272 * 0.34) {
                backdrop(tracks)
            } art: {
                sleeve(272)
            } details: {
                if let d = c.description, !d.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(d)
                        .rmStyle(.bodyLarge)
                        .foregroundStyle(rm.soft)
                        .lineLimit(3)
                        .padding(.top, 12)
                }
                if !tracks.isEmpty {
                    Text(tracksMeta(tracks))
                        .rmStyle(.bodyMedium)
                        .foregroundStyle(rm.secondary)
                        .padding(.top, c.description?.isEmpty == false ? 6 : 12)
                    PosterButtons { player.play(tracks) } onShuffle: { player.play(tracks, shuffle: true) }
                }
            }
        } else {
            DetailHero(
                kicker: c.kind, title: c.title, titleSize: 32, longTitleSize: 26, longAfter: 26, titleLines: 3
            ) {
                backdrop(tracks)
            } art: {
                sleeve(220)
            } details: {
                if let d = c.description, !d.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(d)
                        .rmStyle(.bodyMedium)
                        .foregroundStyle(rm.soft)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .padding(.top, 8)
                }
                if !tracks.isEmpty {
                    Text(tracksMeta(tracks))
                        .rmStyle(.bodySmall)
                        .foregroundStyle(rm.secondary)
                        .padding(.top, 8)
                }
            }
        }
    }

    /// La pochette du premier titre floutée, sinon une lueur de la couleur de la liste.
    @ViewBuilder
    private func backdrop(_ tracks: [Track]) -> some View {
        if let cover = tracks.lazy.compactMap(\.thumbnailPath).first {
            BlurredBackdrop(cover, seed: collection.title)
        } else {
            TintBackdrop(color: collection.color)
        }
    }

    @ViewBuilder
    private func tracksList(_ list: [Track]) -> some View {
        let c = collection
        let sorts = TrackSort.allCases
        // Chacun garde sa position d'origine (pour le retirer de la playlist)
        let shown = zip(list.indices, occurrenceKeys(list.map(\.id)))
            .map { Entry(id: $1, origin: $0, track: list[$0]) }
            .sortedFor(sort) { $0.track }
        let queue = shown.map(\.track)
        if !wide {
            PlayShuffleButtons { player.play(list) } onShuffle: { player.play(list, shuffle: true) }
        }
        ListToolbar(
            count: String(localized: "\(list.count) titres"), sortLabel: sort.label(order: c.orderLabel),
            sorts: sorts.map { $0.label(order: c.orderLabel) }, onSort: { sort = sorts[$0] }
        )
        .padding(.top, wide ? 8 : 6)
        let row = { (i: Int, divider: Bool) in
            let e = shown[i]
            return TrackRow(e.track, divider: divider, onRemove: c.onRemove.map { remove in { remove(e.track, e.origin) } }) {
                player.play(queue, startIndex: i)
            }
        }
        // Grand écran : sur deux colonnes, comme dans un livret, tant que la liste reste courte
        if useBooklet(shown.count, width: width) {
            Booklet(count: shown.count, key: { shown[$0].id }) { i, last in row(i, !last) }
        } else {
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, _ in
                row(i, i < shown.count - 1)
            }
        }
    }
}

/// Liste vide : un rond teinté de la couleur de la liste, son icône et deux lignes. Plus discret
/// que l'`EmptyState` des onglets, il se pose sous un en-tête.
struct CollectionEmpty: View {
    var title: String
    var message: String
    var icon: String
    var color: Color
    @Environment(\.palette) private var rm

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(color.lerp(.white, 0.3))
                .frame(width: 64, height: 64)
                .background(color.opacity(0.18), in: Circle())
            Text(title)
                .rmStyle(.titleMedium)
                .multilineTextAlignment(.center)
                .padding(.top, 14)
            Text(message)
                .rmStyle(.bodyMedium)
                .foregroundStyle(rm.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
        .padding(.vertical, 36)
    }
}

/// La pochette d'une liste : mosaïque des pochettes de ses titres, ou la couleur et l'icône.
/// Remplit son cadre (sans coins : c'est l'appelant qui découpe).
struct ListArt: View {
    var tracks: [Track]
    var color: Color
    var icon: String
    var seed: String

    var body: some View {
        var seen = Set<String>()
        let covers = Array(tracks.lazy.compactMap(\.thumbnailPath).filter { seen.insert($0).inserted }.prefix(4))
        ZStack {
            if !covers.isEmpty {
                Mosaic(covers, seed: seed, shape: .square)
            } else {
                LinearGradient(colors: [color.lerp(.black, 0.1), color.lerp(.black, 0.6)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay {
                        GeometryReader { geo in
                            Image(systemName: icon)
                                .font(.system(size: min(geo.size.width * 0.38, 84), weight: .medium))
                                .foregroundStyle(.white.opacity(0.92))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
            }
            // Reflet de carton glacé, comme les pochettes de l'accueil
            LinearGradient(colors: [.white.opacity(0.10), .clear, .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .accessibilityHidden(true)
    }
}
