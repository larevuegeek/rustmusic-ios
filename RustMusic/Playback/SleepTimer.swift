import Foundation
import Observation

/// Minuterie de sommeil : une heure d'arrêt (avec fondu), ou la fin du morceau en cours.
nonisolated enum SleepTimer: Hashable, Sendable {
    /// `total` : durée choisie (ajouts compris), pour l'anneau du bouton.
    case at(endsAt: Date, total: TimeInterval)
    case endOfTrack
}

/// La minuterie de sommeil, sur cet iPhone (`local`) comme sur un appareil du réseau (`remote`).
/// La sortie se décide à l'échéance, pas au départ : l'écoute a pu changer d'appareil entre-temps.
@Observable
final class SleepTimerController {
    private(set) var timer: SleepTimer?

    @ObservationIgnored private let local: LocalOutput
    @ObservationIgnored private let remote: RemoteOutput
    /// L'état publié (morceau, position, durée), pour suivre un appareil du réseau.
    @ObservationIgnored private unowned let feed: Player
    @ObservationIgnored private var job: Task<Void, Never>?

    /// Durée du fondu avant l'arrêt.
    static let fade: TimeInterval = 30
    /// Le fondu baisse le volume en autant de paliers.
    private static let fadeSteps = 30
    /// « Fin du morceau » sur un appareil du réseau : la pause part un peu avant la fin (la
    /// position n'est qu'estimée entre deux états reçus), vérifiée à ce rythme.
    private static let endOfTrackMargin: Double = 0.4
    private static let endOfTrackPoll: Duration = .milliseconds(250)

    init(local: LocalOutput, remote: RemoteOutput, feed: Player) {
        self.local = local
        self.remote = remote
        self.feed = feed
    }

    /// « Fin du morceau » est programmée.
    var isEndOfTrack: Bool { timer == .endOfTrack }

    /// Arrêter dans `minutes` : le volume baisse doucement les 30 dernières secondes, puis pause.
    func sleepIn(minutes: Int) {
        let total = TimeInterval(minutes * 60)
        sleepUntil(Date().addingTimeInterval(total), total: total)
    }

    /// Repousser l'arrêt (ou le programmer dans `minutes` s'il n'y en a pas).
    func extend(minutes: Int) {
        guard case .at(let endsAt, let total) = timer else {
            sleepIn(minutes: minutes)
            return
        }
        let (newEnd, newTotal) = Self.extended(endsAt: endsAt, total: total, by: minutes, now: Date())
        sleepUntil(newEnd, total: newTotal)
    }

    /// La nouvelle échéance et la durée de l'anneau : l'échéance repoussée, l'anneau jamais plus
    /// court qu'avant.
    nonisolated static func extended(endsAt: Date, total: TimeInterval, by minutes: Int, now: Date) -> (Date, TimeInterval) {
        let add = TimeInterval(minutes * 60)
        return (endsAt.addingTimeInterval(add), max(endsAt.timeIntervalSince(now) + add, total))
    }

    /// Le fondu ne vaut que pour l'iPhone.
    private func sleepUntil(_ endsAt: Date, total: TimeInterval) {
        cancel()
        timer = .at(endsAt: endsAt, total: total)
        job = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(endsAt.timeIntervalSinceNow - Self.fade, 0)))
            guard let self, !Task.isCancelled else { return }
            if !self.remote.active {
                let steps = Self.fadeSteps
                let left = max(endsAt.timeIntervalSinceNow, 0)
                for i in 1 ... steps {
                    // Passé sur un appareil du réseau pendant le fondu : l'iPhone retrouve son volume
                    if self.remote.active {
                        self.local.userVolume = 1
                        break
                    }
                    self.local.userVolume = 1 - Float(i) / Float(steps)
                    try? await Task.sleep(for: .seconds(left / Double(steps)))
                    if Task.isCancelled { return }
                }
            }
            try? await Task.sleep(for: .seconds(max(endsAt.timeIntervalSinceNow, 0)))
            if Task.isCancelled { return }
            if self.remote.active {
                await self.remote.pauseIfPlaying()
                // Une autre minuterie a pu être lancée pendant l'envoi : c'est elle qui compte
                if Task.isCancelled { return }
            } else {
                self.local.pause()
                self.local.userVolume = 1
            }
            self.timer = nil
            self.job = nil
        }
    }

    /// Mettre en pause à la fin du morceau en cours.
    func atEndOfTrack() {
        cancel()
        timer = .endOfTrack
        if !remote.active {
            local.pauseAtEnd = true
            return
        }
        // Sur un appareil du réseau, le lecteur de cet iPhone est à l'arrêt : on surveille la
        // position et on met en pause juste avant la fin (ou dès que le morceau a changé)
        job = Task { [weak self] in
            guard let self else { return }
            let index = self.feed.index
            while !Task.isCancelled, self.remote.active, self.timer == .endOfTrack {
                let ending = self.feed.duration > 0 && self.feed.clock.position >= self.feed.duration - Self.endOfTrackMargin
                if self.feed.index != index || ending {
                    await self.remote.pauseIfPlaying()
                    break
                }
                try? await Task.sleep(for: Self.endOfTrackPoll)
            }
            if !Task.isCancelled, self.timer == .endOfTrack { self.timer = nil }
        }
    }

    func cancel() {
        job?.cancel()
        job = nil
        let was = timer
        timer = nil
        if local.userVolume < 1 { local.userVolume = 1 }
        if was == .endOfTrack { local.pauseAtEnd = false }
    }
}
