import Foundation
import Network
import Observation
import os

nonisolated enum Reach: Sendable { case online, noNetwork, serverDown }

/// L'iPhone a-t-il du réseau, et le serveur répond-il ? Les requêtes vers le serveur signalent
/// leurs réussites et leurs échecs ; tant que le serveur ne répond pas, on le sonde (de plus en
/// plus espacé, jusqu'à 30 s) et `reconnections` augmente quand il revient, pour que les écrans
/// en erreur se rechargent seuls.
@Observable
final class Reachability {
    private(set) var state: Reach = .online
    /// Augmente à chaque retour du serveur (à observer avec `onChange`).
    private(set) var reconnections = 0

    /// Sonde du serveur (posée par le client HTTP).
    @ObservationIgnored var ping: (@Sendable () async -> Bool)?

    /// L'état lu de n'importe quel fil (requêtes du client HTTP) ; `state` en est le reflet observé.
    @ObservationIgnored private let flags = OSAllocatedUnfairLock(initialState: Flags())
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var probe: Task<Void, Never>?
    /// Numéro de la sonde en cours : une sonde remplacée ne touche plus à rien, même si sa
    /// requête aboutit après coup.
    @ObservationIgnored private var probeGeneration = 0

    private struct Flags { var network = true; var serverDown = false; var expensive = false }

    /// Attente avant la première sonde après un échec, puis plafond de l'attente entre deux sondes.
    private static let firstProbeDelayMs = 3_000
    private static let maxProbeDelayMs = 30_000

    init() {
        // Sur le fil principal : les changements de réseau y arrivent dans l'ordre
        monitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            let expensive = path.isExpensive || path.isConstrained
            MainActor.assumeIsolated { self?.onPath(available: available, expensive: expensive) }
        }
        monitor.start(queue: .main)
    }

    deinit { monitor.cancel() }

    nonisolated var isOffline: Bool { flags.withLock { !$0.network } }

    /// Du réseau, mais le serveur ne répond plus (en attendant que la sonde le retrouve).
    nonisolated var isServerDown: Bool { flags.withLock { $0.network && $0.serverDown } }

    /// Réseau limité (cellulaire, ou point d'accès « données limitées ») : qualité d'écoute
    /// « mobile ». Lisible de n'importe quel fil.
    nonisolated var expensiveNetwork: Bool { flags.withLock { $0.expensive } }

    private func onPath(available: Bool, expensive: Bool) {
        let (wasOffline, serverDown) = flags.withLock { f -> (Bool, Bool) in
            let was = !f.network
            f.network = available
            f.expensive = expensive
            return (was, f.serverDown)
        }
        update()
        if available && (wasOffline || serverDown) { startProbe(immediate: true) }
    }

    nonisolated func reportSuccess() {
        let changed = flags.withLock { f -> Bool in
            guard f.serverDown else { return false }
            f.serverDown = false
            return true
        }
        if changed { Task { @MainActor in self.update(); self.reconnections += 1 } }
    }

    nonisolated func reportFailure() {
        let changed = flags.withLock { f -> Bool in
            guard f.network, !f.serverDown else { return false }
            f.serverDown = true
            return true
        }
        if changed { Task { @MainActor in self.update(); self.startProbe(immediate: false) } }
    }

    /// Vérifier tout de suite (bouton « Réessayer »).
    func retry() { startProbe(immediate: true) }

    private func update() {
        let f = flags.withLock { $0 }
        let next: Reach = !f.network ? .noNetwork : (f.serverDown ? .serverDown : .online)
        if next != state { state = next }
    }

    /// Sonde le serveur jusqu'à ce qu'il réponde (ou que le réseau tombe). `immediate` : sans
    /// attendre, en remplaçant la sonde en cours, et le retour compte même si le serveur n'était
    /// pas noté injoignable (« Réessayer » recharge les écrans).
    private func startProbe(immediate: Bool) {
        if probe != nil, !immediate { return }
        probe?.cancel()
        probeGeneration += 1
        let generation = probeGeneration
        probe = Task { [weak self] in
            var wait = immediate ? 0 : Self.firstProbeDelayMs
            while true {
                if wait > 0 { try? await Task.sleep(for: .milliseconds(wait)) }
                guard let self, self.probeGeneration == generation else { return }
                guard self.flags.withLock({ $0.network }) else {
                    self.probe = nil
                    return
                }
                let ok = await self.ping?() ?? false
                // Remplacée pendant la requête : la nouvelle sonde décide
                guard self.probeGeneration == generation else { return }
                if ok {
                    let was = self.flags.withLock { f -> Bool in
                        defer { f.serverDown = false }
                        return f.serverDown
                    }
                    self.update()
                    if was || immediate { self.reconnections += 1 }
                    self.probe = nil
                    return
                }
                self.flags.withLock { $0.serverDown = true }
                self.update()
                wait = min(max(wait, 1_500) * 2, Self.maxProbeDelayMs)
            }
        }
    }
}
