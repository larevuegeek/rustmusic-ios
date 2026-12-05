import Foundation
import Observation

nonisolated enum RepeatMode: Sendable, Hashable { case off, all, one }

/// Un morceau de la file, avec sa place dans la file.
nonisolated struct QueueEntry: Hashable, Identifiable, Sendable {
    var index: Int
    var track: Track
    var id: Int { index }
}

/// La position de lecture, à part : seules les vues qui l'affichent sont redessinées à chaque tic.
@Observable
final class PlaybackClock {
    /// Position en secondes (mise à jour ~4 fois par seconde pendant la lecture).
    var position: Double = 0
}

/// Un message à montrer brièvement (erreur de lecture, confirmation).
struct Toast: Identifiable, Equatable {
    let id = UUID()
    var message: String
}

/// Au-delà, une suite d'erreurs de lecture arrête la lecture au lieu de passer au morceau suivant.
private let maxConsecutiveErrors = 5

/// Le pont entre l'interface et la lecture : l'état du lecteur, observable par SwiftUI, et les
/// commandes, envoyées à la sortie qui joue (`LocalOutput` : cet iPhone, via AVFoundation ;
/// `RemoteOutput` : un appareil du réseau piloté par le serveur).
///
/// INTERFACE STABLE : les écrans s'appuient sur ces propriétés et méthodes. L'implémentation
/// (moteur AVFoundation, centre « À l'écoute », sortie réseau, minuterie) peut évoluer derrière.
@Observable
final class Player {
    // MARK: État

    /// Le morceau en cours.
    private(set) var current: Track?
    private(set) var isPlaying = false
    private(set) var isBuffering = false
    /// Durée du morceau en cours, en secondes.
    private(set) var duration: Double = 0
    private(set) var queue: [Track] = []
    private(set) var index = 0
    private(set) var shuffle = false
    private(set) var repeatMode: RepeatMode = .off
    private(set) var hasNext = false
    /// La suite, dans l'ordre réel de lecture (aléatoire compris).
    private(set) var upNext: [QueueEntry] = []
    /// Ce qui est déjà passé dans cette file, du plus ancien au plus récent.
    private(set) var played: [QueueEntry] = []

    /// La position (à part, pour ne redessiner que ce qui l'affiche).
    let clock = PlaybackClock()

    /// Le dernier message d'erreur de lecture (à montrer en bandeau).
    var toast: Toast?

    /// L'appareil du réseau qui joue, ou nil : cet iPhone.
    var output: NetworkDevice? { remote.device }
    /// Volume de l'appareil du réseau (0 à 100), s'il le donne.
    var remoteVolume: Int? { remote.volume }

    /// La minuterie de sommeil en cours.
    var sleep: SleepTimer? { timer.timer }

    @ObservationIgnored let repository: Repository
    @ObservationIgnored let client: ApiClient
    @ObservationIgnored let store: SessionStore

    @ObservationIgnored private let items: MediaItemFactory
    @ObservationIgnored private let local: LocalOutput
    @ObservationIgnored private let listens: ListenReporter
    @ObservationIgnored private let resume: ResumePoint
    @ObservationIgnored private var remote: RemoteOutput!
    @ObservationIgnored private var timer: SleepTimerController!
    @ObservationIgnored private var service: PlaybackService!

    /// Les commandes, dans l'ordre où elles sont données (une commande donnée pendant qu'une autre
    /// attend le serveur s'applique après elle).
    @ObservationIgnored private var chain: Task<Void, Never>?
    @ObservationIgnored private var commandGeneration = 0
    /// Erreurs de lecture d'affilée, pour ne pas sauter de morceau en morceau sans fin.
    @ObservationIgnored private var consecutiveErrors = 0
    @ObservationIgnored private var publishedQueueVersion = -1
    @ObservationIgnored private var publishedOrderVersion = -1
    /// Ce qui, changé, demande de garder le point de reprise (file, morceau, lecture/pause).
    @ObservationIgnored private var savedSignature: [Int] = []
    @ObservationIgnored private var nowPlayingSignature: [AnyHashable] = []
    @ObservationIgnored private var settings: (normalization: Normalization, cacheMb: Int)

