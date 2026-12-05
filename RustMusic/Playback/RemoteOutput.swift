import Foundation
import Observation

/// Où en était l'appareil du réseau quand l'écoute revient sur l'iPhone.
struct RemotePoint {
    var tracks: [Track]
    var index: Int
    var position: Double
    var playing: Bool
}

/// Écouter sur un appareil du réseau (AirPlay, UPnP/DLNA, Sonos). Le serveur joue la file sur
/// l'appareil ; l'application n'est plus qu'une télécommande. Son état (sondé chaque seconde) est
/// publié dans le lecteur (`feed`) comme celui du lecteur de l'iPhone. `onLeft` : quelqu'un d'autre
/// a repris la main, l'écoute revient à l'iPhone.
@Observable
final class RemoteOutput: PlaybackOutput {
    /// L'appareil du réseau qui joue, ou nil : cet iPhone.
    private(set) var device: NetworkDevice?
    /// Volume de l'appareil du réseau (0 à 100), s'il le donne.
    private(set) var volume: Int?

    @ObservationIgnored private let client: ApiClient
    @ObservationIgnored private let repository: Repository
    @ObservationIgnored private unowned let feed: Player
    @ObservationIgnored var onLeft: (() -> Void)?

    /// La file envoyée à l'appareil, dans l'ordre du serveur.
    @ObservationIgnored private var tracks: [Track] = [] {
        didSet { tracksVersion = Versions.next() }
    }
    @ObservationIgnored private var tracksVersion = Versions.next()
    @ObservationIgnored private var queuePaths: [String] = []
    /// La file de l'appareil qu'on est en train de retrouver (changée ailleurs).
    @ObservationIgnored private var refetching: [String]?
    @ObservationIgnored private var poll: Task<Void, Never>?
    @ObservationIgnored private var volumeJob: Task<Void, Never>?
    @ObservationIgnored private var lastAround: (version: Int, index: Int, around: Around)?
    @ObservationIgnored private var orderVersion = Versions.next()

    init(client: ApiClient, repository: Repository, feed: Player) {
        self.client = client
        self.repository = repository
        self.feed = feed
    }

    /// Un appareil du réseau joue.
    var active: Bool { device != nil }

    // MARK: Prendre et rendre la main

    /// Le serveur joue désormais sur `device` (lève l'erreur du serveur s'il refuse).
    func select(_ device: NetworkDevice) async throws {
        _ = try await client.selectNetworkDevice(NetworkDeviceRequest(id: device.id)).unwrap()
    }

    /// Le serveur ne garde pas d'appareil choisi.
    func deselect() async {
        _ = try? await client.selectNetworkDevice(NetworkDeviceRequest(id: nil))
    }

    /// L'écoute passe sur `device` : la file de l'iPhone y part, à sa position.
    func takeOver(_ device: NetworkDevice, queue: [Track], index: Int, position: Double, play: Bool) async throws {
        self.device = device
        tracks = queue
        if !queue.isEmpty {
            try await start(queue, at: index, position: position, play: play)
        } else {
            apply(try await client.networkStatus().unwrap().player)
        }
        startPoll()
    }

    /// Au lancement : un appareil du réseau joue déjà (depuis un autre appareil, ou avant) ? Il
    /// reprend la main ; `pausePhone` arrête l'iPhone juste avant.
    func attach(pausePhone: () -> Void) async {
        guard let st = try? await client.networkStatus().unwrap().player, let device = st.device else { return }
        guard st.playing, !st.queue.isEmpty, st.radio == nil else { return }
        let found = (try? await repository.tracksInOrder(st.queue, bySuffix: true)) ?? []
        guard found.count == st.queue.count, !active else { return }
        tracks = found
        queuePaths = st.queue
        pausePhone()
        self.device = device
        apply(st)
        startPoll()
    }

    /// Oublie l'appareil : l'interface revient à l'iPhone (l'appareil, lui, n'est pas arrêté).
    func leave() {
        poll?.cancel()
        poll = nil
        device = nil
        volume = nil
        queuePaths = []
        refetching = nil
        lastAround = nil
    }

    /// Oublie l'appareil, l'arrête, et le serveur ne le garde pas.
    func disconnect() async {
        leave()
        _ = try? await client.networkStop()
        _ = try? await client.selectNetworkDevice(NetworkDeviceRequest(id: nil))
    }

    /// Rend la main à l'iPhone : où en était l'appareil, qui s'arrête.
    func handBack() async -> RemotePoint {
        let st = try? await client.networkStatus().unwrap().player
        let point = RemotePoint(
            tracks: tracks,
            index: st?.index ?? feed.index,
            position: st?.position ?? feed.clock.position,
            playing: st.map { $0.playing && !$0.paused } ?? feed.isPlaying
        )
        await disconnect()
        return point
    }

