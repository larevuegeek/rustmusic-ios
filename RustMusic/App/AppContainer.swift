import Foundation
import Observation

/// Les objets partagés de l'application (pas de framework d'injection : il y en a peu).
/// Injectés dans les vues par `.environment(...)` : `@Environment(Player.self) var player`, etc.
///
/// Une seule instance pour tout le processus (`shared`) : la fenêtre, CarPlay et les boutons du
/// widget (qui peuvent lancer l'app en arrière-plan, sans fenêtre) pilotent le même lecteur.
@Observable
final class AppContainer {
    static let shared = AppContainer()

    let store: SessionStore
    let reach: Reachability
    let client: ApiClient
    let repository: Repository
    let player: Player
    /// Publie l'état du lecteur vers le widget « En lecture ».
    @ObservationIgnored let widget: WidgetPublisher

    /// Ouvrir le lecteur plein écran (demandé par un lien `rustmusic://player`, depuis le widget).
    var openPlayerRequested = false

    private init() {
        let fm = FileManager.default
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        store = SessionStore()
        reach = Reachability()
        client = ApiClient(store: store, reach: reach, cacheDir: caches)
        repository = Repository(client: client, store: store, offlineDir: support.appendingPathComponent("offline", isDirectory: true))
        player = Player(repository: repository, client: client, store: store)
        widget = WidgetPublisher(player: player, client: client)
        let client = client
        // Le client garde déjà `reach` : la sonde ne le retient pas en retour
        reach.ping = { [weak client] in await client?.ping() ?? false }
        // Session révoquée côté serveur : arrêter la lecture, revenir à la connexion. Écouté ici
        // et non par une vue : CarPlay ou le widget peuvent lancer l'app sans fenêtre.
        Task { [weak self] in
            for await _ in client.signedOut { self?.endSession() }
        }
    }

    /// Remet la dernière écoute dans le lecteur, en pause, si rien n'y est chargé : d'abord celle
    /// de cet appareil, à la seconde près (l'historique du serveur ne garde pas toujours la position).
    /// Abandonné si, entre-temps, la tâche est annulée, un morceau est lancé ou le profil change.
    func restoreLastListen() async {
        guard store.current.isSignedIn, player.current == nil else { return }
        let profil = store.current.profilId
        let repository = repository
        let local = await Task.detached(priority: .userInitiated) { repository.localResume() }.value
        let resume: LocalResume? = if let local { local } else if player.current == nil { await repository.resumeQueue() } else { nil }
        guard let resume, !Task.isCancelled, player.current == nil, store.current.profilId == profil else { return }
        player.restore(resume.tracks, startIndex: resume.index, startPosition: Double(resume.positionMs) / 1000)
    }

    /// Fin de session (révoquée côté serveur, ou déconnexion) : arrêter la lecture, oublier les caches.
    func endSession() {
        player.stop()
        repository.clearCaches()
        client.clearCache()
        ImagePipeline.shared.clear()
        widget.clear()
        store.signOut()
    }
}
