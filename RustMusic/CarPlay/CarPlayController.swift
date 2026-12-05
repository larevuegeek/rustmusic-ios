import CarPlay
import MediaPlayer
import UIKit

/// L'interface CarPlay : quatre onglets comme Android Auto (Écouter, Mix, Playlists, Bibliothèque),
/// leurs sous-listes, et l'écran « À l'écoute » du système avec aléatoire, répétition et « À suivre ».
///
/// Le lecteur est celui de l'app (`AppContainer.shared`) : la voiture et l'iPhone pilotent la même
/// file. Sans session ni profil, un seul écran demande de se connecter sur l'iPhone ; les onglets
/// sont reconstruits quand la session, le profil ou la bibliothèque changent.
final class CarPlayController: NSObject {
    private let interface: CPInterfaceController
    private let app = AppContainer.shared
    private let library: CarPlayLibrary
    /// Taille des pochettes, en pixels de l'écran de la voiture.
    private let artPixels: Int

    /// Les quatre onglets, puis les listes ouvertes par-dessus.
    private var tabPages: [CarPlayPage] = []
    private var pushedPages: [CarPlayPage] = []
    /// La liste « À suivre », tant qu'elle est ouverte.
    private var upNextTemplate: CPListTemplate?
    private var upNextArt: Task<Void, Never>?
    private var watchers: [Task<Void, Never>] = []
    private var sessionKey: SessionKey?

    /// Ce qui, changé, demande de reconstruire l'interface (pas le jeton renouvelé, par exemple).
    private struct SessionKey: Equatable, Sendable {
        var signedIn: Bool
        var profil: Int64?
        var library: Int64?
        var ready: Bool { signedIn && profil != nil }
    }

    init(interface: CPInterfaceController) {
        self.interface = interface
        library = CarPlayLibrary(repo: AppContainer.shared.repository)
        let side = max(CPListItem.maximumImageSize.width, CPListItem.maximumImageSize.height)
        artPixels = ImagePipeline.bucket(side * max(interface.carTraitCollection.displayScale, 1))
        super.init()
        interface.delegate = self
        setUpNowPlaying()
        watch()
    }

    /// La voiture est débranchée : plus rien ne doit la viser.
    func disconnect() {
        watchers.forEach { $0.cancel() }
        watchers = []
        (tabPages + pushedPages).forEach { $0.cancel() }
        tabPages = []
        pushedPages = []
        upNextArt?.cancel()
        upNextTemplate = nil
        CPNowPlayingTemplate.shared.remove(self)
        interface.delegate = nil
    }

    // MARK: Suivi de l'app

    private func watch() {
        let store = app.store, reach = app.reach, player = app.player, repo = app.repository

        // Connexion, profil, bibliothèque : onglets neufs, ou l'écran « connectez-vous »
        watchers.append(Task { [weak self] in
            for await key in Observations({ SessionKey(signedIn: store.session.isSignedIn, profil: store.session.profilId, library: store.session.libraryId) }) {
                guard let self else { return }
                guard key != self.sessionKey else { continue }
                self.sessionKey = key
                self.rebuild(key)
            }
        })
        // Le serveur est revenu : les listes se rechargent seules
        watchers.append(Task { [weak self] in
            var first = true
            for await _ in Observations({ reach.reconnections }) {
                if first { first = false; continue }
                guard let self else { return }
                (self.tabPages + self.pushedPages).forEach { $0.refresh() }
            }
        })
        // Une playlist créée, renommée, supprimée : l'onglet Playlists suit
        watchers.append(Task { [weak self] in
            var first = true
            for await _ in Observations({ repo.playlistsVersion }) {
                if first { first = false; continue }
                guard let self else { return }
                self.tabPages.first { $0.node == .playlists }?.refresh()
            }
        })
        // Le morceau en cours, marqué dans les listes
        watchers.append(Task { [weak self] in
            for await path in Observations({ player.currentPath }) {
                guard let self else { return }
                (self.tabPages + self.pushedPages).forEach { $0.markPlaying(path) }
            }
        })
        // Aléatoire et répétition : l'état des boutons d'« À l'écoute »
        watchers.append(Task { [weak self] in
            for await _ in Observations({ ModeKey(shuffle: player.shuffle, repeatMode: player.repeatMode) }) {
                guard let self else { return }
                self.updateNowPlayingButtons()
            }
        })
        // La suite : le bouton « À suivre », et sa liste si elle est ouverte
        watchers.append(Task { [weak self] in
            for await upNext in Observations({ player.upNext }) {
                guard let self else { return }
                CPNowPlayingTemplate.shared.isUpNextButtonEnabled = !upNext.isEmpty
                if self.upNextTemplate != nil { self.fillUpNext() }
            }
        })
    }

