import SwiftUI

/// Un mix à ouvrir : du jour, d'un genre, d'une décennie, ou un de vos mix (`playlist`).
struct MixRoute: Hashable {
    var kind: String
    var title: String
    var subtitle: String
    var genre: String? = nil
    /// Teinte de la carte (0…360).
    var hue: Double = 150
    var decade: Int? = nil
    var playlist: Int64? = nil
    /// Le nombre d'artistes d'un mix de genre (la page le dit sans relire le sous-titre).
    var artists: Int64? = nil
}

/// Les écrans qu'on peut ouvrir dans la pile d'un onglet.
enum Route: Hashable {
    case album(library: Int64, id: String)
    case artist(library: Int64, id: String)
    case playlist(id: Int64)
    case liked
    /// Créer (sans `id`) ou modifier un de vos mix.
    case mixEditor(id: Int64?)
    case mix(MixRoute)
    case genre(name: String)
    case albums
    case playlists
    /// Une section de la bibliothèque (Albums, Artists, Songs, Playlists, Genres, Folders).
    case section(String)
    case settings
    /// Réglages : choix et ordre des onglets du bas.
    case tabsSettings
}

/// Les onglets possibles de la barre du bas : nom, icône, page de départ et description (réglages).
/// `rawValue` est l'identifiant stable (gardé dans `Session.bottomTabs`, nom de section) : jamais
/// traduit ; `label` et `detail` sont les textes affichés, traduits.
enum AppTab: String, CaseIterable, Identifiable, Hashable {
    case home = "Home", mixes = "Mixes", library = "Library", search = "Search"
    case albums = "Albums", artists = "Artists", songs = "Songs", playlists = "Playlists", genres = "Genres", folders = "Folders"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .home: String(localized: "Écouter", comment: "Onglet de l'accueil (reprise, raccourcis, nouveautés)")
        case .mixes: String(localized: "Mix", comment: "Onglet des mix (sélections automatiques de titres)")
        case .library: String(localized: "Bibliothèque")
        case .search: String(localized: "Rechercher", comment: "Onglet de recherche")
        case .albums: String(localized: "Albums")
        case .artists: String(localized: "Artistes")
        case .songs: String(localized: "Morceaux")
        case .playlists: String(localized: "Playlists")
        case .genres: String(localized: "Genres")
        case .folders: String(localized: "Dossiers")
        }
    }

    var icon: String {
        switch self {
        case .home: "house.fill"
        case .mixes: "opticaldisc.fill"
        case .library: "music.note.square.stack.fill"
        case .search: "magnifyingglass"
        case .albums: "square.grid.2x2.fill"
        case .artists: "music.microphone"
        case .songs: "music.note"
        case .playlists: "music.note.list"
        case .genres: "guitars.fill"
        case .folders: "folder.fill"
        }
    }

    var detail: String {
        switch self {
        case .home: String(localized: "Reprise, raccourcis, nouveautés")
        case .mixes: String(localized: "Mix du jour, genres, décennies")
        case .library: String(localized: "Toutes les sections")
        case .search: String(localized: "Titres, albums, artistes")
        case .playlists: String(localized: "Avec les titres aimés")
        case .folders: String(localized: "Navigation dans les dossiers")
        default: String(localized: "Section de la bibliothèque")
        }
    }

    /// La section de bibliothèque que l'onglet ouvre, s'il en est une.
    var section: String? {
        switch self {
        case .albums, .artists, .songs, .playlists, .genres, .folders: rawValue
        default: nil
        }
    }

    static let defaults: [AppTab] = [.home, .mixes, .library, .search]
    static let max = 5

    /// Les onglets choisis, Écouter toujours en premier ; sinon ceux par défaut.
    static func from(_ names: [String]) -> [AppTab] {
        var seen = Set<AppTab>()
        let picked = names.compactMap { AppTab(rawValue: $0) }
            .filter { $0 != .home && seen.insert($0).inserted }
            .prefix(max - 1)
        return picked.isEmpty ? defaults : [.home] + picked
    }
}

/// Ce qu'un écran peut demander à la coquille de l'application.
/// `@Environment(Navigator.self) private var nav` puis `nav.open(.album(...))`.
@Observable
final class Navigator {
    /// La pile de chaque onglet.
    var paths: [AppTab: NavigationPath] = [:]
    var tab: AppTab = .home
    /// Le lecteur plein écran est ouvert.
    var playerOpen = false
    /// Le morceau dont le menu est ouvert (feuille du bas).
    var menuTrack: Track?
    @ObservationIgnored var menuRemove: (() -> Void)?
    /// Un message bref en bas de l'écran.
    var toast: Toast?

    func path(for tab: AppTab) -> Binding<NavigationPath> {
        Binding(get: { self.paths[tab] ?? NavigationPath() }, set: { self.paths[tab] = $0 })
    }

    /// Ouvre un écran dans la pile de l'onglet en cours (et referme le lecteur plein écran).
    func open(_ route: Route) {
        playerOpen = false
        var p = paths[tab] ?? NavigationPath()
        p.append(route)
        paths[tab] = p
    }

    func back() {
        guard var p = paths[tab], !p.isEmpty else { return }
        p.removeLast()
        paths[tab] = p
    }

    /// Toucher l'onglet ouvert ramène à sa page de départ.
    func popToRoot(_ tab: AppTab) { paths[tab] = NavigationPath() }

    /// Le menu d'un morceau ; `onRemoved` : il propose aussi « Retirer » (d'une playlist).
    func trackMenu(_ track: Track, onRemoved: (() -> Void)? = nil) {
        menuRemove = onRemoved
        menuTrack = track
    }

    func show(_ message: String) { toast = Toast(message: message) }
}