    init(repository: Repository, client: ApiClient, store: SessionStore) {
        self.repository = repository
        self.client = client
        self.store = store
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        items = MediaItemFactory(client: client, store: store, cacheDir: caches)
        local = LocalOutput(items: items)
        listens = ListenReporter(repository: repository)
        resume = ResumePoint(local: local, repository: repository)
        settings = (store.current.normalization, store.current.audioCacheMb)
        remote = RemoteOutput(client: client, repository: repository, feed: self)
        timer = SleepTimerController(local: local, remote: remote, feed: self)
        service = PlaybackService(player: self)

        local.onEvent = { [weak self] event in self?.onLocal(event) }
        local.onTick = { [weak self] position in self?.onTick(position) }
        local.beforePlay = { [weak self] in self?.service.activate() }
        // Quelqu'un d'autre a repris l'appareil du réseau : retour à l'iPhone, en pause
        remote.onLeft = { [weak self] in self?.syncLocal() }
        observeSettings()
        // La reprise d'un appareil du réseau qui joue déjà se fait depuis AppRoot, une fois le profil choisi
    }

    /// Le chemin du morceau en cours : de quoi surligner sa ligne dans une liste.
    var currentPath: String? { current?.path }

    /// Le cache d'écoute (place occupée, morceaux gardés, vider), pour les réglages. Sa taille
    /// suit `audioCacheMb` de la session.
    var audioCache: AudioCache { items.cache }

    /// Au lancement (ou à la connexion) : un appareil du réseau joue déjà ? Il reprend la main.
    func connect() {
        Task { [weak self] in
            guard let self else { return }
            await self.remote.attach { [local] in if local.wantsToPlay { local.pause() } }
        }
    }

    // MARK: Commandes

    func play(_ tracks: [Track], startIndex: Int = 0, shuffle: Bool = false, startPosition: Double = 0) {
        guard !tracks.isEmpty else { return }
        command { await $0.play(tracks, startIndex: startIndex, shuffle: shuffle, startPosition: startPosition) }
    }

    /// Remet la dernière écoute dans le lecteur, en pause, pour que le mini-lecteur la propose au
    /// démarrage. Sans effet si quelque chose est déjà chargé.
    func restore(_ tracks: [Track], startIndex: Int, startPosition: Double) {
        guard !tracks.isEmpty, !remote.active else { return }
        enqueue { [local] in local.restore(tracks, startIndex: startIndex, startPosition: startPosition) }
    }

    /// Insère `tracks` juste après le morceau en cours (un album « lu ensuite »).
    func playNext(_ tracks: [Track]) {
        command { await $0.playNext(tracks) }
    }

    /// Lit `track` tout de suite en l'insérant juste après le morceau en cours : la file est gardée.
    func playNow(_ track: Track) {
        command { await $0.playNow(track) }
    }

    func addToQueue(_ tracks: [Track]) {
        command { await $0.addToQueue(tracks) }
    }

    func togglePlay() {
        command { await $0.togglePlay() }
    }

    func next() {
        command { await $0.next() }
    }

    /// Comme partout : au-delà de 3 s, revenir au début du morceau.
    func previous() {
        command { await $0.previous() }
    }

    /// Aller à `seconds` dans le morceau en cours.
    func seek(to seconds: Double) {
        clock.position = seconds
        command { await $0.seek(to: seconds) }
    }

    /// Avancer (ou reculer, `seconds` négatif) dans le morceau, sans sortir de ses bornes. Durée
    /// inconnue (flux) : rien.
    func seek(by seconds: Double) {
        guard duration > 0 else { return }
        seek(to: min(max(clock.position + seconds, 0), duration))
    }

    /// Sauter à l'élément `index` de la file.
    func skip(to index: Int) {
        command { await $0.skip(to: index) }
    }

    func remove(at index: Int) {
        command { await $0.remove(at: index) }
    }

    func move(from: Int, to: Int) {
        command { await $0.move(from: from, to: to) }
    }

    func toggleShuffle() {
        command { await $0.toggleShuffle() }
    }

