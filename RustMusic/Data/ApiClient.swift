import Foundation
import os

/// Formats qu'AVFoundation décode sur tous les iPhone : le reste est converti en FLAC par le serveur.
nonisolated let supportedCodecs = "flac,mp3,aac,alac,wav"

nonisolated enum HTTPMethod: String, Sendable { case get = "GET", post = "POST", put = "PUT", delete = "DELETE" }

/// Client HTTP partagé (API, pochettes, flux audio).
///
/// Chaque requête part vers le serveur de la session du moment. Le jeton d'accès (15 min) est
/// renouvelé sur un 401 avec le refresh token, qui tourne à chaque renouvellement. Hors ligne, une
/// page de l'API déjà vue est resservie depuis le cache disque plutôt qu'un écran d'erreur.
nonisolated final class ApiClient: Sendable {
    let store: SessionStore
    let reach: Reachability

    /// Émis quand la session est révoquée côté serveur : retour à l'écran de connexion.
    let signedOut: AsyncStream<Void>
    private let signedOutContinuation: AsyncStream<Void>.Continuation

    private let session: URLSession
    /// Sans session ni cache : sonder un serveur, renouveler les jetons.
    private let bare: URLSession
    private let refresher = TokenRefresher()
    /// Les réponses de l'API déjà vues, par profil et par adresse (50 Mo au plus, comme Android).
    private let cache: DiskCache

    /// Le nom montré dans la liste des appareils connectés : « Apple iPhone », « Apple iPad ».
    static let deviceName = "Apple \(deviceModel())"

    static let userAgent: String = {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        return "RustMusic-iOS/\(version)"
    }()

    init(store: SessionStore, reach: Reachability, cacheDir: URL) {
        self.store = store
        self.reach = reach
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.addDemoServer()
        session = URLSession(configuration: config)
        let bareConfig = URLSessionConfiguration.ephemeral
        bareConfig.timeoutIntervalForRequest = 8
        bareConfig.timeoutIntervalForResource = 20
        bareConfig.addDemoServer()
        bare = URLSession(configuration: bareConfig)
        cache = DiskCache(dir: cacheDir.appendingPathComponent("api", isDirectory: true), limit: 50 << 20, trimEvery: 5 << 20)
        (signedOut, signedOutContinuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    }

    /// Le serveur répond-il ? (pour la sonde de `Reachability`)
    @concurrent
    func ping() async -> Bool {
        guard let base = serverURL() else { return false }
        var request = URLRequest(url: base.appending(path: "api/server"))
        request.timeoutInterval = 8
        guard let (_, response) = try? await bare.data(for: request) else { return false }
        return (response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false
    }

    func serverURL() -> URL? {
        store.current.serverUrl.flatMap { URL(string: $0) }
    }

    // MARK: - Requêtes de l'API

    func get<T: Decodable & Sendable>(_ path: String, query: [String: String?] = [:], as: T.Type = T.self) async throws -> Envelope<T> {
        try await send(.get, path, query: query, body: Optional<EmptyBody>.none)
    }

    func post<T: Decodable & Sendable, B: Encodable & Sendable>(_ path: String, _ body: B, as: T.Type = T.self) async throws -> Envelope<T> {
        try await send(.post, path, body: body)
    }

    func post<T: Decodable & Sendable>(_ path: String, as: T.Type = T.self) async throws -> Envelope<T> {
        try await send(.post, path, body: Optional<EmptyBody>.none)
    }

    func put<T: Decodable & Sendable, B: Encodable & Sendable>(_ path: String, _ body: B, as: T.Type = T.self) async throws -> Envelope<T> {
        try await send(.put, path, body: body)
    }

    func delete<T: Decodable & Sendable>(_ path: String, as: T.Type = T.self) async throws -> Envelope<T> {
        try await send(.delete, path, body: Optional<EmptyBody>.none)
    }

    /// Envoie une requête à l'API (préfixe `api/`), avec renouvellement de session et repli hors ligne.
    @concurrent
    func send<T: Decodable & Sendable, B: Encodable & Sendable>(
        _ method: HTTPMethod, _ path: String, query: [String: String?] = [:], body: B?
    ) async throws -> Envelope<T> {
        guard let base = serverURL() else { throw ApiError.invalid(String(localized: "Aucun serveur configuré")) }
        let url = Self.url(base, path, query)
        let bodyData = try body.map { try AppJSON.encode($0) }
        let cacheKey = method == .get && Self.isCachedApi(path) ? "\(store.current.profilId ?? 0)|\(url.absoluteString)" : nil

        // Serveur déjà connu injoignable : le cache tout de suite, plutôt qu'attendre le délai de connexion
        if let cacheKey, reach.isOffline || reach.isServerDown, let cached: Envelope<T> = cachedEnvelope(cacheKey) {
            return cached
        }

        let data: Data
        do {
            data = try await perform(method, url: url, path: path, body: bodyData)
        } catch let error where error.isNetwork {
            if let cacheKey, let cached: Envelope<T> = cachedEnvelope(cacheKey) { return cached }
            throw error
        }
        let envelope = try AppJSON.decode(Envelope<T>.self, from: data)
        if let cacheKey, envelope.valid { cache.write(cacheKey, data) }
        return envelope
    }

    /// La dernière réponse gardée pour cette adresse ; nil si aucune, ou si elle ne se lit plus
    /// (format changé depuis) : la requête part alors au serveur.
    private func cachedEnvelope<T: Decodable & Sendable>(_ key: String) -> Envelope<T>? {
        cache.read(key).flatMap { try? AppJSON.decode(Envelope<T>.self, from: $0) }
    }

    /// La requête elle-même : en-têtes, renouvellement sur 401, erreurs HTTP lisibles.
    private func perform(_ method: HTTPMethod, url: URL, path: String, body: Data?, retried: Bool = false) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        if let body {
            request.httpBody = body
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        let sentToken = authorize(&request)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
            reach.reportSuccess()
        } catch {
            if !error.isCancellation { reach.reportFailure() }
            throw Self.transportError(error)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401, !retried, !Self.isPublicAuth(path) {
            switch await refresher.refresh(client: self, sentToken: sentToken) {
            case .renewed:
                return try await perform(method, url: url, path: path, body: body, retried: true)
            case .rejected:
                throw ApiError.http(401)
            case .failed:
                throw ApiError.unreachable
            }
        }
        if !(200..<300).contains(status) {
            // Le serveur explique souvent son refus dans l'enveloppe
            if let env = try? AppJSON.decode(Envelope<JSONValue>.self, from: data), let message = env.errors.values.first {
                throw ApiError.server(message)
            }
            throw ApiError.http(status)
        }
        return data
    }

    /// Une erreur de transport lisible : une annulation (écran quitté, recherche remplacée) reste
    /// une annulation, jamais affichée ; le reste devient « serveur injoignable ».
    static func transportError(_ error: Error) -> Error {
        if error.isCancellation { return CancellationError() }
        return error is URLError ? ApiError.unreachable : error
    }

    /// Les en-têtes de l'app et de la session ; rend le jeton envoyé.
    @discardableResult
    func authorize(_ request: inout URLRequest) -> String? {
        let s = store.current
        Self.identify(&request)
        guard isOurServer(request.url) else { return nil }
        if let token = s.accessToken { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let profil = s.profilId { request.setValue(String(profil), forHTTPHeaderField: "X-Profil-Id") }
        if let sid = s.sessionId { request.setValue(sid, forHTTPHeaderField: "X-RustMusic-Session") }
        request.setValue(supportedCodecs, forHTTPHeaderField: "X-RustMusic-Codecs")
        return s.accessToken
    }

    /// Qui appelle : l'application mobile, et le nom de l'appareil (liste des appareils connectés).
    private static func identify(_ request: inout URLRequest) {
        request.setValue("mobile", forHTTPHeaderField: "X-RustMusic-Client")
        request.setValue(deviceName, forHTTPHeaderField: "X-RustMusic-Device")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
    }

    /// Les en-têtes d'une requête vers le serveur (flux audio d'AVPlayer, pochettes).
    func headers(for url: URL) -> [String: String] {
        var request = URLRequest(url: url)
        authorize(&request)
        return request.allHTTPHeaderFields ?? [:]
    }

    func isOurServer(_ url: URL?) -> Bool {
        guard let url, let base = serverURL() else { return false }
        return url.host() == base.host() && url.port == base.port
    }

    // MARK: - Renouvellement de session

    enum RefreshResult: Sendable { case renewed, rejected, failed }

    /// Renouvelle la session. Seul un refus explicite du serveur (400, 401, 403) y met fin, et
    /// prévient alors `signedOut` (une seule fois, quel que soit le nombre de requêtes en attente) ;
    /// une coupure, un délai dépassé ou une erreur 5xx/429 laissent les jetons en place.
    ///
    /// La réponse ne touche aux jetons que s'ils n'ont pas changé pendant la requête : une
    /// déconnexion ou une nouvelle connexion faite entre-temps ne doit pas être défaite.
    fileprivate func refreshSession() async -> RefreshResult {
        guard let base = serverURL() else { return .failed }
        // Plus de refresh token : la session est déjà close, rien à annoncer
        guard let refresh = store.current.refreshToken else { return .rejected }
        var request = URLRequest(url: base.appending(path: "api/auth/refresh"))
        request.httpMethod = "POST"
        request.httpBody = try? AppJSON.encode(RefreshRequest(refreshToken: refresh))
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        Self.identify(&request)
        guard let (data, response) = try? await bare.data(for: request) else { return .failed }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if [400, 401, 403].contains(status) {
            let ended = store.updateFromAnyThread { s -> Bool in
                guard s.refreshToken == refresh else { return false }
                s.accessToken = nil
                s.refreshToken = nil
                return true
            }
            if ended { signedOutContinuation.yield() }
            return ended ? .rejected : afterConcurrentChange()
        }
        guard (200..<300).contains(status),
              let fresh = (try? AppJSON.decode(Envelope<AppSession>.self, from: data))?.data
        else { return .failed }
        let renewed = store.updateFromAnyThread { s -> Bool in
            guard s.refreshToken == refresh else { return false }
            s.accessToken = fresh.accessToken
            s.refreshToken = fresh.refreshToken
            s.sessionId = fresh.sessionId ?? s.sessionId
            return true
        }
        return renewed ? .renewed : afterConcurrentChange()
    }

    /// Les jetons ont changé pendant le renouvellement : rejouer avec ceux d'une nouvelle
    /// connexion, ou s'arrêter là après une déconnexion.
    private func afterConcurrentChange() -> RefreshResult {
        store.current.refreshToken == nil ? .rejected : .renewed
    }

    /// S'assure d'un jeton d'accès valide avant de confier une adresse à AVPlayer (qui ne sait pas
    /// le renouveler) : renouvelé s'il a plus de 10 minutes.
    func freshToken() async {
        guard store.current.refreshToken != nil else { return }
        if let issued = refresher.issuedAt, Date().timeIntervalSince(issued) < 600 { return }
        _ = await refresher.refresh(client: self, sentToken: store.current.accessToken)
    }

    // MARK: - Serveur

    /// Vérifie qu'une adresse répond comme un serveur RustMusic ; renvoie l'adresse normalisée.
    @concurrent
    func probe(_ raw: String) async throws -> (String, ServerInfo) {
        var lastError: Error = ApiError.invalid(String(localized: "Adresse invalide", comment: "Adresse du serveur"))
        for candidate in Self.normalizeCandidates(raw) {
            guard let url = URL(string: candidate) else { continue }
            do {
                let (data, response) = try await bare.data(from: url.appending(path: "api/server"))
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard (200..<300).contains(status) else { throw ApiError.invalid(String(localized: "Réponse HTTP \(status)", comment: "Le code de statut HTTP")) }
                guard let info = (try? AppJSON.decode(Envelope<ServerInfo>.self, from: data))?.data else {
                    throw ApiError.invalid(String(localized: "Réponse inattendue"))
                }
                if let product = info.product, product != "rustmusic-server" {
                    throw ApiError.invalid(String(localized: "Ce n'est pas un serveur RustMusic"))
                }
                return (candidate.trimmingTrailing("/"), info)
            } catch {
                if error.isCancellation { throw CancellationError() }
                lastError = Self.transportError(error)
            }
        }
        throw lastError
    }

    static func normalizeCandidates(_ raw: String) -> [String] {
        let input = raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingTrailing("/")
        if input.hasPrefix("http://") || input.hasPrefix("https://") { return [input] }
        let host = input.split(separator: "/", maxSplits: 1).first.map(String.init) ?? input
        let hasPort = host.range(of: #":\d+$"#, options: .regularExpression) != nil
        return hasPort ? ["http://\(input)", "https://\(input)"] : ["https://\(input)", "http://\(input):3000", "http://\(input)"]
    }

    // MARK: - Adresses de flux et d'images

    func coverURL(_ path: String?, full: Bool = false) -> URL? {
        guard let path, !path.trimmingCharacters(in: .whitespaces).isEmpty, let base = serverURL() else { return nil }
        var items = [URLQueryItem(name: "path", value: path)]
        if !full { items.append(URLQueryItem(name: "size", value: "thumb")) }
        return base.appending(path: "api/covers").appending(queryItems: items)
    }

    func streamURL(trackId: String, quality: StreamQuality) -> URL? {
        guard let base = serverURL() else { return nil }
        var items: [URLQueryItem] = []
        if let profil = store.current.profilId { items.append(URLQueryItem(name: "profil", value: String(profil))) }
        items.append(URLQueryItem(name: "codecs", value: supportedCodecs))
        if let bitrate = quality.bitrate {
            items.append(URLQueryItem(name: "format", value: "aac"))
            items.append(URLQueryItem(name: "bitrate", value: String(bitrate)))
        } else {
            items.append(URLQueryItem(name: "format", value: "auto"))
        }
        return base.appending(path: "api/stream/\(trackId)").appending(queryItems: items)
    }

    /// Les réponses gardées pour le hors ligne (à vider à la déconnexion ; ne bloque pas l'appelant).
    func clearCache() { cache.clear() }

    // MARK: - Outils

    private static func url(_ base: URL, _ path: String, _ query: [String: String?]) -> URL {
        var url = base.appending(path: path)
        let items = query.compactMap { k, v in v.map { URLQueryItem(name: k, value: $0) } }.sorted { $0.name < $1.name }
        if !items.isEmpty { url = url.appending(queryItems: items) }
        return url
    }

    /// Ce que le cache garde : les réponses de l'API, jamais les flux, les pochettes ni l'état
    /// d'un lecteur du réseau (qui change sans cesse).
    private static func isCachedApi(_ path: String) -> Bool {
        let p = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return p.hasPrefix("api/") && !p.hasPrefix("api/stream") && !p.hasPrefix("api/covers")
            && !p.hasPrefix("api/auth") && !p.hasPrefix("api/network")
    }

    /// « iPhone », « iPad » : lu sans `UIDevice` (réservé au fil principal) car le premier usage
    /// peut venir d'une requête, hors du fil principal. Le simulateur annonce le modèle qu'il
    /// imite ; une app iPad sur Mac se présente en iPad, comme le dirait `UIDevice.model`.
    private static func deviceModel() -> String {
        if ProcessInfo.processInfo.isiOSAppOnMac { return "iPad" }
        let identifier = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? machineIdentifier()
        if identifier.hasPrefix("iPad") { return "iPad" }
        if identifier.hasPrefix("iPod") { return "iPod touch" }
        return "iPhone"
    }

    /// L'identifiant du matériel (« iPhone17,1 »).
    private static func machineIdentifier() -> String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    /// Routes de `/api/auth/` ouvertes sans session : jamais de renouvellement sur leur 401.
    private static func isPublicAuth(_ path: String) -> Bool {
        let p = path.trimmingTrailing("/")
        return ["login", "refresh", "logout", "2fa/verify", "pairing/claim", "password/forgot", "password/reset"]
            .contains { p.hasSuffix("api/auth/\($0)") }
    }
}

/// Un seul renouvellement à la fois : les requêtes qui reçoivent un 401 en même temps attendent
/// le même, puis rejouent avec le nouveau jeton.
actor TokenRefresher {
    private var inFlight: Task<ApiClient.RefreshResult, Never>?
    private let issued = OSAllocatedUnfairLock<Date?>(initialState: nil)

    nonisolated var issuedAt: Date? { issued.withLock { $0 } }

    func refresh(client: ApiClient, sentToken: String?) async -> ApiClient.RefreshResult {
        // Un autre appel a déjà renouvelé la session : rejouer avec le nouveau jeton
        if let current = client.store.current.accessToken, current != sentToken { return .renewed }
        if let inFlight { return await inFlight.value }
        let task = Task { await client.refreshSession() }
        inFlight = task
        let result = await task.value
        inFlight = nil
        if result == .renewed { issued.withLock { $0 = Date() } }
        return result
    }
}

nonisolated extension String {
    func trimmingTrailing(_ char: Character) -> String {
        var s = self
        while s.last == char { s.removeLast() }
        return s
    }
}
