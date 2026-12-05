import AVFoundation
import Foundation

/// Le lecteur de cet iPhone : AVQueuePlayer, qui tient le morceau en cours et le suivant (préparé à
/// l'avance pour enchaîner sans blanc), et la file (`PlayQueue`) qu'il suit.
///
/// La file entière n'est jamais donnée à AVFoundation : seuls le morceau en cours et le suivant
/// existent comme éléments, recréés quand la file, l'ordre ou la répétition changent.
final class LocalOutput: PlaybackOutput {
    enum Event {
        /// L'état a changé (lecture, morceau, file…).
        case changed
        /// Le morceau en cours n'a pas pu se lire.
        case failed(PlaybackFailureKind)
        /// Pause en fin de morceau (minuterie « fin du morceau »).
        case pausedAtEnd
        /// Une position a été donnée (saut dans le morceau).
        case seeked
    }

    private struct Loaded {
        let uid: UInt64
        let built: BuiltItem
        var observers: [NSKeyValueObservation] = []
        var item: AVPlayerItem { built.item }
    }

    let player = AVQueuePlayer()
    private(set) var queue = PlayQueue()
    private let items: MediaItemFactory

    /// L'état a changé : le lecteur le republie.
    var onEvent: ((Event) -> Void)?
    /// Environ 4 fois par seconde pendant la lecture : la position.
    var onTick: ((Double) -> Void)?
    /// Juste avant de lancer la lecture (session audio à activer).
    var beforePlay: (() -> Void)?

    private var current: Loaded?
    private var next: Loaded?
    /// Faux tant que la file reprise au lancement n'a pas été lue : comme ExoPlayer avant
    /// `prepare()`, aucun élément n'est chargé, donc rien ne se télécharge avant « lecture ».
    private var prepared = true
    /// La position du morceau en cours tant qu'aucun élément ne le porte (file reprise, pas encore lue).
    private var idlePosition: Double = 0
    /// Position à rejoindre quand le morceau en cours sera prêt (reprise, retour d'un appareil).
    private var pendingSeek: Double?
    /// Lancer la lecture une fois `pendingSeek` rejoint.
    private var playWhenReady = false
    /// Le saut en cours : AVPlayer ne donne la nouvelle position qu'une fois le saut fait.
    private var seeking: Double?
    /// Le dernier morceau de la file est fini (sans répétition).
    private var ended = false
    /// Le morceau en cours a échoué : la lecture est arrêtée.
    private var failed = false
    /// Éléments déjà relancés une fois après une erreur (en direct, ou avec un jeton frais).
    private var retried: Set<UInt64> = []
    /// La dernière intention de l'utilisateur (lire ou non) : ce qu'une relance après erreur reprend.
    private var intent = false

    private(set) var queueVersion = Versions.next()
    private(set) var orderVersion = Versions.next()
    private var around: (version: Int, upNext: [QueueEntry], played: [QueueEntry])?

    private var observers: [NSKeyValueObservation] = []
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var failureObserver: NSObjectProtocol?

    /// Volume de l'utilisateur (la minuterie s'en sert pour son fondu) ; le gain ReplayGain du
    /// morceau en cours s'y multiplie. Appliqué au volume du lecteur, il change au passage d'un
    /// morceau à l'autre.
    var userVolume: Float = 1 {
        didSet { applyVolume() }
    }
    private var gain: Float = 1

    /// Mettre en pause à la fin du morceau en cours (minuterie « fin du morceau »).
    var pauseAtEnd = false {
        didSet { updateActionAtEnd() }
    }

    /// Intervalle de la position publiée pendant la lecture (4 fois par seconde).
    private static let tickInterval = CMTime(value: 1, timescale: 4)
    /// « Précédent » au-delà de ce temps (en secondes) : retour au début du morceau.
    private static let restartThreshold: Double = 3