    func cycleRepeat() {
        command { await $0.cycleRepeat() }
    }

    /// Tout arrêter (déconnexion, changement de profil) : la file est vidée.
    func stop() {
        timer.cancel()
        resume.cancel()
        // Les commandes encore en attente ne s'appliquent plus
        commandGeneration += 1
        // Déconnexion, changement de profil : l'appareil du réseau s'arrête aussi
        if remote.active {
            remote.leave()
            Task { [remote] in await remote?.disconnect() }
        }
        local.stop()
        consecutiveErrors = 0
        syncLocal()
    }

    /// Envoie une commande à la sortie qui joue.
    private func command(_ block: @escaping @MainActor (any PlaybackOutput) async -> Void) {
        guard remote.active else {
            enqueue { [local] in await block(local) }
            return
        }
        let remote: RemoteOutput = remote
        enqueue { [weak self] in
            await block(remote)
            // Un saut sur l'appareil du réseau ne change pas l'état comparé par `publish` : « À
            // l'écoute » est remis à sa position (l'iPhone, lui, le signale par `.seeked`)
            self?.service.update()
        }
    }

    private func enqueue(_ block: @escaping @MainActor () async -> Void) {
        let previous = chain
        let generation = commandGeneration
        chain = Task { [weak self] in
            await previous?.value
            guard let self, generation == self.commandGeneration else { return }
            await block()
        }
    }

    // MARK: Commandes du système (écran verrouillé, casque, interruptions)

    /// « Lecture » demandée par le système : pendant l'écoute sur un appareil du réseau, c'est lui
    /// qui la reçoit ; le lecteur de l'iPhone, lui, reste en pause.
    func resumePlayback() {
        if remote.active {
            enqueue { [remote] in await remote?.playIfPaused() }
        } else {
            enqueue { [local] in local.resumePlaying() }
        }
    }

    func pausePlayback() {
        if remote.active {
            enqueue { [remote] in await remote?.pauseIfPlaying() }
        } else {
            enqueue { [local] in local.pause() }
        }
    }

    /// L'iPhone lui-même joue (pas un appareil du réseau).
    var isPlayingHere: Bool { !remote.active && local.wantsToPlay }

    /// Pause de l'iPhone seul (casque débranché, appel) : un appareil du réseau continue.
    func pauseHere() {
        if local.wantsToPlay { local.pause() }
    }

    /// L'app passe en arrière-plan : le point de reprise est gardé tout de suite.
    func saveResumePointNow() { resume.flush() }

    // MARK: État du lecteur de l'iPhone

    private func onLocal(_ event: LocalOutput.Event) {
        switch event {
        case .changed:
            syncLocal()
        case .seeked:
            syncLocal()
            if !remote.active {
                resume.save()
                service.update()
            }
        case .pausedAtEnd:
            // « Fin du morceau » : pause au bout du morceau, la minuterie est finie
            if timer.isEndOfTrack { timer.cancel() }
            syncLocal()
        case .failed(let kind):
            syncLocal()
            // L'iPhone est en pause pendant l'écoute sur un appareil du réseau : un échec de son
            // côté ne doit rien relancer
            if !remote.active { onError(kind) }
        }
    }

    /// Publie l'état du lecteur de l'iPhone (sauf pendant l'écoute sur un appareil du réseau,
    /// dont l'état vient de lui).
    private func syncLocal() {
        guard !remote.active else { return }
        let q = local.queue
        let playing = local.isPlaying
        // Avant `publish` : « À l'écoute » y lit la position (celle du nouveau morceau, du saut)
        let position = local.position
        if clock.position != position { clock.position = position }
        publish(FeedState(
            current: q.current,
            isPlaying: playing,
            isBuffering: local.isBuffering,
            duration: local.duration,
            queue: q.tracks,
            queueVersion: local.queueVersion,
            index: q.index,
            shuffle: q.shuffle,
            repeatMode: q.repeatMode,
            hasNext: q.hasNext,
            upNext: local.upNext,
            played: local.played,
            orderVersion: local.orderVersion
        ))
        listens.onState(current: q.current, isPlaying: playing)
        if playing { consecutiveErrors = 0 }
        let signature = [local.queueVersion, q.index, local.wantsToPlay ? 1 : 0]
        if signature != savedSignature {
            savedSignature = signature
            resume.save()
        }
    }

