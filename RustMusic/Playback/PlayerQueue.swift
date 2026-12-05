import Foundation

/// Ce qu'on montre au plus de chaque côté du morceau en cours (« À suivre », « Déjà écoutés »).
nonisolated let aroundLimit = 200

/// Ce que devient le morceau en cours quand on retire un titre de la file.
nonisolated enum RemoveOutcome: Sendable, Equatable {
    /// Un autre titre : le morceau en cours ne change pas.
    case kept
    /// Le morceau en cours est parti : on passe à celui qui le suivait (le nouvel index en cours).
    case currentReplaced
    /// Le morceau en cours est parti et rien ne le suivait : la file est au bout (ou vide).
    case ended
}

/// La file de lecture du téléphone, sans le moteur : l'ordre (aléatoire « départ d'abord »), la
/// répétition, ce qui suit et ce qui précède le morceau en cours. Pure, donc testable ; le moteur
/// AVFoundation (`LocalOutput`) la suit.
///
/// Les règles sont celles d'ExoPlayer, que l'app Android suivait : la navigation (« suivant »,
/// « précédent ») traite « répéter un » comme « sans répétition » ; seul l'enchaînement
/// automatique en fin de morceau rejoue le même titre.
nonisolated struct PlayQueue: Sendable {
    private(set) var tracks: [Track] = []
    /// Un identifiant par élément de la file (un même morceau peut y être deux fois).
    private(set) var uids: [UInt64] = []
    private(set) var index = 0
    private(set) var shuffle = false
    var repeatMode: RepeatMode = .off
    private(set) var order = StartFirstShuffleOrder()
    private var nextUID: UInt64 = 1

    init(random: ShuffleRandom = ShuffleRandom()) {
        order = StartFirstShuffleOrder(random: random)
    }

    var count: Int { tracks.count }
    var isEmpty: Bool { tracks.isEmpty }
    var current: Track? { tracks.indices.contains(index) ? tracks[index] : nil }
    var currentUID: UInt64? { uids.indices.contains(index) ? uids[index] : nil }

    func uid(at i: Int) -> UInt64? { uids.indices.contains(i) ? uids[i] : nil }
    func index(of uid: UInt64) -> Int? { uids.firstIndex(of: uid) }

    private mutating func makeUIDs(_ n: Int) -> [UInt64] {
        let out = (0 ..< n).map { nextUID + UInt64($0) }
        nextUID += UInt64(n)
        return out
    }

    // MARK: Changer la file

    /// Une nouvelle file, `start` en cours (et en tête de l'ordre aléatoire).
    mutating func set(_ tracks: [Track], start: Int, shuffle: Bool) {
        self.tracks = tracks
        uids = makeUIDs(tracks.count)
        index = tracks.isEmpty ? 0 : min(max(start, 0), tracks.count - 1)
        order = order.cloneAndSet(count: tracks.count, start: tracks.isEmpty ? nil : index)
        self.shuffle = shuffle
    }

    mutating func clear() {
        tracks = []
        uids = []
        index = 0
        order = order.cloneAndClear()
    }

    /// Insère `new` à l'index `at` de la file (bornée) ; le morceau en cours reste le même.
    mutating func insert(_ new: [Track], at: Int) {
        guard !new.isEmpty else { return }
        let at = min(max(at, 0), tracks.count)
        let wasEmpty = tracks.isEmpty
        tracks.insert(contentsOf: new, at: at)
        uids.insert(contentsOf: makeUIDs(new.count), at: at)
        order = order.cloneAndInsert(at: at, count: new.count)
        if !wasEmpty, at <= index { index += new.count }
    }

    mutating func append(_ new: [Track]) { insert(new, at: tracks.count) }

    /// Retire le titre `i`. Le morceau en cours retiré cède la place à celui qui le suivait dans
    /// l'ordre de lecture (répétition comprise, sauf « répéter un »).
    @discardableResult
    mutating func remove(at i: Int) -> RemoveOutcome {
        guard tracks.indices.contains(i) else { return .kept }
        var outcome = RemoveOutcome.kept
        var following: Int?
        if i == index {
            following = nextIndex(after: i, repeat: repeatMode == .one ? .off : repeatMode)
            if following == i { following = nil }
        }
        tracks.remove(at: i)
        uids.remove(at: i)
        order = order.cloneAndRemove(from: i, to: i + 1)
        if i < index {
            index -= 1
        } else if i == index {
            if let f = following {
                index = f > i ? f - 1 : f
                outcome = .currentReplaced
            } else {
                index = max(min(i, tracks.count - 1), 0)
                outcome = .ended
            }
        }
        return outcome
    }

    /// Déplace le titre `from` à la place du titre `to` (index de la file d'avant le déplacement).
    /// Hors aléatoire, la file elle-même bouge ; en aléatoire, seul l'ordre de lecture bouge (ce
    /// que montre « À suivre »), et la file d'origine se retrouve en coupant l'aléatoire.
    mutating func move(from: Int, to: Int) {
        guard from != to, tracks.indices.contains(from), tracks.indices.contains(to) else { return }
        if shuffle {
            order = order.cloneAndMoveInOrder(from, toPositionOf: to)
            return
        }
        let currentUID = currentUID
        let t = tracks.remove(at: from)
        tracks.insert(t, at: to)
        let u = uids.remove(at: from)
        uids.insert(u, at: to)
        order = order.cloneAndMove(from: from, to: to)
        if let currentUID, let i = uids.firstIndex(of: currentUID) { index = i }
    }

    /// Active ou coupe l'aléatoire : activé, le morceau en cours ouvre un nouvel ordre tiré.
    mutating func setShuffle(_ on: Bool) {
        if on, !tracks.isEmpty { order = order.cloneAndSet(count: tracks.count, start: index) }
        shuffle = on
    }

    /// Le morceau en cours devient le titre `i`.
    mutating func jump(to i: Int) {
        guard tracks.indices.contains(i) else { return }
        index = i
    }

    // MARK: Ordre de lecture

    /// Le titre qui suit `i` dans l'ordre de lecture avec la répétition `mode`.
    func nextIndex(after i: Int, repeat mode: RepeatMode) -> Int? {
        guard tracks.indices.contains(i) else { return nil }
        if mode == .one { return i }
        if shuffle {
            if let n = order.next(i) { return n }
            return mode == .all ? order.first : nil
        }
        if i + 1 < tracks.count { return i + 1 }
        return mode == .all ? 0 : nil
    }

    func previousIndex(before i: Int, repeat mode: RepeatMode) -> Int? {
        guard tracks.indices.contains(i) else { return nil }
        if mode == .one { return i }
        if shuffle {
            if let p = order.previous(i) { return p }
            return mode == .all ? order.last : nil
        }
        if i > 0 { return i - 1 }
        return mode == .all ? tracks.count - 1 : nil
    }

    /// La répétition pour « suivant » et « précédent » : « répéter un » n'y empêche pas d'avancer.
    private var navigationRepeat: RepeatMode { repeatMode == .one ? .off : repeatMode }

    /// Le titre où mène « suivant ».
    var nextForNavigation: Int? { nextIndex(after: index, repeat: navigationRepeat) }
    /// Le titre où mène « précédent ».
    var previousForNavigation: Int? { previousIndex(before: index, repeat: navigationRepeat) }
    /// Le titre qui s'enchaîne à la fin du morceau en cours.
    var nextAutomatic: Int? { nextIndex(after: index, repeat: repeatMode) }

    var hasNext: Bool { nextForNavigation != nil }
    var hasPrevious: Bool { previousForNavigation != nil }

    /// Les index de la file dans l'ordre réel de lecture (aléatoire compris), sans répétition :
    /// ceux qui suivent le morceau en cours (`forward`), ou ceux qui le précèdent, du plus proche
    /// au plus loin ; `limit` au plus.
    func playOrder(forward: Bool, limit: Int = .max) -> [Int] {
        var out: [Int] = []
        guard !tracks.isEmpty else { return out }
        var i = index
        while out.count < limit {
            guard let n = forward ? nextIndex(after: i, repeat: .off) : previousIndex(before: i, repeat: .off) else { break }
            out.append(n)
            i = n
        }
        return out
    }

    /// La suite, dans l'ordre réel de lecture (200 au plus).
    var upNext: [QueueEntry] {
        playOrder(forward: true, limit: aroundLimit).map { QueueEntry(index: $0, track: tracks[$0]) }
    }

    /// Ce qui est déjà passé, du plus ancien au plus récent (200 au plus).
    var played: [QueueEntry] {
        playOrder(forward: false, limit: aroundLimit).reversed().map { QueueEntry(index: $0, track: tracks[$0]) }
    }
}

/// Ce qui suit le morceau `index` de `queue` et ce qui le précède, dans l'ordre de la file (200 au
/// plus de chaque côté) : la file d'un appareil du réseau, qui ne connaît pas l'aléatoire.
nonisolated struct Around: Sendable {
    let queue: [Track]
    let index: Int
    let upNext: [QueueEntry]
    let played: [QueueEntry]

    init(queue: [Track], index: Int) {
        self.queue = queue
        self.index = index
        let next = (index + 1) ..< max(min(queue.count, index + 1 + aroundLimit), index + 1)
        upNext = next.map { QueueEntry(index: $0, track: queue[$0]) }
        let before = max(0, index - aroundLimit) ..< max(min(index, queue.count), 0)
        played = before.map { QueueEntry(index: $0, track: queue[$0]) }
    }
}