    private struct ModeKey: Equatable, Sendable {
        var shuffle: Bool
        var repeatMode: RepeatMode
    }

    // MARK: Racine

    private func rebuild(_ key: SessionKey) {
        (tabPages + pushedPages).forEach { $0.cancel() }
        tabPages = []
        pushedPages = []
        upNextTemplate = nil
        upNextArt?.cancel()
        guard key.ready else {
            interface.setRootTemplate(signedOutTemplate(signedIn: key.signedIn), animated: false, completion: nil)
            return
        }
        let tabs: [(title: String, icon: String, node: CarPlayNode)] = [
            (String(localized: "Écouter", comment: "Onglet CarPlay : reprise et écoutes récentes"), "house.fill", .home),
            (String(localized: "Mix", comment: "Onglet CarPlay : les mix"), "opticaldisc.fill", .mixes),
            (String(localized: "Playlists"), "music.note.list", .playlists),
            (String(localized: "Bibliothèque"), "music.note.square.stack.fill", .library),
        ]
        tabPages = tabs.map { tab in
            let page = makePage(title: tab.title, node: tab.node)
            page.template.tabTitle = tab.title
            page.template.tabImage = UIImage(systemName: tab.icon)
            return page
        }
        let bar = CPTabBarTemplate(templates: tabPages.map(\.template))
        bar.delegate = self
        interface.setRootTemplate(bar, animated: false, completion: nil)
        // Les autres onglets se chargent quand on les choisit
        tabPages.first?.load()
        // Rien dans le lecteur : la dernière écoute, en pause, pour qu'« À l'écoute » la propose
        // (le bouton lecture de la voiture la reprend, comme `onPlaybackResumption` sur Android)
        Task { await app.restoreLastListen() }
    }

    /// Pas de session (ou pas de profil choisi) : tout se fait sur l'iPhone.
    private func signedOutTemplate(signedIn: Bool) -> CPListTemplate {
        let template = CPListTemplate(title: "RustMusic", sections: [])
        if signedIn {
            template.emptyViewTitleVariants = [String(localized: "Choisissez un profil sur l'iPhone")]
            template.emptyViewSubtitleVariants = [String(localized: "Ouvrez RustMusic sur l'iPhone pour choisir votre profil.")]
        } else {
            template.emptyViewTitleVariants = [String(localized: "Connectez-vous sur l'iPhone")]
            template.emptyViewSubtitleVariants = [String(localized: "Ouvrez RustMusic sur l'iPhone pour vous connecter à votre serveur.")]
        }
        return template
    }

    private func makePage(title: String, node: CarPlayNode) -> CarPlayPage {
        CarPlayPage(title: title, node: node, library: library, client: app.client, artPixels: artPixels) { [weak self] action, completion in
            guard let self else { completion(); return }
            self.select(action, completion: completion)
        }
    }

    private func page(for template: CPTemplate) -> CarPlayPage? {
        (tabPages + pushedPages).first { $0.template === template }
    }

    // MARK: Choix

    /// Ce que lance un choix dans la voiture : une liste s'ouvre ; un conteneur ou un morceau joue,
    /// puis « À l'écoute » s'affiche.
    private func select(_ action: CarPlayAction, completion: @escaping () -> Void) {
        switch action {
        case .browse(let title, let node):
            let page = makePage(title: title, node: node)
            pushedPages.append(page)
            page.load()
            interface.pushTemplate(page.template, animated: true) { [weak self] pushed, _ in
                completion()
                // Refusée (CarPlay limite la profondeur des listes) : la page n'est pas affichée
                guard !pushed, let self else { return }
                page.cancel()
                self.pushedPages.removeAll { $0 === page }
            }
        case .play(let container, let start):
            Task {
                do {
                    let (tracks, index) = try await library.resolve(container, from: start)
                    completion()
                    guard !tracks.isEmpty else { return alert(String(localized: "Rien à lire ici")) }
                    app.player.play(tracks, startIndex: min(max(index, 0), tracks.count - 1))
                    showNowPlaying()
                } catch {
                    completion()
                    if !error.isCancellation { alert(error.readable) }
                }
            }
        }
    }

    private func showNowPlaying() {
        let nowPlaying = CPNowPlayingTemplate.shared
        if interface.topTemplate === nowPlaying { return }
        if interface.templates.contains(where: { $0 === nowPlaying }) {
            interface.pop(to: nowPlaying, animated: true, completion: nil)
        } else {
            interface.pushTemplate(nowPlaying, animated: true, completion: nil)
        }
    }