    private func onTick(_ position: Double) {
        guard !remote.active else { return }
        clock.position = position
        listens.onProgress(track: current, position: position, duration: duration)
    }

    private func onError(_ kind: PlaybackFailureKind) {
        let network = kind == .network
        // Toute la file échoue (répétition comprise) : s'arrêter là plutôt que boucler
        consecutiveErrors += 1
        if consecutiveErrors >= min(max(local.queue.count, 1), maxConsecutiveErrors) {
            consecutiveErrors = 0
            emitError(network ? String(localized: "Hors ligne : lecture arrêtée") : String(localized: "Lecture impossible : lecture arrêtée"))
            return
        }
        if network {
            // Sans serveur, seuls les morceaux gardés en entier dans le cache d'écoute se lisent :
            // aller au prochain, plutôt que d'enchaîner les erreurs sur toute la file
            if let next = local.nextCached() {
                emitError(String(localized: "Hors ligne : passage au prochain morceau déjà écouté"))
                local.skipAfterFailure(to: next)
            } else {
                emitError(String(localized: "Hors ligne : aucun morceau suivant n'est gardé sur le téléphone"))
            }
            return
        }
        let message = switch kind {
        case .refused: String(localized: "Le serveur a refusé ce morceau")
        case .unsupported: String(localized: "Format non pris en charge par ce téléphone")
        default: String(localized: "Lecture impossible")
        }
        emitError(message)
        // Passer au suivant plutôt que rester bloqué
        if let next = local.queue.nextForNavigation { local.skipAfterFailure(to: next) }
    }

    // MARK: Publication (pour les sorties)

    /// L'état de la sortie qui joue : seules les valeurs qui changent sont réécrites (SwiftUI ne
    /// redessine que ce qui en dépend).
    func publish(_ s: FeedState) {
        if current != s.current { current = s.current }
        if isPlaying != s.isPlaying { isPlaying = s.isPlaying }
        if isBuffering != s.isBuffering { isBuffering = s.isBuffering }
        if duration != s.duration { duration = s.duration }
        if s.queueVersion != publishedQueueVersion {
            publishedQueueVersion = s.queueVersion
            queue = s.queue
        }
        if index != s.index { index = s.index }
        if shuffle != s.shuffle { shuffle = s.shuffle }
        if repeatMode != s.repeatMode { repeatMode = s.repeatMode }
        if hasNext != s.hasNext { hasNext = s.hasNext }
        if s.orderVersion != publishedOrderVersion {
            publishedOrderVersion = s.orderVersion
            if upNext != s.upNext { upNext = s.upNext }
            if played != s.played { played = s.played }
        }
        let signature: [AnyHashable] = [s.current?.id, s.isPlaying, s.duration, s.index, s.queue.count, s.hasNext]
        if signature != nowPlayingSignature {
            nowPlayingSignature = signature
            service?.update()
        }
    }

    /// Un message à montrer (erreur de lecture, commande impossible).
    func emitError(_ message: String) {
        toast = Toast(message: message)
    }

    // MARK: Réglages

