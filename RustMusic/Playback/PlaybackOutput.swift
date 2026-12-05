import AVFoundation
import Foundation

/// Les commandes de lecture, telles que l'interface les donne : sur cet iPhone (`LocalOutput`) ou
/// sur un appareil du réseau (`RemoteOutput`).
protocol PlaybackOutput: AnyObject {
    func play(_ tracks: [Track], startIndex: Int, shuffle: Bool, startPosition: Double) async
    /// Insère `tracks` juste après le morceau en cours.
    func playNext(_ tracks: [Track]) async
    /// Lit `track` tout de suite en l'insérant juste après le morceau en cours : la file est gardée.
    func playNow(_ track: Track) async
    func addToQueue(_ tracks: [Track]) async
    func togglePlay() async
    func next() async
    /// Comme partout : au-delà de 3 s, revenir au début du morceau.
    func previous() async
    func seek(to seconds: Double) async
    func skip(to index: Int) async
    func remove(at index: Int) async
    func move(from: Int, to: Int) async
    func toggleShuffle() async
    func cycleRepeat() async
}

/// L'état publié par la sortie qui joue (cet iPhone ou un appareil du réseau). `queueVersion` et
/// `orderVersion` changent avec la file et l'ordre : la file (des milliers de morceaux) n'est
/// republiée que quand elle a changé, la suite et le passé que quand l'ordre a bougé.
struct FeedState {
    var current: Track?
    var isPlaying: Bool
    var isBuffering: Bool
    var duration: Double
    var queue: [Track]
    var queueVersion: Int
    var index: Int
    var shuffle: Bool
    var repeatMode: RepeatMode
    var hasNext: Bool
    var upNext: [QueueEntry]
    var played: [QueueEntry]
    var orderVersion: Int
}

/// Un numéro qui change à chaque changement de file ou d'ordre, pour toutes les sorties : le
/// lecteur ne republie la file (des milliers de morceaux) que quand il a changé.
enum Versions {
    private static var counter = 0
    static func next() -> Int {
        counter += 1
        return counter
    }
}

/// Pourquoi un morceau n'a pas pu se lire.
nonisolated enum PlaybackFailureKind: Equatable, Sendable {
    /// Pas de réseau, ou serveur injoignable.
    case network
    /// Le serveur a refusé le flux (erreur HTTP).
    case refused
    /// Format que l'iPhone ne sait pas lire.
    case unsupported
    case other

    /// Réseau, refus du serveur, format illisible, ou autre : d'après l'erreur du chargeur de flux
    /// d'abord (la plus précise), puis l'état du réseau, puis l'erreur d'AVFoundation et ses causes.
    static func classify(error: Error?, loaderError: Error?, offline: Bool) -> PlaybackFailureKind {
        if let loaderError {
            if loaderError.isNetwork { return .network }
            if case StreamLoaderError.http = loaderError { return .refused }
        }
        if offline { return .network }
        var e: NSError? = error as NSError?
        while let n = e {
            if n.domain == NSURLErrorDomain { return .network }
            if n.domain == AVFoundationErrorDomain {
                switch AVError.Code(rawValue: n.code) {
                case .fileFormatNotRecognized, .decoderNotFound, .decodeFailed, .failedToParse, .decoderTemporarilyUnavailable:
                    return .unsupported
                case .serverIncorrectlyConfigured, .contentIsNotAuthorized, .noLongerPlayable:
                    return .refused
                default:
                    break
                }
            }
            e = n.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return .other
    }
}

/// Observe `keyPath` de `object` ; `handler` s'exécute sur le fil principal, après coup (l'état
/// relu à ce moment-là est cohérent, même si l'objet a changé plusieurs fois entre-temps).
nonisolated func observeOnMain<Root: NSObject, Value>(
    _ object: Root, _ keyPath: KeyPath<Root, Value>, _ handler: @escaping @MainActor @Sendable () -> Void
) -> NSKeyValueObservation {
    object.observe(keyPath, options: [.new]) { _, _ in
        Task { @MainActor in handler() }
    }
}
