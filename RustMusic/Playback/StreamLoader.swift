import AVFoundation
import Foundation
import UniformTypeIdentifiers

/// Les erreurs propres au chargeur de flux.
nonisolated enum StreamLoaderError: Error, Sendable {
    /// Réponse HTTP en erreur (refus du serveur).
    case http(Int)
    /// Flux sans taille connue (conversion à la volée) : AVPlayer doit le lire en direct.
    case needsDirect
}

/// Le chargeur des flux audio, à la place du lecteur HTTP d'AVPlayer (qui ne sait ni renouveler
/// le jeton d'accès de 15 minutes, ni garder ce qu'il a lu).
///
/// AVPlayer reçoit une adresse à schéma maison (`rustmusic-https://…`) : chaque demande d'octets
/// arrive ici. On la sert depuis le cache d'écoute quand on l'a déjà, sinon on télécharge
/// (requêtes HTTP avec plages, en-têtes de session frais) en écrivant dans le cache au fil de
/// l'eau. Un morceau entièrement gardé se lit donc sans réseau, et une réécoute ne retélécharge
/// rien.
///
/// Les morceaux en cours et suivant (`setActive`) se téléchargent jusqu'au bout tant qu'ils le
/// restent ; les autres s'arrêtent dès qu'AVPlayer n'en demande plus rien.
///
/// Tout l'état vit sur `queue` (demandes d'AVFoundation et rappels de URLSession) ; seuls les
/// ensembles lus depuis le fil principal (`isDirect`, `lastFailure`) ont un verrou.
nonisolated final class StreamLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let schemePrefix = "rustmusic-"
    private static let hintParameter = "rm_type"

    let queue = DispatchQueue(label: "rustmusic.stream-loader", qos: .userInitiated)
    let cache: AudioCache
    let client: ApiClient
    private(set) var session: URLSession!

    private var resources: [String: StreamResource] = [:]
    private var byTask: [Int: StreamResource] = [:]
    private var active: Set<String> = []

    private let lock = NSLock()
    private var direct: Set<String> = []
    private var failures: [String: Error] = [:]

    init(client: ApiClient, cache: AudioCache) {
        self.client = client
        self.cache = cache
        super.init()
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpMaximumConnectionsPerHost = 4
        config.addDemoServer()
        let delegateQueue = OperationQueue()
        delegateQueue.maxConcurrentOperationCount = 1
        delegateQueue.underlyingQueue = queue
        session = URLSession(configuration: config, delegate: SessionDelegate(self), delegateQueue: delegateQueue)
    }

    // MARK: Adresses

    /// L'adresse à donner à AVPlayer pour `url` (le flux du serveur) ; `typeHint` : le type (UTI)
    /// attendu, si le serveur n'en donne pas d'utile.
    static func assetURL(for url: URL, typeHint: String?) -> URL? {
        guard var c = URLComponents(url: url, resolvingAgainstBaseURL: false), let scheme = c.scheme else { return nil }
        c.scheme = schemePrefix + scheme
        if let typeHint {
            c.queryItems = (c.queryItems ?? []) + [URLQueryItem(name: hintParameter, value: typeHint)]
        }
        return c.url
    }

    /// Le flux du serveur derrière une adresse donnée à AVPlayer, et le type attendu.
    static func networkURL(from assetURL: URL) -> (url: URL, hint: String?)? {
        guard var c = URLComponents(url: assetURL, resolvingAgainstBaseURL: false),
              let scheme = c.scheme, scheme.hasPrefix(schemePrefix) else { return nil }
        c.scheme = String(scheme.dropFirst(schemePrefix.count))
        let hint = c.queryItems?.first { $0.name == hintParameter }?.value
        let rest = c.queryItems?.filter { $0.name != hintParameter }
        c.queryItems = (rest?.isEmpty ?? true) ? nil : rest
        guard let url = c.url else { return nil }
        return (url, hint)
    }

    // MARK: Depuis le lecteur

    /// Ce flux doit-il se lire en direct (sans chargeur ni cache) ?
    func isDirect(_ key: String) -> Bool { lock.withLock { direct.contains(key) } }

    func markDirect(_ key: String) { lock.withLock { _ = direct.insert(key) } }

    /// La dernière erreur de téléchargement de ce flux (réseau, refus du serveur), s'il y en a une.
    func lastFailure(_ key: String) -> Error? { lock.withLock { failures[key] } }

    fileprivate func recordFailure(_ key: String, _ error: Error?) {
        lock.withLock { failures[key] = error }
    }

    /// Les flux à télécharger jusqu'au bout (le morceau en cours et le suivant) ; les autres
    /// s'arrêtent dès qu'AVPlayer n'en demande plus rien.
    func setActive(_ keys: Set<String>) {
        queue.async { [self] in
            active = keys
            for (key, r) in resources where !keys.contains(key) && r.idle {
                r.close()
                resources[key] = nil
            }
            for r in resources.values where keys.contains(r.key) { r.schedule() }
        }
    }

    fileprivate func isActive(_ key: String) -> Bool { active.contains(key) }

    fileprivate func register(_ task: URLSessionTask, for resource: StreamResource) {
        byTask[task.taskIdentifier] = resource
    }

    /// Plus rien à faire pour ce flux : on le libère.
    fileprivate func releaseIfIdle(_ r: StreamResource) {
        guard r.idle, !active.contains(r.key), resources[r.key] === r else { return }
        r.close()
        resources[r.key] = nil
    }

    // MARK: AVAssetResourceLoaderDelegate

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        guard let assetURL = loadingRequest.request.url, let (url, hint) = Self.networkURL(from: assetURL) else { return false }
        let key = AudioCache.key(for: url)
        let resource: StreamResource
        if let r = resources[key] {
            resource = r
            resource.url = url
        } else {
            resource = StreamResource(key: key, url: url, hint: hint, loader: self)
            resources[key] = resource
        }
        resource.add(loadingRequest)
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        for r in resources.values where r.has(loadingRequest) {
            r.cancel(loadingRequest)
            releaseIfIdle(r)
        }
    }

    // MARK: URLSession

    fileprivate func didReceive(_ task: URLSessionDataTask, response: URLResponse) -> URLSession.ResponseDisposition {
        guard let r = byTask[task.taskIdentifier] else { return .cancel }
        return r.didReceive(response, task: task)
    }

    fileprivate func didReceive(_ task: URLSessionDataTask, data: Data) {
        byTask[task.taskIdentifier]?.didReceive(data, task: task)
    }

    fileprivate func didComplete(_ task: URLSessionTask, error: Error?) {
        guard let r = byTask.removeValue(forKey: task.taskIdentifier) else { return }
        r.didComplete(task, error: error)
        releaseIfIdle(r)
    }

    // MARK: Types de contenu

    /// Le type (UTI) qu'attend AVFoundation pour un type MIME du serveur.
    static func uti(mime: String?) -> String? {
        guard let mime = mime?.split(separator: ";").first?.trimmingCharacters(in: .whitespaces).lowercased(), !mime.isEmpty else {
            return nil
        }
        switch mime {
        case "audio/flac", "audio/x-flac": return "org.xiph.flac"
        case "audio/mpeg", "audio/mp3", "audio/mpeg3", "audio/x-mpeg", "audio/x-mp3": return "public.mp3"
        case "audio/mp4", "audio/m4a", "audio/x-m4a", "audio/mp4a-latm": return "com.apple.m4a-audio"
        case "audio/aac", "audio/x-aac", "audio/aacp": return "public.aac-audio"
        case "audio/wav", "audio/x-wav", "audio/wave", "audio/vnd.wave": return "com.microsoft.waveform-audio"
        case "audio/aiff", "audio/x-aiff": return "public.aiff-audio"
        case "application/octet-stream", "binary/octet-stream": return nil
        default: return UTType(mimeType: mime)?.identifier
        }
    }

    /// Le type (UTI) d'un fichier d'extension `ext` (pour deviner, si le serveur ne dit rien).
    static func uti(extension ext: String?) -> String? {
        guard let ext = ext?.lowercased(), !ext.isEmpty else { return nil }
        switch ext {
        case "flac": return "org.xiph.flac"
        case "mp3": return "public.mp3"
        case "m4a", "alac", "mp4": return "com.apple.m4a-audio"
        case "aac": return "public.aac-audio"
        case "wav": return "com.microsoft.waveform-audio"
        case "aif", "aiff": return "public.aiff-audio"
        default: return UTType(filenameExtension: ext)?.identifier
        }
    }

    /// « bytes 0-1023/4096 » → (0, 4096) ; la taille vaut nil si le serveur ne la donne pas (`*`).
    static func parseContentRange(_ value: String?) -> (start: Int64, total: Int64?)? {
        guard let value = value?.trimmingCharacters(in: .whitespaces).lowercased(), value.hasPrefix("bytes") else { return nil }
        let spec = value.dropFirst("bytes".count).trimmingCharacters(in: .whitespaces)
        let parts = spec.split(separator: "/", maxSplits: 1)
        guard parts.count == 2, let dash = parts[0].firstIndex(of: "-"), let start = Int64(parts[0][..<dash]) else { return nil }
        return (start, Int64(parts[1]))
    }
}