    /// Normalisation (ReplayGain) et taille du cache d'écoute, suivies dans la session.
    private func observeSettings() {
        withObservationTracking {
            _ = store.session.normalization
            _ = store.session.audioCacheMb
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.settingsChanged()
                self?.observeSettings()
            }
        }
    }

    private func settingsChanged() {
        let s = store.session
        if s.normalization != settings.normalization {
            settings.normalization = s.normalization
            local.applyGain()
        }
        if s.audioCacheMb != settings.cacheMb {
            settings.cacheMb = s.audioCacheMb
            let cache = items.cache
            let bytes = Int64(s.audioCacheMb) * 1024 * 1024
            Task.detached(priority: .utility) { cache.resize(bytes: bytes) }
        }
    }

    // MARK: Écouter sur un appareil du réseau (AirPlay, UPnP/DLNA, Sonos), via le serveur

    /// Les familles d'appareils activées sur le serveur (erreur 403 : pas administrateur).
    func networkSettings() async throws -> NetworkSettings {
        try await client.networkSettings().unwrap()
    }

    /// Active AirPlay et UPnP sur le serveur, sans toucher à la télécommande de l'ampli.
    func enableNetworkPlayers(_ current: NetworkSettings) async throws -> NetworkSettings {
        var s = current
        s.upnp = true
        s.airplay = true
        return try await client.saveNetworkSettings(s).unwrap()
    }

    /// Cherche les appareils (environ 3 s).
    func discoverDevices() async throws -> [NetworkDevice] {
        try await client.networkDevices().unwrap()
    }

    /// Change de sortie : `device`, ou cet iPhone si nil. Renvoie un message d'erreur lisible, ou nil.
    /// Le changement se fait dans une tâche à part : fermer le panneau en cours de route ne le
    /// coupe pas à mi-chemin.
    func switchOutput(_ device: NetworkDevice?) async -> String? {
        let task = Task { () -> String? in
            if let device { return await self.listenOn(device) }
            await self.listenHere()
            return nil
        }
        return await task.value
    }

    /// Passe l'écoute sur `device` : la file et la position de l'iPhone y partent, l'iPhone se met
    /// en pause. Renvoie un message d'erreur lisible, ou nil.
    private func listenOn(_ device: NetworkDevice) async -> String? {
        let wasRemote = remote.active
        let phoneWasPlaying = local.wantsToPlay
        do {
            try await remote.select(device)
            // Après les commandes déjà données : c'est la file qu'elles ont posée qui part, et rien
            // ne relance l'iPhone derrière
            await chain?.value
            let tracks = wasRemote ? queue : local.queue.tracks
            let at = wasRemote ? index : local.queue.index
            let position = wasRemote ? clock.position : local.position
            let play = wasRemote ? isPlaying : local.wantsToPlay
            local.pause()
            let endOfTrack = timer.isEndOfTrack
            try await remote.takeOver(device, queue: tracks, index: at, position: position, play: play)
            // « Fin du morceau » suit l'écoute sur l'appareil
            if endOfTrack { timer.atEndOfTrack() }
            return nil
        } catch {
            let switched = remote.device?.id == device.id
            if switched { remote.leave() }
            // L'iPhone n'a pas pu passer la main : il reprend là où il en était, et le serveur ne
            // garde pas l'appareil choisi (sauf s'il en pilotait déjà un, resté tel quel)
            if switched || !wasRemote {
                await remote.deselect()
                if phoneWasPlaying, !wasRemote { local.resumePlaying() }
                syncLocal()
            }
            return error.readable
        }
    }

    /// Revient sur cet iPhone, là où en était l'appareil du réseau.
    private func listenHere() async {
        guard remote.active else { return }
        let endOfTrack = timer.isEndOfTrack
        let point = await remote.handBack()
        local.resume(point.tracks, index: point.index, position: point.position, play: point.playing)
        syncLocal()
        // « Fin du morceau » suit l'écoute sur l'iPhone
        if endOfTrack { timer.atEndOfTrack() }
    }

    /// Le volume de l'appareil du réseau (0 à 100) ; envoyé après un court instant.
    func setRemoteVolume(_ volume: Int) {
        remote.setVolume(volume)
    }

    // MARK: Minuterie de sommeil

    /// Arrêter dans `minutes` : le volume baisse doucement les 30 dernières secondes, puis pause.
    func sleepIn(minutes: Int) {
        timer.sleepIn(minutes: minutes)
    }

    /// Repousser l'arrêt (ou le programmer dans `minutes` s'il n'y en a pas).
    func extendSleep(minutes: Int) {
        timer.extend(minutes: minutes)
    }

    /// Mettre en pause à la fin du morceau en cours.
    func sleepAtEndOfTrack() {
        timer.atEndOfTrack()
    }

    func cancelSleep() {
        timer.cancel()
    }
}