    // MARK: Commandes

    func play(_ tracks: [Track], startIndex: Int, shuffle: Bool, startPosition: Double) async {
        guard !tracks.isEmpty else { return }
        let order = shuffle ? tracks.shuffled() : tracks
        do {
            try await start(order, at: shuffle ? 0 : min(max(startIndex, 0), tracks.count - 1), position: shuffle ? 0 : startPosition, play: true)
        } catch {
            feed.emitError(error.readable)
        }
    }

    /// « Lire ensuite » sur l'appareil du réseau. Le serveur ajoute toujours en fin de file : on lui
    /// renvoie la file entière, les titres juste après le morceau en cours, qui reprend à sa position.
    /// Après le dernier morceau, un simple ajout suffit (et ne coupe rien).
    func playNext(_ new: [Track]) async {
        guard !new.isEmpty else { return }
        let at = min(max(feed.index + 1, 0), tracks.count)
        if at >= tracks.count {
            await addToQueue(new)
            return
        }
        let order = Array(tracks[..<at]) + new + Array(tracks[at...])
        do {
            try await start(order, at: at - 1, position: feed.clock.position, play: feed.isPlaying)
        } catch {
            feed.emitError(error.readable)
        }
    }

    func playNow(_ track: Track) async {
        // Le serveur ajoute toujours en fin de file : on la renvoie entière, le titre juste après le morceau en cours
        let at = min(max(feed.index + 1, 0), tracks.count)
        let order = Array(tracks[..<at]) + [track] + Array(tracks[at...])
        do {
            try await start(order, at: at, position: 0, play: true)
        } catch {
            feed.emitError(error.readable)
        }
    }

    /// Ajoute en fin de file de l'appareil (le serveur n'ajoute jamais ailleurs).
    func addToQueue(_ new: [Track]) async {
        guard !new.isEmpty else { return }
        do {
            let st = try await client.networkEnqueue(NetworkEnqueueRequest(trackIds: new.map(\.id), next: false)).unwrap().player
            tracks += new
            apply(st)
        } catch {
            feed.emitError(error.readable)
        }
    }

    func togglePlay() async { await command { try await $0.networkToggle() } }

    func next() async {
        // Après le dernier, le serveur arrêterait sa file sans arrêter l'appareil : rien à faire
        if feed.index >= tracks.count - 1 { return }
        await command { try await $0.networkNext() }
    }

    func previous() async {
        // Comme sur l'iPhone ; avant le premier, le serveur arrêterait sa file sans arrêter l'appareil
        if feed.index <= 0 || feed.clock.position > 3 {
            feed.clock.position = 0
            await command { try await $0.networkSeek(NetworkSeekRequest(seconds: 0)) }
        } else {
            await command { try await $0.networkPrevious() }
        }
    }

    func seek(to seconds: Double) async { await command { try await $0.networkSeek(NetworkSeekRequest(seconds: seconds)) } }

    func skip(to index: Int) async { await command { try await $0.networkJump(index) } }

    func remove(at index: Int) async { unavailable() }

    func move(from: Int, to: Int) async { unavailable() }

    func toggleShuffle() async { unavailable() }

    func cycleRepeat() async { unavailable() }

    /// « Lecture » veut dire lire : si l'appareil joue déjà, rien à faire (basculer le mettrait en pause).
    func playIfPaused() async {
        if !feed.isPlaying { await command { try await $0.networkToggle() } }
    }

    func pauseIfPlaying() async {
        if feed.isPlaying { await command { try await $0.networkToggle() } }
    }

    /// Le délai avant d'envoyer le volume : le curseur qu'on glisse n'envoie que sa dernière valeur.
    private static let volumeDelay: Duration = .milliseconds(120)

    /// Le volume de l'appareil du réseau ; envoyé après un court instant (glisser le curseur).
    func setVolume(_ value: Int) {
        let v = min(max(value, 0), 100)
        volume = v
        volumeJob?.cancel()
        volumeJob = Task { [weak self] in
            try? await Task.sleep(for: Self.volumeDelay)
            guard let self, !Task.isCancelled else { return }
            await self.command { try await $0.networkVolume(NetworkVolumeRequest(volume: v)) }
            // Remplacé pendant l'envoi : c'est le nouvel envoi qui conclura
            if !Task.isCancelled { self.volumeJob = nil }
        }
    }

    /// Une commande pour l'appareil du réseau ; l'état renvoyé met l'interface à jour.
    private func command(_ call: (ApiClient) async throws -> Envelope<NetworkStatus>) async {
        do {
            apply(try await call(client).unwrap().player)
        } catch {
            // Une commande annulée (curseur du volume qui bouge encore) n'est pas une erreur
            if !error.isCancellation { feed.emitError(error.readable) }
        }
    }

