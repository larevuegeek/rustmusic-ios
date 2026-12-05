import CryptoKit
import Foundation

/// Des plages d'octets déjà téléchargées, triées et fusionnées.
nonisolated struct ByteRanges: Codable, Sendable, Hashable {
    private(set) var ranges: [Range<Int64>] = []

    init(_ ranges: [Range<Int64>] = []) {
        for r in ranges { insert(r) }
    }

    /// Octets gardés en tout.
    var total: Int64 { ranges.reduce(0) { $0 + ($1.upperBound - $1.lowerBound) } }

    mutating func insert(_ r: Range<Int64>) {
        guard !r.isEmpty else { return }
        var lower = r.lowerBound
        var upper = r.upperBound
        var kept: [Range<Int64>] = []
        kept.reserveCapacity(ranges.count + 1)
        var placed = false
        for x in ranges {
            if x.upperBound < lower {
                kept.append(x)
            } else if x.lowerBound > upper {
                if !placed { kept.append(lower ..< upper); placed = true }
                kept.append(x)
            } else {
                // Chevauche ou touche : fusionner
                lower = min(lower, x.lowerBound)
                upper = max(upper, x.upperBound)
            }
        }
        if !placed { kept.append(lower ..< upper) }
        ranges = kept
    }

    /// La fin de la suite d'octets gardés qui commence à `offset` (`offset` lui-même s'il manque).
    func contiguousEnd(from offset: Int64) -> Int64 {
        for r in ranges where r.lowerBound <= offset && offset < r.upperBound { return r.upperBound }
        return offset
    }

    /// Le premier octet manquant de `range`, ou nil s'il est entièrement gardé.
    func firstMissing(in range: Range<Int64>) -> Int64? {
        guard !range.isEmpty else { return nil }
        let end = contiguousEnd(from: range.lowerBound)
        return end >= range.upperBound ? nil : end
    }

    func covers(_ range: Range<Int64>) -> Bool { firstMissing(in: range) == nil }
}