    init(items: MediaItemFactory) {
        self.items = items
        player.automaticallyWaitsToMinimizeStalling = true
        player.actionAtItemEnd = .pause
        observers = [
            observeOnMain(player, \.timeControlStatus) { [weak self] in self?.notify() },
            observeOnMain(player, \.currentItem) { [weak self] in self?.currentItemChanged() },
        ]
        timeObserver = player.addPeriodicTimeObserver(forInterval: Self.tickInterval, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.player.timeControlStatus == .playing else { return }
                self.onTick?(self.position)
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] note in
            let item = note.object as? AVPlayerItem
            MainActor.assumeIsolated { self?.didPlayToEnd(item) }
        }
        failureObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] note in
            let item = note.object as? AVPlayerItem
            MainActor.assumeIsolated {
                guard let self, let current = self.current, item === current.item else { return }
                self.handleFailure(current)
            }
        }
    }

    // MARK: État

    /// Le lecteur avance (ou attend des données pour avancer) : ce que « lecture/pause » inverse.
    var wantsToPlay: Bool {
        if pendingSeek != nil { return playWhenReady }
        return player.timeControlStatus != .paused || player.rate != 0
    }

    var isPlaying: Bool { player.timeControlStatus == .playing }

    var isBuffering: Bool {
        if current != nil, pendingSeek != nil, playWhenReady { return true }
        return player.timeControlStatus == .waitingToPlayAtSpecifiedRate && player.reasonForWaitingToPlay != .noItemToPlay
    }

    /// Position dans le morceau en cours, en secondes.
    var position: Double {
        if let pendingSeek { return pendingSeek }
        if let seeking { return seeking }
        guard current != nil else { return idlePosition }
        let t = player.currentTime().seconds
        return t.isFinite ? max(t, 0) : 0
    }

    /// Durée du morceau en cours, en secondes (celle du fichier, sinon celle de la bibliothèque).
    var duration: Double {
        if let item = current?.item {
            let d = item.duration.seconds
            if d.isFinite, d > 0 { return d }
        }
        return queue.current?.duration ?? 0
    }

    var upNext: [QueueEntry] { aroundNow().upNext }
    var played: [QueueEntry] { aroundNow().played }

    private func aroundNow() -> (version: Int, upNext: [QueueEntry], played: [QueueEntry]) {
        if let around, around.version == orderVersion { return around }
        let fresh = (orderVersion, queue.upNext, queue.played)
        around = fresh
        return fresh
    }

    private func notify() { onEvent?(.changed) }

    private func queueChanged() {
        queueVersion = Versions.next()
        orderVersion = Versions.next()
    }

    private func orderChanged() { orderVersion = Versions.next() }

    // MARK: Commandes

    func play(_ tracks: [Track], startIndex: Int, shuffle: Bool, startPosition: Double) async {
        start(tracks, startIndex: startIndex, shuffle: shuffle, startPosition: startPosition, play: true)
    }

    private func start(_ tracks: [Track], startIndex: Int = 0, shuffle: Bool = false, startPosition: Double = 0, play: Bool = true) {
        guard !tracks.isEmpty else { return }
        let first = shuffle ? Int.random(in: tracks.indices) : min(max(startIndex, 0), tracks.count - 1)
        queue.set(tracks, start: first, shuffle: shuffle)
        retried = []
        queueChanged()
        load(at: shuffle ? 0 : startPosition, play: play)
    }

    /// Remet une file dans le lecteur, en pause, pour que le mini-lecteur la propose au démarrage.
    /// Sans effet si quelque chose est déjà chargé. Rien n'est chargé avant « lecture » (comme
    /// Android, qui ne prépare pas le lecteur) : une reprise jamais lue ne télécharge rien.
    func restore(_ tracks: [Track], startIndex: Int, startPosition: Double) {
        guard queue.isEmpty else { return }
        prepared = false
        start(tracks, startIndex: startIndex, startPosition: startPosition, play: false)
    }

    /// Reprend `tracks` à `index` et `position` (l'écoute revient d'un appareil du réseau).
    func resume(_ tracks: [Track], index: Int, position: Double, play: Bool) {
        guard !tracks.isEmpty else { return }
        queue.set(tracks, start: index, shuffle: queue.shuffle)
        retried = []
        prepared = true
        queueChanged()
        load(at: position, play: play)
    }

    /// Lecteur vide : `tracks` se lisent simplement ; sinon `block` les place dans la file en cours.
    private func withQueue(_ tracks: [Track], _ block: () -> Void) {
        guard !tracks.isEmpty else { return }
        if queue.isEmpty { start(tracks); return }
        block()
    }

    func playNext(_ tracks: [Track]) async {
        withQueue(tracks) {
            queue.insert(tracks, at: queue.index + 1)
            queueChanged()
            refreshNext()
            notify()
        }
    }

    func playNow(_ track: Track) async {
        withQueue([track]) {
            let at = queue.index + 1
            queue.insert([track], at: at)
            queueChanged()
            queue.jump(to: at)
            load(at: 0, play: true)
        }
    }

    func addToQueue(_ tracks: [Track]) async {
        withQueue(tracks) {
            queue.append(tracks)
            queueChanged()
            refreshNext()
            notify()
        }
    }

    func togglePlay() async {
        if wantsToPlay { pause() } else { resumePlaying() }
    }

    func pause() {
        intent = false
        playWhenReady = false
        player.pause()
        notify()
    }

    /// Lire (sans basculer) : après une erreur, ou une file reprise pas encore lue, le morceau est
    /// (re)chargé ; au bout de la file, il reprend du début.
    func resumePlaying() {
        guard !queue.isEmpty else { return }
        intent = true
        if failed || current == nil {
            load(at: position, play: true)
            return
        }
        if ended { seekHere(0) }
        if pendingSeek != nil {
            playWhenReady = true
            notify()
            return
        }
        beforePlay?()
        player.play()
        notify()
    }

    func next() async {
        guard let n = queue.nextForNavigation else { return }
        jump(to: n, play: wantsToPlay)
    }

    func previous() async {
        if position > Self.restartThreshold || !queue.hasPrevious {
            seekHere(0)
        } else if let p = queue.previousForNavigation {
            jump(to: p, play: wantsToPlay)
        }
    }

    func seek(to seconds: Double) async { seekHere(seconds) }

    private func seekHere(_ seconds: Double) {
        let target = max(seconds, 0)
        if current == nil {
            // Aucun élément (file reprise pas encore lue) : le morceau partira de là
            guard queue.current != nil else { return }
            idlePosition = target
        } else if pendingSeek != nil {
            pendingSeek = target
            if current?.item.status == .readyToPlay { performPendingSeek() }
        } else {
            ended = false
            seeking = target
            player.seek(to: CMTime(seconds: target, preferredTimescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.seeking == target else { return }
                    self.seeking = nil
                    self.notify()
                }
            }
        }
        onEvent?(.seeked)
        notify()
    }

    func skip(to index: Int) async {
        guard queue.tracks.indices.contains(index) else { return }
        jump(to: index, play: true)
    }

    func remove(at index: Int) async {
        guard queue.tracks.indices.contains(index) else { return }
        let playing = wantsToPlay
        let outcome = queue.remove(at: index)
        queueChanged()
        switch outcome {
        case .kept:
            refreshNext()
            notify()
        case .currentReplaced:
            load(at: 0, play: playing)
        case .ended:
            if queue.isEmpty {
                tearDown()
                updateActive()
                notify()
            } else {
                load(at: 0, play: false)
            }
        }
    }

    func move(from: Int, to: Int) async {
        let shuffled = queue.shuffle
        queue.move(from: from, to: to)
        if shuffled { orderChanged() } else { queueChanged() }
        refreshNext()
        notify()
    }

    func toggleShuffle() async {
        queue.setShuffle(!queue.shuffle)
        orderChanged()
        refreshNext()
        notify()
    }

    func cycleRepeat() async {
        queue.repeatMode = switch queue.repeatMode {
        case .off: .all
        case .all: .one
        case .one: .off
        }
        orderChanged()
        refreshNext()
        notify()
    }

    /// Arrête et vide le lecteur.
    func stop() {
        tearDown()
        intent = false
        prepared = true
        queue.clear()
        retried = []
        queueChanged()
        updateActive()
        notify()
    }

    /// Le morceau `index` de la file, depuis le début.
    private func jump(to index: Int, play: Bool) {
        queue.jump(to: index)
        load(at: 0, play: play)
    }

    // MARK: Éléments AVFoundation

    /// Charge le morceau en cours de la file (et prépare le suivant), à `position`. Une file
    /// reprise pas encore lue ne charge rien tant que la lecture n'est pas demandée.
    private func load(at position: Double, play: Bool, direct: Bool = false) {
        tearDown()
        orderChanged()
        intent = play
        if play { prepared = true }
        guard let track = queue.current, let uid = queue.currentUID, prepared else {
            idlePosition = position
            updateActive()
            notify()
            return
        }
        guard let built = items.item(for: track, direct: direct) else {
            failed = true
            updateActive()
            notify()
            onEvent?(.failed(.other))
            return
        }
        var loaded = Loaded(uid: uid, built: built)
        loaded.observers = observe(built.item)
        current = loaded
        if position > 0 {
            pendingSeek = position
            playWhenReady = play
        }
        player.insert(built.item, after: nil)
        applyGain()
        refreshNext()
        if play, pendingSeek == nil {
            beforePlay?()
            player.play()
        } else if !play {
            player.pause()
        }
        notify()
    }

    /// Vide AVQueuePlayer (sans toucher à la file).
    private func tearDown() {
        for o in current?.observers ?? [] { o.invalidate() }
        for o in next?.observers ?? [] { o.invalidate() }
        current = nil
        next = nil
        idlePosition = 0
        pendingSeek = nil
        seeking = nil
        playWhenReady = false
        ended = false
        failed = false
        player.pause()
        player.removeAllItems()
    }

    private func observe(_ item: AVPlayerItem) -> [NSKeyValueObservation] {
        [
            observeOnMain(item, \.status) { [weak self, weak item] in
                guard let self, let item else { return }
                self.statusChanged(item)
            },
            observeOnMain(item, \.duration) { [weak self] in self?.notify() },
        ]
    }

    /// Prépare l'élément qui s'enchaînera à la fin du morceau en cours (répétition comprise), ou
    /// le remplace si la file, l'ordre ou la répétition ont changé.
    private func refreshNext() {
        defer {
            updateActionAtEnd()
            updateActive()
        }
        guard let cur = current else { return }
        let desired = queue.nextAutomatic
        let desiredUID = desired.flatMap { queue.uid(at: $0) }
        if let n = next, n.uid == desiredUID { return }
        if let n = next {
            for o in n.observers { o.invalidate() }
            player.remove(n.item)
            next = nil
        }
        guard let d = desired, let uid = desiredUID, let built = items.item(for: queue.tracks[d]) else { return }
        guard player.canInsert(built.item, after: cur.item) else { return }
        var loaded = Loaded(uid: uid, built: built)
        loaded.observers = observe(built.item)
        player.insert(built.item, after: cur.item)
        next = loaded
    }

    /// Enchaîner seul au suivant, sauf s'il n'y en a pas ou si la minuterie veut une pause.
    private func updateActionAtEnd() {
        player.actionAtItemEnd = (next == nil || pauseAtEnd) ? .pause : .advance
    }

    /// Le chargeur télécharge en entier le morceau en cours et le suivant.
    private func updateActive() {
        let keys = [current, next].compactMap { $0 }.filter { !$0.built.direct }.map(\.built.key)
        items.loader.setActive(Set(keys))
    }

    private func currentItemChanged() {
        let item = player.currentItem
        if item === current?.item { return }
        if let n = next, item === n.item {
            commitAdvance()
            return
        }
        // Le suivant a échoué et a été retiré d'office : c'est lui qui est en erreur
        if item == nil, let n = next, current != nil {
            commitAdvance()
            if n.item.status == .failed, let c = current { handleFailure(c) }
        }
    }

    /// AVQueuePlayer est passé au suivant : la file suit.
    private func commitAdvance() {
        guard let n = next, let i = queue.index(of: n.uid) else { return }
        for o in current?.observers ?? [] { o.invalidate() }
        current = n
        next = nil
        queue.jump(to: i)
        pendingSeek = nil
        seeking = nil
        playWhenReady = false
        ended = false
        failed = false
        orderChanged()
        applyGain()
        refreshNext()
        notify()
    }

    private func didPlayToEnd(_ item: AVPlayerItem?) {
        guard let cur = current, item === cur.item else { return }
        if pauseAtEnd {
            // Minuterie « fin du morceau » : on passe au suivant, en pause
            player.pause()
            intent = false
            if next != nil {
                player.advanceToNextItem()
            } else {
                ended = true
            }
            onEvent?(.pausedAtEnd)
            notify()
            return
        }
        if next == nil {
            ended = true
            intent = false
            notify()
        }
    }

    private func statusChanged(_ item: AVPlayerItem) {
        guard let cur = current, item === cur.item else { return }
        switch item.status {
        case .readyToPlay:
            performPendingSeek()
            notify()
        case .failed:
            handleFailure(cur)
        default:
            break
        }
    }

    /// Rejoint `pendingSeek` (le morceau est prêt), puis lance la lecture si elle était demandée.
    private func performPendingSeek() {
        guard let target = pendingSeek, let uid = current?.uid else { return }
        player.seek(to: CMTime(seconds: target, preferredTimescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                // Un autre saut demandé entre-temps : c'est lui qui conclura
                guard let self, self.current?.uid == uid, self.pendingSeek == target else { return }
                self.pendingSeek = nil
                let go = self.playWhenReady
                self.playWhenReady = false
                if go {
                    self.beforePlay?()
                    self.player.play()
                }
                self.notify()
            }
        }
    }

    // MARK: Erreurs

    /// Le morceau en cours a échoué. Avant de le signaler, une seconde chance : en direct si le
    /// chargeur n'a pas su le faire lire (flux sans taille, format), ou avec un jeton frais.
    private func handleFailure(_ l: Loaded) {
        guard l.uid == current?.uid, !failed else { return }
        let error = l.item.error
        let loaderError = l.built.direct ? nil : items.loader.lastFailure(l.built.key)
        let resumeAt = position
        let play = intent
        if !l.built.direct, items.loader.isDirect(l.built.key) {
            load(at: resumeAt, play: play, direct: true)
            return
        }
        let kind = PlaybackFailureKind.classify(error: error, loaderError: loaderError, offline: items.client.reach.isOffline)
        if kind != .network, kind != .refused, !retried.contains(l.uid) {
            retried.insert(l.uid)
            if l.built.direct {
                let uid = l.uid
                let client = items.client
                Task { [weak self] in
                    await client.freshToken()
                    guard let self, self.current?.uid == uid else { return }
                    self.load(at: resumeAt, play: play, direct: true)
                }
            } else {
                items.loader.markDirect(l.built.key)
                load(at: resumeAt, play: play, direct: true)
            }
            return
        }
        failed = true
        player.pause()
        notify()
        onEvent?(.failed(kind))
    }

    /// Le prochain titre de la file (dans l'ordre de lecture) entièrement dans le cache d'écoute.
    func nextCached() -> Int? {
        queue.playOrder(forward: true, limit: queue.count).first { items.isCached(queue.tracks[$0]) }
    }

    /// Après une erreur, le titre `index` : lu si la lecture était demandée ; en pause (un
    /// « suivant » en pause, par exemple), il attend lui aussi qu'on lance la lecture.
    func skipAfterFailure(to index: Int) {
        guard queue.tracks.indices.contains(index) else { return }
        jump(to: index, play: intent)
    }

    // MARK: Volume

    /// ReplayGain : le gain du morceau en cours, au changement de morceau ou de réglage.
    func applyGain() {
        gain = queue.current.map { ReplayGain.factor($0.gains, mode: items.store.current.normalization) } ?? 1
        applyVolume()
    }

    private func applyVolume() {
        player.volume = min(max(userVolume, 0), 1) * gain
    }
}
