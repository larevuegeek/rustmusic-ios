import CarPlay
import UIKit

/// Une liste CarPlay et son chargement : roue d'attente, erreur ou liste vide (en français),
/// pochettes chargées ensuite, ligne du morceau en cours marquée.
final class CarPlayPage {
    let node: CarPlayNode
    let template: CPListTemplate

    /// Ce que fait une ligne touchée (rendu à l'appelant, qui ouvre ou lit).
    private let onSelect: (CarPlayAction, @escaping () -> Void) -> Void
    private let library: CarPlayLibrary
    private let client: ApiClient
    /// Taille des pochettes à décoder, en pixels de l'écran de la voiture.
    private let artPixels: Int
    private let empty: (title: String, message: String?)

    private var loadTask: Task<Void, Never>?
    private var artTask: Task<Void, Never>?
    /// Les lignes de morceaux, pour marquer celui qui joue.
    private var trackItems: [(item: CPListItem, path: String)] = []
    private(set) var failed = false
    private var loaded = false
    private var started = false
    /// Un chargement en cours (la liste vient d'être créée, et s'affiche) : pas la peine d'en relancer un.
    private var inFlight = false

    init(title: String, node: CarPlayNode, library: CarPlayLibrary, client: ApiClient, artPixels: Int,
         onSelect: @escaping (CarPlayAction, @escaping () -> Void) -> Void) {
        self.node = node
        self.library = library
        self.client = client
        self.artPixels = artPixels
        self.onSelect = onSelect
        self.empty = Self.emptyTexts(node)
        template = CPListTemplate(title: title, sections: [])
        showLoading()
    }

    deinit {
        loadTask?.cancel()
        artTask?.cancel()
    }

    // MARK: Chargement

    /// Charge (ou recharge) la liste. `silent` : garder les lignes affichées jusqu'aux nouvelles.
    func load(silent: Bool = false) {
        started = true
        loadTask?.cancel()
        if !silent || !loaded || failed { showLoading() }
        inFlight = true
        loadTask = Task { [weak self, library, node] in
            do {
                let sections = try await library.children(node)
                guard !Task.isCancelled else { return }
                self?.inFlight = false
                self?.show(sections)
            } catch {
                // Remplacé par un autre chargement (ou la liste fermée) : c'est lui qui conclura.
                // Sinon, même une annulation venue d'ailleurs conclut : la liste ne doit pas
                // rester sur la roue, et un nouvel essai se fera en la rouvrant
                guard !Task.isCancelled else { return }
                self?.inFlight = false
                self?.showError(error.readable)
            }
        }
    }

    /// Le serveur est revenu, ou la liste réapparaît : rechargée sans repasser par la roue.
    func refresh() { load(silent: true) }

    /// La liste s'affiche (onglet choisi, retour d'une sous-liste) : premier chargement, nouvel
    /// essai après une erreur ; « Écouter » est relu (on a écouté entre-temps).
    func appear() {
        guard !inFlight else { return }
        if !started || failed { load() } else if node == .home { refresh() }
    }

    func cancel() {
        inFlight = false
        loadTask?.cancel()
        artTask?.cancel()
    }

    private func showLoading() {
        failed = false
        template.emptyViewTitleVariants = [String(localized: "Chargement…")]
        template.emptyViewSubtitleVariants = []
        template.showsSpinnerWhileEmpty = true
        if !template.sections.isEmpty { template.updateSections([]) }
        trackItems = []
    }

    private func showError(_ message: String) {
        failed = true
        loaded = false
        artTask?.cancel()
        trackItems = []
        template.showsSpinnerWhileEmpty = false
        template.emptyViewTitleVariants = [String(localized: "Oups", comment: "Titre d'une erreur de chargement")]
        template.emptyViewSubtitleVariants = [message]
        template.updateSections([])
    }