/// Cache d'écoute : chaque morceau lu est gardé sur l'iPhone (dans la limite choisie, les moins
/// récemment écoutés partent en premier). Une réécoute ne retélécharge rien, et un morceau déjà
/// écouté en entier se relit sans réseau.
///
/// La clé ne retient que le morceau et sa qualité (pas l'adresse du serveur ni le profil) : le
/// même fichier sert en Wi-Fi local comme à distance. Chaque morceau est un fichier (éventuellement
/// troué : on peut avoir sauté au milieu) et une fiche JSON (taille, type, plages gardées).
///
/// Lisible de n'importe quel fil : l'index est protégé par un verrou ; les fichiers eux-mêmes ne
/// sont écrits que par le chargeur de flux, sur sa file. Un morceau évincé est effacé sous le
/// verrou : rouvert juste après, il ne peut pas perdre le fichier qu'on vient de lui créer.
nonisolated final class AudioCache: @unchecked Sendable {
    /// La fiche d'un morceau gardé.
    struct Meta: Codable, Sendable, Hashable {
        var key: String
        /// Taille complète du fichier, une fois connue.
        var length: Int64?
        /// Type du contenu (UTI : `org.xiph.flac`, `public.mp3`…), pour AVFoundation.
        var contentType: String?
        var ranges = ByteRanges()
        /// Dernière écoute (secondes depuis 1970) : l'éviction part des plus anciennes.
        var lastAccess: Double
        /// Le serveur sert-il des plages d'octets (reprendre au milieu sans tout retélécharger) ?
        var supportsRanges: Bool?

        var isComplete: Bool {
            guard let length, length > 0 else { return false }
            return ranges.covers(0 ..< length)
        }
    }

    let dir: URL
    private let lock = NSLock()
    private var maxBytes: Int64
    private var loaded: [String: Meta]?
    /// Morceaux ouverts par le chargeur (jamais évincés pendant qu'on les lit).
    private var inUse: [String: Int] = [:]

    init(dir: URL, maxBytes: Int64) {
        self.dir = dir
        self.maxBytes = maxBytes
    }

    /// « id|format|débit » : le même morceau en sans perte et en AAC 320 font deux entrées.
    static func key(for url: URL) -> String {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func q(_ name: String) -> String { items.first { $0.name == name }?.value ?? "" }
        return [url.lastPathComponent, q("format"), q("bitrate")].joined(separator: "|")
    }

    private func base(_ key: String) -> URL {
        let hash = SHA256.hash(data: Data(key.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent(hash)
    }

    func dataURL(_ key: String) -> URL { base(key).appendingPathExtension("audio") }
    private func metaURL(_ key: String) -> URL { base(key).appendingPathExtension("json") }

    // MARK: Index

    /// Lit l'index tout de suite (au lancement, hors du fil principal) : le premier morceau joué
    /// n'attend pas qu'il soit lu sur le disque.
    func preload() { lock.withLock { _ = entries() } }

    /// L'index, lu sur le disque à la première utilisation (sous le verrou).
    private func entries() -> [String: Meta] {
        if let loaded { return loaded }
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var out: [String: Meta] = [:]
        let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        var withMeta = Set<String>()
        for file in files where file.pathExtension == "json" {
            if let data = try? Data(contentsOf: file), let meta = try? JSONDecoder().decode(Meta.self, from: data) {
                out[meta.key] = meta
                withMeta.insert(file.deletingPathExtension().lastPathComponent)
            } else {
                try? fm.removeItem(at: file)
            }
        }
        // Un fichier sans fiche (application tuée en plein téléchargement) ne sert à rien
        for file in files where file.pathExtension == "audio" && !withMeta.contains(file.deletingPathExtension().lastPathComponent) {
            try? fm.removeItem(at: file)
        }
        loaded = out
        return out
    }

    /// Modifie l'index sur place. `loaded` est lâché le temps de la modification : seule copie
    /// restante, l'index n'est pas recopié en entier à chaque fiche mise à jour (soit à chaque
    /// bloc d'octets reçu).
    private func mutate<T>(_ body: (inout [String: Meta]) -> T) -> T {
        lock.withLock {
            var e = entries()
            loaded = nil
            defer { loaded = e }
            return body(&e)
        }
    }

    func meta(_ key: String) -> Meta? { lock.withLock { entries()[key] } }

    /// Ce flux est-il entièrement sur l'iPhone ? (lisible sans réseau)
    func isComplete(_ key: String) -> Bool { meta(key)?.isComplete ?? false }

    func isComplete(url: URL) -> Bool { isComplete(Self.key(for: url)) }

    /// Place occupée, en octets.
    var usedBytes: Int64 { lock.withLock { entries().values.reduce(0) { $0 + $1.ranges.total } } }

    /// Nombre de morceaux gardés en entier.
    var completeCount: Int { lock.withLock { entries().values.filter(\.isComplete).count } }

    // MARK: Lecture et écriture (chargeur de flux)

    /// Ouvre un morceau pour le lire ou le compléter : sa fiche (neuve s'il n'était pas gardé).
    func open(_ key: String) -> Meta {
        mutate { e in
            inUse[key, default: 0] += 1
            var meta = e[key] ?? Meta(key: key, lastAccess: Date().timeIntervalSince1970)
            meta.lastAccess = Date().timeIntervalSince1970
            e[key] = meta
            return meta
        }
    }

    /// La fiche à jour (en mémoire ; `persist` : aussi sur le disque).
    func update(_ meta: Meta, persist: Bool) {
        mutate { $0[meta.key] = meta }
        if persist { write(meta) }
    }

    /// Le chargeur a fini avec ce morceau : fiche gardée, puis place faite si besoin.
    func close(_ meta: Meta) {
        mutate { e in
            if let n = inUse[meta.key] { inUse[meta.key] = n > 1 ? n - 1 : nil }
            // Rien de téléchargé : pas de fiche à garder
            if meta.ranges.total == 0, inUse[meta.key] == nil {
                e[meta.key] = nil
                remove(meta.key)
            } else {
                // Sous le verrou : une éviction juste après ne laisse pas de fiche sans fichier
                e[meta.key] = meta
                write(meta)
            }
        }
        trim()
    }

    /// Le fichier a changé sur le serveur (autre taille) : on repart de rien.
    func reset(_ meta: inout Meta) {
        meta.ranges = ByteRanges()
        meta.length = nil
        try? FileManager.default.removeItem(at: dataURL(meta.key))
    }

    private func write(_ meta: Meta) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(meta) { try? data.write(to: metaURL(meta.key), options: .atomic) }
    }

    private func remove(_ key: String) {
        try? FileManager.default.removeItem(at: dataURL(key))
        try? FileManager.default.removeItem(at: metaURL(key))
    }

    // MARK: Taille

    /// Nouvelle limite, appliquée tout de suite.
    func resize(bytes: Int64) {
        lock.withLock { maxBytes = bytes }
        trim()
    }

    /// Fait de la place : les moins récemment écoutés partent, sauf ceux qu'on lit.
    func trim() {
        mutate { e in
            var total = e.values.reduce(0) { $0 + $1.ranges.total }
            guard total > maxBytes else { return }
            for meta in e.values.sorted(by: { $0.lastAccess < $1.lastAccess }) where total > maxBytes {
                if inUse[meta.key] != nil { continue }
                total -= meta.ranges.total
                e[meta.key] = nil
                remove(meta.key)
            }
        }
    }

    /// Vide le cache (sauf les morceaux en cours de lecture).
    func clear() {
        mutate { e in
            for key in Array(e.keys) where inUse[key] == nil {
                e[key] = nil
                remove(key)
            }
        }
    }
}
