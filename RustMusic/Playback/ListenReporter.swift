import Foundation

/// L'historique et le suivi d'écoute (ListenBrainz, Last.fm) des morceaux joués sur cet iPhone :
/// le début d'une écoute (« en cours »), puis l'écoute comptée.
final class ListenReporter {
    private let repository: Repository

    private var startedFor: String?
    private var reportedFor: String?
    /// Début de l'écoute en cours (secondes Unix), pour le suivi d'écoute.
    private var startedAt = Int64(Date().timeIntervalSince1970)
    /// Morceau chargé mais pas encore joué (reprise en pause au lancement) : écoute pas encore signalée.
    private var startPending = false

    init(repository: Repository) {
        self.repository = repository
    }

    /// L'état du lecteur a changé : un autre morceau, ou le début réel de son écoute.
    func onState(current: Track?, isPlaying: Bool) {
        if let current, current.id != startedFor {
            startedFor = current.id
            reportedFor = nil
            // Historique et suivi d'écoute seulement quand le morceau joue vraiment (pas la reprise
            // en pause au lancement, qui compterait une écoute de plus)
            startPending = true
        }
        if isPlaying, startPending, let current {
            startPending = false
            startedAt = Int64(Date().timeIntervalSince1970)
            let repository = repository
            Task { await repository.reportStarted(current) }
            Task { await repository.scrobbleNowPlaying(current) }
        }
    }

    /// Une écoute compte à la moitié du morceau ou après 4 minutes (comme un scrobble).
    func onProgress(track: Track?, position: Double, duration: Double) {
        guard let track, reportedFor != track.id, duration > 0 else { return }
        if Self.counts(position: position, duration: duration) {
            reportedFor = track.id
            let started = startedAt
            let repository = repository
            Task { await repository.reportPlayed(track) }
            Task { await repository.scrobbleListen(track, startedAt: started) }
        }
    }

    nonisolated static func counts(position: Double, duration: Double) -> Bool {
        duration > 0 && (position >= duration / 2 || position >= 240)
    }
}