    private func show(_ sections: [CarPlaySection]) {
        failed = false
        loaded = true
        template.showsSpinnerWhileEmpty = false
        template.emptyViewTitleVariants = [empty.title]
        template.emptyViewSubtitleVariants = empty.message.map { [$0] } ?? []

        var items: [(CPListItem, String?)] = []
        trackItems = []
        let current = AppContainer.shared.player.currentPath
        let cpSections = Self.fit(sections).map { section in
            CPListSection(items: section.rows.map { row in
                let item = CPListItem(text: row.title, detailText: row.subtitle, image: Self.symbol(row.placeholder))
                if case .browse = row.action { item.accessoryType = .disclosureIndicator }
                item.handler = { [weak self] _, completion in
                    guard let self else { completion(); return }
                    self.onSelect(row.action, completion)
                }
                if let path = row.trackPath {
                    trackItems.append((item, path))
                    item.playingIndicatorLocation = .trailing
                    item.isPlaying = path == current
                }
                items.append((item, row.art))
                return item
            }, header: section.header, sectionIndexTitle: nil)
        }
        template.updateSections(cpSections)
        artTask?.cancel()
        artTask = carPlayLoadArt(items, pixels: artPixels, client: client)
    }

    /// Marque la ligne du morceau en cours.
    func markPlaying(_ path: String?) {
        for (item, itemPath) in trackItems {
            let playing = itemPath == path
            if item.isPlaying != playing { item.isPlaying = playing }
        }
    }

    // MARK: Aides

    /// CarPlay borne le nombre de lignes et de groupes d'une liste : on coupe au-delà.
    static func fit(_ sections: [CarPlaySection]) -> [CarPlaySection] {
        var budget = Int(CPListTemplate.maximumItemCount)
        var out: [CarPlaySection] = []
        for section in sections.prefix(Int(CPListTemplate.maximumSectionCount)) where budget > 0 {
            let rows = Array(section.rows.prefix(budget))
            budget -= rows.count
            if !rows.isEmpty { out.append(CarPlaySection(header: section.header, rows: rows)) }
        }
        return out
    }

    static func symbol(_ name: String) -> UIImage? {
        UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .regular))
    }

    /// Le message d'une liste vide.
    private static func emptyTexts(_ node: CarPlayNode) -> (title: String, message: String?) {
        switch node {
        case .home: (String(localized: "Aucune écoute récente"), String(localized: "Vos dernières écoutes apparaîtront ici."))
        case .mixes: (String(localized: "Aucun mix"), nil)
        case .playlists: (String(localized: "Aucune playlist"), nil)
        case .library, .recentlyAdded: (String(localized: "Aucun album"), String(localized: "Lancez un scan depuis l'interface web du serveur."))
        case .artists: (String(localized: "Aucun artiste"), nil)
        case .genres: (String(localized: "Aucun genre", comment: "Genre musical"), String(localized: "Les genres viennent des tags de vos fichiers."))
        case .container(.artist), .container(.genre): (String(localized: "Aucun album"), nil)
        case .container: (String(localized: "Aucun morceau"), nil)
        }
    }
}

/// Les pochettes des lignes, dans l'ordre de la liste, quelques-unes à la fois (le pipeline
/// partage requêtes et cache avec l'app). Rend la tâche, à annuler quand la liste change.
func carPlayLoadArt(_ items: [(CPListItem, String?)], pixels: Int, client: ApiClient) -> Task<Void, Never>? {
    let jobs: [(CPListItem, URL)] = items.compactMap { item, path in client.coverURL(path).map { (item, $0) } }
    guard !jobs.isEmpty else { return nil }
    return Task {
        // Déjà en mémoire : tout de suite, sans tâche
        var pending: [(CPListItem, URL)] = []
        for (item, url) in jobs {
            if let hit = ImagePipeline.shared.cached(url, pixels: pixels) { item.setImage(hit) } else { pending.append((item, url)) }
        }
        let urls = pending.map(\.1)
        await withTaskGroup(of: (Int, UIImage?).self) { group in
            var next = 0
            for _ in 0..<min(6, urls.count) {
                let i = next, url = urls[i]
                next += 1
                group.addTask { (i, try? await ImagePipeline.shared.image(url, pixels: pixels, client: client)) }
            }
            for await (i, image) in group {
                if Task.isCancelled { group.cancelAll(); return }
                if let image { pending[i].0.setImage(image) }
                if next < urls.count {
                    let j = next, url = urls[j]
                    next += 1
                    group.addTask { (j, try? await ImagePipeline.shared.image(url, pixels: pixels, client: client)) }
                }
            }
        }
    }
}
