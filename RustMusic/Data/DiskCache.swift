import CryptoKit
import Foundation
import os

/// Des fichiers gardés dans un dossier de Caches, nommés par l'empreinte (SHA-256) de leur clé.
///
/// Au-delà de `limit` octets, les moins récemment écrits (ou lus, avec `touchOnRead`) sont effacés
/// jusqu'à 80 % de la limite : le ménage passe en tâche de fond, après chaque `trimEvery` octets
/// écrits (et au premier écrit, pour reprendre ce qu'une session précédente a laissé).
nonisolated final class DiskCache: Sendable {
    private let dir: URL
    private let limit: Int
    private let trimEvery: Int
    private let touchOnRead: Bool
    private let trimQueue = DispatchQueue(label: "rustmusic.diskcache.trim", qos: .utility)
    /// Octets écrits depuis le dernier ménage ; au départ au-delà du seuil, pour un premier ménage.
    private let written: OSAllocatedUnfairLock<Int>

    init(dir: URL, limit: Int, trimEvery: Int, touchOnRead: Bool = false) {
        self.dir = dir
        self.limit = limit
        self.trimEvery = trimEvery
        self.touchOnRead = touchOnRead
        written = OSAllocatedUnfairLock(initialState: trimEvery)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        trimQueue.async { [self] in removeTrash() }
    }

    func read(_ key: String) -> Data? {
        let url = file(key)
        guard let data = try? Data(contentsOf: url) else { return nil }
        // Lu à l'instant : il passe en dernier dans la file du ménage
        if touchOnRead { try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path) }
        return data
    }

    func write(_ key: String, _ data: Data) {
        guard (try? data.write(to: file(key), options: .atomic)) != nil else { return }
        let due = written.withLock { total -> Bool in
            total += data.count
            guard total >= trimEvery else { return false }
            total = 0
            return true
        }
        if due { trimQueue.async { [self] in trim() } }
    }

    /// Vide le cache sans bloquer l'appelant : le dossier est mis de côté d'un coup (un simple
    /// renommage), puis effacé en tâche de fond.
    func clear() {
        let fm = FileManager.default
        let trash = dir.deletingLastPathComponent()
            .appendingPathComponent("\(trashPrefix)\(UUID().uuidString)", isDirectory: true)
        let moved = (try? fm.moveItem(at: dir, to: trash)) != nil
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        if moved { trimQueue.async { try? FileManager.default.removeItem(at: trash) } }
    }

    /// La place prise sur le disque, en octets (lit le dossier : hors du fil principal).
    func size() -> Int64 {
        guard let urls = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        return urls.reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    /// Les dossiers mis de côté par `clear()` : « api.trash-… » à côté de « api ».
    private var trashPrefix: String { "\(dir.lastPathComponent).trash-" }

    /// Ce qu'un vidage n'a pas eu le temps d'effacer (app quittée entre-temps).
    private func removeTrash() {
        let parent = dir.deletingLastPathComponent()
        let fm = FileManager.default
        for url in (try? fm.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil)) ?? []
        where url.lastPathComponent.hasPrefix(trashPrefix) {
            try? fm.removeItem(at: url)
        }
    }

    private func file(_ key: String) -> URL {
        let hash = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent(hash)
    }

    private func trim() {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys)) else { return }
        var files = urls.compactMap { url -> (url: URL, size: Int, date: Date)? in
            guard let values = try? url.resourceValues(forKeys: keys) else { return nil }
            return (url, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
        var total = files.reduce(0) { $0 + $1.size }
        guard total > limit else { return }
        files.sort { $0.date < $1.date }
        let target = limit / 10 * 8
        for file in files {
            if total <= target { break }
            if (try? FileManager.default.removeItem(at: file.url)) != nil { total -= file.size }
        }
    }
}