/// Relaie les rappels de URLSession au chargeur (sans le retenir : la session retient son délégué).
private nonisolated final class SessionDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    weak var loader: StreamLoader?

    init(_ loader: StreamLoader) { self.loader = loader }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        completionHandler(loader?.didReceive(dataTask, response: response) ?? .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        loader?.didReceive(dataTask, data: data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        loader?.didComplete(task, error: error)
    }
}

/// Un flux en cours de lecture : ses demandes d'AVFoundation, son téléchargement, sa part du cache.
/// Ne vit que sur la file du chargeur.
private nonisolated final class StreamResource: @unchecked Sendable {
    let key: String
    var url: URL
    let hint: String?
    unowned let loader: StreamLoader
    private var meta: AudioCache.Meta
    private var handle: FileHandle?
    private var pending: [AVAssetResourceLoadingRequest] = []

    private var task: URLSessionDataTask?
    /// L'octet demandé au serveur, et celui où s'écrit la suite reçue.
    private var requestedOffset: Int64 = 0
    private var writeOffset: Int64 = 0
    private var lastPersist: Int64 = 0
    /// En attente d'un jeton frais avant de partir.
    private var starting = false
    /// Change à chaque départ : un départ remplacé n'aboutit pas.
    private var generation = 0
    private var authRetried = false
    private var servePassScheduled = false
    private var closed = false
    /// Après un échec, on ne complète plus le fichier de soi-même (hors ligne, cela tournerait en
    /// boucle) : seule une nouvelle demande d'AVFoundation relance un téléchargement.
    private var suspended = false

    /// Au-delà, servir une demande d'un coup retiendrait trop de mémoire : on la sert par morceaux.
    private static let chunk: Int64 = 512 * 1024
    /// Une demande un peu plus loin que le téléchargement en cours l'attend plutôt que de relancer.
    private static let lookahead: Int64 = 1024 * 1024

    init(key: String, url: URL, hint: String?, loader: StreamLoader) {
        self.key = key
        self.url = url
        self.hint = hint
        self.loader = loader
        meta = loader.cache.open(key)
        lastPersist = meta.ranges.total
    }

    /// Plus aucune demande ni téléchargement.
    var idle: Bool { pending.isEmpty && task == nil && !starting }

    func has(_ r: AVAssetResourceLoadingRequest) -> Bool { pending.contains { $0 === r } }

    func add(_ r: AVAssetResourceLoadingRequest) {
        pending.append(r)
        suspended = false
        process()
    }

    func cancel(_ r: AVAssetResourceLoadingRequest) {
        pending.removeAll { $0 === r }
        if pending.isEmpty, !loader.isActive(key) { stopTask() }
    }

    func close() {
        closed = true
        generation += 1
        stopTask()
        for r in pending where !r.isFinished && !r.isCancelled { r.finishLoading(with: CancellationError()) }
        pending = []
        try? handle?.close()
        handle = nil
        loader.cache.close(meta)
    }

    private func stopTask() {
        task?.cancel()
        task = nil
        starting = false
        generation += 1
    }

    // MARK: Servir AVFoundation

    /// Répond à ce qui peut l'être (type et taille, octets déjà gardés), puis relance le
    /// téléchargement si une demande attend des octets absents.
    func process() {
        var remaining: [AVAssetResourceLoadingRequest] = []
        var more = false
        for r in pending {
            if r.isCancelled || r.isFinished { continue }
            if let info = r.contentInformationRequest {
                guard let length = meta.length, let type = meta.contentType ?? hint else {
                    remaining.append(r)
                    continue
                }
                info.contentType = type
                info.contentLength = length
                info.isByteRangeAccessSupported = true
            }
            guard let data = r.dataRequest else {
                r.finishLoading()
                continue
            }
            let (done, available) = serve(data)
            if done {
                r.finishLoading()
            } else {
                remaining.append(r)
                more = more || available
            }
        }
        pending = remaining
        // Le reste de ce qui est déjà là, au prochain tour (une demande annulée entre-temps s'arrête)
        if more, !servePassScheduled {
            servePassScheduled = true
            loader.queue.async { [self] in
                servePassScheduled = false
                if !closed { process() }
            }
        }
        schedule()
    }

    /// Sert une part de `request` depuis le fichier ; rend (finie, encore des octets disponibles).
    private func serve(_ request: AVAssetResourceLoadingDataRequest) -> (Bool, Bool) {
        let start = request.currentOffset
        var end = request.requestsAllDataToEndOfResource ? Int64.max : request.requestedOffset + Int64(request.requestedLength)
        if let length = meta.length { end = min(end, length) }
        if start >= end { return (true, false) }
        let available = min(meta.ranges.contiguousEnd(from: start), end)
        guard available > start else { return (false, false) }
        let count = min(available - start, Self.chunk)
        guard let data = read(at: start, count: Int(count)), !data.isEmpty else {
            // La fiche promet des octets que le fichier n'a plus (effacé hors de l'app) : sans
            // cela, la demande attendrait sans fin ; on repart de rien et on retélécharge
            resetFile()
            return (false, false)
        }
        request.respond(with: data)
        let now = start + Int64(data.count)
        return (now >= end, now < available)
    }

    /// Le premier octet qui manque à la demande la plus récente (celle d'un saut, d'habitude).
    private func neededOffset() -> Int64? {
        for r in pending.reversed() {
            if r.contentInformationRequest != nil, meta.length == nil { return 0 }
            guard let d = r.dataRequest else { continue }
            var end = d.requestsAllDataToEndOfResource ? Int64.max : d.requestedOffset + Int64(d.requestedLength)
            if let length = meta.length { end = min(end, length) }
            if d.currentOffset >= end { continue }
            if let missing = meta.ranges.firstMissing(in: d.currentOffset ..< end) { return missing }
        }
        return nil
    }

    /// Décide du téléchargement : vers ce qu'attend AVFoundation d'abord ; sinon, pour un flux en
    /// cours ou suivant, les trous qui restent, pour le garder en entier.
    func schedule() {
        guard !closed else { return }
        if let needed = neededOffset() {
            if let length = meta.length, needed >= length { return }
            let canJump = meta.supportsRanges != false
            if starting {
                if !canJump || abs(needed - requestedOffset) <= Self.lookahead { return }
            } else if task != nil {
                // Le téléchargement en cours y arrivera bientôt (ou ne peut pas sauter : on l'attend)
                if !canJump || (needed >= writeOffset && needed <= writeOffset + Self.lookahead) { return }
            }
            start(at: canJump ? needed : 0)
            return
        }
        guard task == nil, !starting, !suspended, loader.isActive(key), let length = meta.length, length > 0,
              let gap = meta.ranges.firstMissing(in: 0 ..< length) else { return }
        // Sans plages côté serveur, seul un départ du début est possible
        if meta.supportsRanges == false, gap != 0, meta.ranges.total > 0 { return }
        start(at: gap)
    }

    private func start(at offset: Int64) {
        task?.cancel()
        task = nil
        generation += 1
        let gen = generation
        starting = true
        requestedOffset = offset
        let url = url
        let client = loader.client
        Task { [self] in
            // AVPlayer ne renouvelle pas le jeton : on s'assure d'en avoir un frais à chaque requête
            if !client.reach.isOffline { await client.freshToken() }
            let headers = client.headers(for: url)
            loader.queue.async { [self] in
                guard gen == generation, !closed else { return }
                starting = false
                var request = URLRequest(url: url)
                for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
                request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
                request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
                let t = loader.session.dataTask(with: request)
                task = t
                writeOffset = offset
                loader.register(t, for: self)
                t.resume()
            }
        }
    }

    // MARK: Réponses du serveur

    func didReceive(_ response: URLResponse, task t: URLSessionDataTask) -> URLSession.ResponseDisposition {
        guard t === task else { return .cancel }
        guard let http = response as? HTTPURLResponse else {
            fail(URLError(.badServerResponse))
            return .cancel
        }
        let status = http.statusCode
        if status == 401, !authRetried {
            // Jeton refusé : la session se renouvelle (via une requête de l'API), puis on réessaie
            authRetried = true
            task = nil
            renewAndRestart(at: requestedOffset)
            return .cancel
        }
        if status == 416, let length = meta.length, requestedOffset >= length {
            task = nil
            process()
            return .cancel
        }
        guard status == 200 || status == 206 else {
            fail(StreamLoaderError.http(status))
            return .cancel
        }
        authRetried = false
        loader.recordFailure(key, nil)

        var total: Int64?
        if status == 206 {
            meta.supportsRanges = true
            let range = StreamLoader.parseContentRange(http.value(forHTTPHeaderField: "Content-Range"))
            writeOffset = range?.start ?? requestedOffset
            total = range?.total
        } else {
            // Tout le fichier, depuis le début : le serveur ignore les plages
            writeOffset = 0
            meta.supportsRanges = http.value(forHTTPHeaderField: "Accept-Ranges")?.lowercased().contains("bytes") ?? false
            total = http.expectedContentLength > 0 ? http.expectedContentLength : nil
        }
        if let total {
            if let known = meta.length, known != total { resetFile() }
            meta.length = total
        }
        meta.contentType = StreamLoader.uti(mime: http.mimeType) ?? meta.contentType ?? hint
        guard meta.length != nil else {
            // Conversion à la volée, sans taille : AVFoundation ne la lit pas par ce chemin
            loader.markDirect(key)
            fail(StreamLoaderError.needsDirect)
            return .cancel
        }
        loader.cache.update(meta, persist: true)
        process()
        return .allow
    }

    func didReceive(_ data: Data, task t: URLSessionDataTask) {
        guard t === task, !data.isEmpty else { return }
        guard write(data, at: writeOffset) else {
            stopTask()
            fail(CocoaError(.fileWriteUnknown))
            return
        }
        meta.ranges.insert(writeOffset ..< writeOffset + Int64(data.count))
        writeOffset += Int64(data.count)
        let total = meta.ranges.total
        let persist = total - lastPersist > 4 * 1024 * 1024
        if persist { lastPersist = total }
        loader.cache.update(meta, persist: persist)
        process()
        // Arrivé sur des octets déjà gardés : inutile de les retélécharger
        if task === t, meta.supportsRanges == true, meta.ranges.contiguousEnd(from: writeOffset) > writeOffset + 256 * 1024 {
            stopTask()
            schedule()
        }
    }

    func didComplete(_ t: URLSessionTask, error: Error?) {
        guard t === task else { return }
        task = nil
        if let error {
            if (error as? URLError)?.code == .cancelled { return }
            loader.cache.update(meta, persist: true)
            fail(error)
            return
        }
        if meta.length == nil { meta.length = writeOffset }
        lastPersist = meta.ranges.total
        loader.cache.update(meta, persist: true)
        if meta.isComplete { loader.cache.trim() }
        process()
    }

    /// Les demandes en attente échouent (AVPlayer signale l'erreur au lecteur).
    private func fail(_ error: Error) {
        loader.recordFailure(key, error)
        task = nil
        starting = false
        suspended = true
        generation += 1
        for r in pending where !r.isFinished && !r.isCancelled { r.finishLoading(with: error) }
        pending = []
    }

    private func renewAndRestart(at offset: Int64) {
        generation += 1
        let gen = generation
        starting = true
        let client = loader.client
        Task { [self] in
            _ = try? await client.me()
            loader.queue.async { [self] in
                guard gen == generation, !closed else { return }
                starting = false
                start(at: offset)
            }
        }
    }

    // MARK: Fichier

    private func fileHandle() -> FileHandle? {
        if let handle { return handle }
        let file = loader.cache.dataURL(key)
        let fm = FileManager.default
        try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !fm.fileExists(atPath: file.path) { fm.createFile(atPath: file.path, contents: nil) }
        handle = try? FileHandle(forUpdating: file)
        return handle
    }

    private func read(at offset: Int64, count: Int) -> Data? {
        guard let h = fileHandle() else { return nil }
        do {
            try h.seek(toOffset: UInt64(offset))
            return try h.read(upToCount: count)
        } catch {
            return nil
        }
    }

    private func write(_ data: Data, at offset: Int64) -> Bool {
        guard let h = fileHandle() else { return false }
        do {
            try h.seek(toOffset: UInt64(offset))
            try h.write(contentsOf: data)
            return true
        } catch {
            return false
        }
    }

    private func resetFile() {
        try? handle?.close()
        handle = nil
        loader.cache.reset(&meta)
        lastPersist = 0
    }
}
