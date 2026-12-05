import Foundation
import Network

/// Un serveur RustMusic annoncé sur le réseau local : son nom et son adresse (`http://hôte:port`).
nonisolated struct DiscoveredServer: Hashable, Sendable, Identifiable {
    let name: String
    let url: String
    var id: String { url }
}

/// Serveurs RustMusic annoncés sur le réseau local (Bonjour `_rustmusic._tcp`).
///
/// Émet la liste complète à chaque changement (vide d'abord, dès que la recherche démarre) ;
/// la recherche s'arrête quand on cesse d'écouter le flux. Le nom affiché est celui de
/// l'enregistrement TXT `name` du serveur, sinon le nom du service Bonjour.
nonisolated func discoverServers() -> AsyncStream<[DiscoveredServer]> {
    AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
        let browser = ServerBrowser { continuation.yield($0) }
        continuation.onTermination = { _ in browser.stop() }
        browser.start()
    }
}

/// La recherche elle-même : un `NWBrowser` pour les annonces, puis une connexion éphémère par
/// service pour en connaître l'adresse (IPv4 de préférence : une adresse IPv6 de lien local
/// demande l'interface, que l'URL ne sait pas bien porter).
private nonisolated final class ServerBrowser: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.rustmusic.discovery")
    private let publish: @Sendable ([DiscoveredServer]) -> Void
    private var browser: NWBrowser?
    /// Les serveurs résolus, par nom de service, dans l'ordre de découverte.
    private var found: [(key: String, server: DiscoveredServer)] = []
    private var resolving: [String: NWConnection] = [:]
    private var stopped = false

    init(publish: @escaping @Sendable ([DiscoveredServer]) -> Void) {
        self.publish = publish
    }

    func start() {
        queue.async { [self] in
            let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_rustmusic._tcp", domain: nil), using: .tcp)
            browser.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready, .failed: self.emit()
                default: break
                }
            }
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                self?.update(results)
            }
            self.browser = browser
            browser.start(queue: queue)
        }
    }

    func stop() {
        queue.async { [self] in
            stopped = true
            browser?.cancel()
            browser = nil
            resolving.values.forEach { $0.cancel() }
            resolving.removeAll()
        }
    }

    private func emit() {
        guard !stopped else { return }
        publish(found.map(\.server))
    }

    private func update(_ results: Set<NWBrowser.Result>) {
        var present: Set<String> = []
        for result in results {
            guard case let .service(name, _, _, _) = result.endpoint else { continue }
            present.insert(name)
            var txtName: String?
            if case let .bonjour(txt) = result.metadata, let value = txt["name"], !value.isEmpty { txtName = value }
            let display = txtName ?? name
            if let i = found.firstIndex(where: { $0.key == name }) {
                // Déjà résolu : seul le nom annoncé peut avoir changé
                if found[i].server.name != display {
                    found[i].server = DiscoveredServer(name: display, url: found[i].server.url)
                    emit()
                }
            } else if resolving[name] == nil {
                resolve(name, display: display, endpoint: result.endpoint, ipv4Only: true)
            }
        }
        // Services disparus du réseau
        let before = found.count
        found.removeAll { !present.contains($0.key) }
        for (key, connection) in resolving where !present.contains(key) {
            connection.cancel()
            resolving[key] = nil
        }
        if found.count != before { emit() }
    }

    /// Ouvre une connexion vers le service le temps d'en lire l'adresse, puis la referme.
    private func resolve(_ key: String, display: String, endpoint: NWEndpoint, ipv4Only: Bool) {
        let params = NWParameters.tcp
        if ipv4Only, let ip = params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        let connection = NWConnection(to: endpoint, using: params)
        resolving[key] = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection else { return }
            switch state {
            case .ready:
                if case let .hostPort(host, port)? = connection.currentPath?.remoteEndpoint,
                   let address = Self.format(host) {
                    let server = DiscoveredServer(name: display, url: "http://\(address):\(port.rawValue)")
                    if let i = self.found.firstIndex(where: { $0.key == key }) {
                        self.found[i].server = server
                    } else {
                        self.found.append((key, server))
                    }
                    self.emit()
                }
                self.finish(key, connection)
            case .waiting, .failed:
                self.finish(key, connection)
                // Pas d'IPv4 pour ce serveur : on accepte n'importe quelle adresse
                if ipv4Only, !self.stopped { self.resolve(key, display: display, endpoint: endpoint, ipv4Only: false) }
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    private func finish(_ key: String, _ connection: NWConnection) {
        connection.stateUpdateHandler = nil
        connection.cancel()
        if resolving[key] === connection { resolving[key] = nil }
    }

    private static func format(_ host: NWEndpoint.Host) -> String? {
        switch host {
        case .ipv4(let address):
            return "\(address)"
        case .ipv6(let address):
            // L'URL ne porte pas l'interface (« %en0 ») : on la retire, comme sur Android
            let text = "\(address)".split(separator: "%").first.map(String.init) ?? "\(address)"
            return "[\(text)]"
        case .name(let name, _):
            return name.hasSuffix(".") ? String(name.dropLast()) : name
        @unknown default:
            return nil
        }
    }
}