    private func alert(_ message: String) {
        let ok = CPAlertAction(title: "OK", style: .cancel) { [weak self] _ in
            self?.interface.dismissTemplate(animated: true, completion: nil)
        }
        let alert = CPAlertTemplate(titleVariants: [message], actions: [ok])
        if interface.presentedTemplate != nil {
            interface.dismissTemplate(animated: false) { [weak self] _, _ in self?.interface.presentTemplate(alert, animated: true, completion: nil) }
        } else {
            interface.presentTemplate(alert, animated: true, completion: nil)
        }
    }

    // MARK: À l'écoute

    private func setUpNowPlaying() {
        let nowPlaying = CPNowPlayingTemplate.shared
        nowPlaying.upNextTitle = String(localized: "À suivre", comment: "Les morceaux suivants de la file de lecture")
        nowPlaying.isUpNextButtonEnabled = !app.player.upNext.isEmpty
        nowPlaying.isAlbumArtistButtonEnabled = false
        nowPlaying.add(self)
        updateNowPlayingButtons()
    }

    /// Aléatoire et répétition (désactivé → toute la file → ce morceau), comme le lecteur de l'app.
    private func updateNowPlayingButtons() {
        let player = app.player
        let shuffle = CPNowPlayingShuffleButton { _ in player.toggleShuffle() }
        shuffle.isSelected = player.shuffle
        let repeatButton = CPNowPlayingRepeatButton { _ in player.cycleRepeat() }
        repeatButton.isSelected = player.repeatMode != .off
        CPNowPlayingTemplate.shared.updateNowPlayingButtons([shuffle, repeatButton])
        // CarPlay dessine l'état de ces boutons d'après le centre de commandes (« un » ou « tout »)
        let commands = MPRemoteCommandCenter.shared()
        commands.changeShuffleModeCommand.currentShuffleType = player.shuffle ? .items : .off
        commands.changeRepeatModeCommand.currentRepeatType = switch player.repeatMode {
        case .off: .off
        case .all: .all
        case .one: .one
        }
    }

    /// « À suivre » : la suite de la file, dans l'ordre réel de lecture ; une ligne touchée y saute.
    private func showUpNext() {
        if let open = upNextTemplate, interface.templates.contains(where: { $0 === open }) { return }
        let template = CPListTemplate(title: String(localized: "À suivre", comment: "Les morceaux suivants de la file de lecture"), sections: [])
        template.emptyViewTitleVariants = [String(localized: "Rien après ce morceau.")]
        upNextTemplate = template
        fillUpNext()
        interface.pushTemplate(template, animated: true) { [weak self] pushed, _ in
            // Refusée (profondeur maximale atteinte) : ne plus la remplir pour rien
            guard !pushed, let self, self.upNextTemplate === template else { return }
            self.upNextTemplate = nil
            self.upNextArt?.cancel()
        }
    }

    private func fillUpNext() {
        guard let template = upNextTemplate else { return }
        let player = app.player
        var items: [(CPListItem, String?)] = []
        let rows = player.upNext.prefix(Int(CPListTemplate.maximumItemCount)).map { entry in
            let item = CPListItem(text: entry.track.title, detailText: entry.track.artist, image: CarPlayPage.symbol("music.note"))
            item.handler = { [weak self] _, completion in
                player.skip(to: entry.index)
                completion()
                guard let self, self.interface.topTemplate === template else { return }
                self.interface.popTemplate(animated: true, completion: nil)
            }
            items.append((item, entry.track.thumbnailPath))
            return item
        }
        template.updateSections(rows.isEmpty ? [] : [CPListSection(items: rows)])
        upNextArt?.cancel()
        upNextArt = carPlayLoadArt(items, pixels: artPixels, client: app.client)
    }
}

// MARK: - Délégués

extension CarPlayController: CPInterfaceControllerDelegate {
    func templateWillAppear(_ aTemplate: CPTemplate, animated: Bool) {
        page(for: aTemplate)?.appear()
    }

    /// Une liste quittée (retour) : on l'oublie, et ses chargements s'arrêtent.
    func templateDidDisappear(_ aTemplate: CPTemplate, animated: Bool) {
        let stack = interface.templates
        let gone = pushedPages.filter { page in !stack.contains { $0 === page.template } }
        gone.forEach { $0.cancel() }
        pushedPages.removeAll { page in gone.contains { $0 === page } }
        if let open = upNextTemplate, !stack.contains(where: { $0 === open }) {
            upNextTemplate = nil
            upNextArt?.cancel()
        }
    }
}

extension CarPlayController: CPTabBarTemplateDelegate {
    func tabBarTemplate(_ tabBarTemplate: CPTabBarTemplate, didSelect selectedTemplate: CPTemplate) {
        page(for: selectedTemplate)?.appear()
    }
}

extension CarPlayController: CPNowPlayingTemplateObserver {
    func nowPlayingTemplateUpNextButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        showUpNext()
    }
}