    private func unavailable() {
        if let name = device?.name {
            feed.emitError(String(localized: "Pas disponible pendant l'écoute sur \(name)", comment: "Le nom d'un appareil du réseau (enceinte, ampli)"))
        } else {
            feed.emitError(String(localized: "Pas disponible pendant l'écoute sur un appareil du réseau"))
        }
    }

    /// Lance `order` sur l'appareil à partir de `index` ; lève l'erreur du serveur s'il refuse.
    private func start(_ order: [Track], at index: Int, position: Double, play: Bool) async throws {
        var st = try await client.networkPlay(NetworkPlayRequest(trackIds: order.map(\.id), start: index)).unwrap().player
        // La file locale ne change qu'une fois acceptée : elle reste celle du serveur
        tracks = order
        queuePaths = st.queue
        refetching = nil
        // Reprendre à la seconde près ; l'appareil vient de démarrer, il peut refuser un instant
        if position > 3, let s = try? await client.networkSeek(NetworkSeekRequest(seconds: position)).unwrap().player { st = s }
        if !play, let s = try? await client.networkToggle().unwrap().player { st = s }
        apply(st)
    }

    // MARK: État

    /// L'état de l'appareil, vu par l'interface (comme celui du lecteur de l'iPhone).
    private func apply(_ st: NetworkPlayerStatus) {
        guard st.device != nil else {
            // Quelqu'un d'autre a repris la main : retour à l'iPhone, en pause
            leave()
            onLeft?()
            return
        }
        if st.queue != queuePaths {
            let same = st.queue.count == tracks.count && zip(st.queue, tracks).allSatisfy { p, t in p == t.path || p.hasSuffix(t.path) }
            if same {
                queuePaths = st.queue
            } else if refetching != st.queue {
                // La file a changé ailleurs (bureau, autre appareil) : retrouver ses morceaux. Les
                // chemins ne sont notés qu'une fois les morceaux trouvés : un échec se retente au
                // prochain état reçu.
                let paths = st.queue
                refetching = paths
                Task { [weak self] in
                    guard let self else { return }
                    let found = try? await self.repository.tracksInOrder(paths, bySuffix: true)
                    // Une file envoyée d'ici entre-temps, ou l'écoute revenue sur l'iPhone : cette
                    // recherche est dépassée, elle ne doit rien écraser
                    guard self.refetching == paths else { return }
                    self.refetching = nil
                    guard let found, self.active else { return }
                    // Un morceau sorti de la bibliothèque manque : on garde ce qu'on a, sans redemander sans fin
                    self.tracks = found
                    self.queuePaths = paths
                    self.apply(st)
                }
            }
        }
        let queue = tracks
        let index = min(max(st.index, 0), max(queue.count - 1, 0))
        let current = queue.indices.contains(index) ? queue[index] : nil
        let duration = st.duration > 0 ? st.duration : (current?.duration ?? 0)
        // Sondé chaque seconde : la suite et le passé ne se recalculent que si la file ou le morceau changent
        let around: Around
        if let last = lastAround, last.version == tracksVersion, last.index == index {
            around = last.around
        } else {
            around = Around(queue: queue, index: index)
            lastAround = (tracksVersion, index, around)
            orderVersion = Versions.next()
        }
        // Avant `publish` : « À l'écoute » y lit la position
        if feed.clock.position != st.position { feed.clock.position = st.position }
        feed.publish(FeedState(
            current: current,
            isPlaying: st.playing && !st.paused,
            isBuffering: false,
            duration: duration,
            queue: queue,
            queueVersion: tracksVersion,
            index: index,
            shuffle: false,
            repeatMode: .off,
            hasNext: index < queue.count - 1,
            upNext: around.upNext,
            played: around.played,
            orderVersion: orderVersion
        ))
        if let v = st.volume, volumeJob == nil { volume = v }
    }

    /// La position avance d'elle-même à ce rythme (en secondes)…
    private static let tick: Double = 0.25
    /// … et l'état de l'appareil est relu tous les `ticksPerPoll` tics (chaque seconde).
    private static let ticksPerPoll = 4

    /// Une fois par seconde, l'état de l'appareil ; entre deux, la position avance d'elle-même.
    private func startPoll() {
        poll?.cancel()
        poll = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled, let self, self.active {
                if tick % Self.ticksPerPoll == 0 {
                    if let st = try? await self.client.networkStatus().unwrap().player, self.active, !Task.isCancelled { self.apply(st) }
                } else if self.feed.isPlaying {
                    let d = self.feed.duration
                    self.feed.clock.position = min(self.feed.clock.position + Self.tick, d > 0 ? d : .greatestFiniteMagnitude)
                }
                tick += 1
                try? await Task.sleep(for: .seconds(Self.tick))
            }
        }
    }
}
