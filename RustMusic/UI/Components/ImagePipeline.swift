import CoreImage
import Foundation
import ImageIO
import os
import SwiftUI
import UIKit

/// Le chargement des pochettes et portraits servis par le serveur (le rôle de Coil sur Android).
///
/// Les images demandent les en-têtes de la session (`client.headers(for:)`), d'où ce pipeline
/// plutôt qu'`AsyncImage` :
/// - cache mémoire des images décodées (par adresse et par taille), puis cache disque des
///   fichiers d'origine dans Caches/covers (~256 Mo, les plus anciens partent d'abord) ;
/// - une seule requête par adresse, même si vingt vignettes la demandent en même temps, annulée
///   quand plus aucune ne l'attend (défilement rapide) ;
/// - décodage réduit à la taille affichée (ImageIO), hors du fil principal ;
/// - un 401 renouvelle le jeton puis réessaie une fois ; une image absente (404) n'est plus
///   redemandée de la session.
/// `@unchecked Sendable` : `NSCache` et `CIContext` sont sûrs d'un fil à l'autre, le reste est
/// immuable ou protégé par un verrou.
nonisolated final class ImagePipeline: @unchecked Sendable {
    static let shared = ImagePipeline()

    /// Budget des images décodées à la taille demandée.
    private static let memoryLimit = 96 * 1024 * 1024
    /// Budget de la plus grande version de chaque image (aperçus immédiats).
    private static let latestLimit = 32 * 1024 * 1024
    private static let diskLimit = 256 * 1024 * 1024
    /// Le ménage du disque passe après ce volume d'écritures (pas à chaque fichier).
    private static let diskTrimEvery = 16 * 1024 * 1024
    /// Côté (px) de la pochette réduite avant le flou : le flou efface les détails, inutile d'aller plus haut.
    private static let blurSide = 128

    /// Images décodées, par « taille|adresse ».
    private let memory = NSCache<NSString, UIImage>()
    /// La plus grande image décodée de chaque adresse : de quoi afficher tout de suite une vignette
    /// déjà vue ailleurs, le temps de décoder la bonne taille.
    private let latest = NSCache<NSString, UIImage>()
    /// Les fichiers d'origine (Caches/covers), les moins récemment lus effacés en premier.
    private let disk: DiskCache
    private let session: URLSession
    private let data = Coalescer<Data>()
    private let decoded = Coalescer<UIImage>()
    private let missing = OSAllocatedUnfairLock<Set<String>>(initialState: [])
    private let ciContext = CIContext(options: [.cacheIntermediates: false])

    init() {
        memory.totalCostLimit = Self.memoryLimit
        latest.totalCostLimit = Self.latestLimit
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        // Le cache disque est le nôtre (fichiers d'origine) : pas de second cache HTTP
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpMaximumConnectionsPerHost = 6
        config.addDemoServer()
        session = URLSession(configuration: config)
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        disk = DiskCache(dir: caches.appendingPathComponent("covers", isDirectory: true),
                         limit: Self.diskLimit, trimEvery: Self.diskTrimEvery, touchOnRead: true)
    }

    // MARK: Tailles

    /// Les paliers de décodage, en pixels.
    private static let buckets = [64, 96, 128, 192, 256, 384, 512, 768, 1024, 1536, 2048]

    /// La taille de décodage (en pixels, côté le plus court) pour un besoin donné : quelques
    /// paliers, pour que des vignettes presque pareilles partagent la même image en mémoire.
    static func bucket(_ pixels: CGFloat) -> Int {
        buckets.first { CGFloat($0) >= pixels } ?? buckets[buckets.count - 1]
    }

    private static func memoryKey(_ url: URL, _ pixels: Int) -> String { "\(pixels)|\(url.absoluteString)" }

    // MARK: Lecture synchrone (premier affichage)

    /// L'image déjà décodée à cette taille (ou plus grande), sans attendre.
    func cached(_ url: URL, pixels: Int) -> UIImage? {
        if let exact = memory.object(forKey: Self.memoryKey(url, pixels) as NSString) { return exact }
        if let best = latest.object(forKey: url.absoluteString as NSString), best.pixelShortSide >= CGFloat(pixels) { return best }
        return nil
    }

    /// N'importe quelle version déjà décodée de cette image (pour ne pas afficher un fond vide).
    func preview(_ url: URL) -> UIImage? { latest.object(forKey: url.absoluteString as NSString) }

    // MARK: Chargement

    /// L'image de `url`, décodée pour un côté court d'au moins `pixels`.
    @concurrent
    func image(_ url: URL, pixels: Int, client: ApiClient) async throws -> UIImage {
        if let hit = cached(url, pixels: pixels) { return hit }
        let key = Self.memoryKey(url, pixels)
        return try await decoded.run(key) { [self] in
            let bytes = try await fetch(url, client: client)
            try Task.checkCancellation()
            guard let image = Self.decode(bytes, shortSide: pixels) else { throw ArtworkError.undecodable }
            store(image, url: url, key: key)
            return image
        }
    }

    /// La pochette réduite à 128 px puis floutée (fonds du lecteur, cartes) : calculée une fois,
    /// puis simplement agrandie à l'affichage. `relativeSigma` : écart-type du flou rapporté au
    /// plus grand côté affiché.
    @concurrent
    func blurred(_ url: URL, relativeSigma: Double, client: ApiClient) async throws -> UIImage {
        let key = "blur\(Int(relativeSigma * 10_000))|\(url.absoluteString)"
        if let hit = memory.object(forKey: key as NSString) { return hit }
        return try await decoded.run(key) { [self] in
            let bytes = try await fetch(url, client: client)
            try Task.checkCancellation()
            guard let small = Self.decode(bytes, shortSide: Self.blurSide), let cg = small.cgImage else { throw ArtworkError.undecodable }
            let input = CIImage(cgImage: cg)
            let sigma = relativeSigma * Double(max(cg.width, cg.height))
            // Bords prolongés avant le flou, puis recadrage : pas de halo sombre sur les côtés
            let output = input.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: input.extent)
            guard let rendered = ciContext.createCGImage(output, from: input.extent) else { throw ArtworkError.undecodable }
            let image = UIImage(cgImage: rendered)
            memory.setObject(image, forKey: key as NSString, cost: image.byteCost)
            return image
        }
    }

    /// Deux couleurs tirées de la pochette (voir `CoverColors`), assez sombres pour du texte blanc.
    @concurrent
    func colors(_ url: URL, client: ApiClient) async -> CoverColors? {
        guard let image = try? await image(url, pixels: 64, client: client) else { return nil }
        return CoverColors.extract(from: image)
    }

    /// Oublie tout (fin de session : un autre serveur n'a pas les mêmes images). Rapide : le
    /// dossier du disque est effacé en arrière-plan.
    func clear() {
        memory.removeAllObjects()
        latest.removeAllObjects()
        missing.withLock { $0.removeAll() }
        disk.clear()
    }

    /// La place prise par les pochettes sur le disque (lit le dossier : hors du fil principal).
    func diskSize() -> Int64 { disk.size() }

    // MARK: Interne

    private func store(_ image: UIImage, url: URL, key: String) {
        memory.setObject(image, forKey: key as NSString, cost: image.byteCost)
        let latestKey = url.absoluteString as NSString
        if (latest.object(forKey: latestKey)?.pixelShortSide ?? 0) < image.pixelShortSide {
            latest.setObject(image, forKey: latestKey, cost: image.byteCost)
        }
    }

    /// Les octets de l'image : cache disque, sinon le serveur (une requête par adresse à la fois).
    private func fetch(_ url: URL, client: ApiClient) async throws -> Data {
        let id = url.absoluteString
        if missing.withLock({ $0.contains(id) }) { throw ArtworkError.missing }
        if let bytes = disk.read(url.absoluteString) { return bytes }
        return try await data.run(id) { [self] in
            if let bytes = disk.read(url.absoluteString) { return bytes }
            var (bytes, status) = try await download(url, client: client)
            if status == 401 {
                // Jeton expiré : le renouveler, puis réessayer une fois
                await client.freshToken()
                try Task.checkCancellation()
                (bytes, status) = try await download(url, client: client)
            }
            if status == 404 || status == 204 {
                missing.withLock { _ = $0.insert(id) }
                throw ArtworkError.missing
            }
            guard (200..<300).contains(status), !bytes.isEmpty else { throw ArtworkError.http(status) }
            disk.write(url.absoluteString, bytes)
            return bytes
        }
    }

    private func download(_ url: URL, client: ApiClient) async throws -> (Data, Int) {
        var request = URLRequest(url: url)
        for (name, value) in client.headers(for: url) { request.setValue(value, forHTTPHeaderField: name) }
        let (bytes, response) = try await session.data(for: request)
        return (bytes, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// Décode `data` en réduisant l'image pour que son côté court fasse au moins `shortSide` px
    /// (jamais agrandie).
    static func decode(_ data: Data, shortSide: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        var maxSide = shortSide
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
           min(w, h) > 0 {
            // Une image pas carrée, recadrée pour remplir : c'est son côté court qui doit suffire
            let long = max(w, h), short = min(w, h)
            maxSide = min(long, Int((Double(shortSide) * Double(long) / Double(short)).rounded(.up)))
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

nonisolated enum ArtworkError: Error, Sendable {
    case missing, undecodable, http(Int)
}

nonisolated extension UIImage {
    /// Côté court, en pixels.
    var pixelShortSide: CGFloat { min(size.width, size.height) * scale }
    /// Mémoire occupée une fois décodée (pour le cache).
    var byteCost: Int { Int(size.width * scale * size.height * scale * 4) }
}

// MARK: - Une seule tâche par clé

/// Les tâches en cours, par clé : un second demandeur attend la même au lieu d'en lancer une autre.
/// Chaque demandeur compte : quand le dernier abandonne (vignette sortie de l'écran), la tâche
/// partagée est annulée, pour ne pas télécharger ni décoder des images que plus personne
/// n'affichera pendant un défilement rapide.
nonisolated final class Coalescer<Value: Sendable>: Sendable {
    private struct Entry: Sendable {
        let task: Task<Value, Error>
        var waiters: Int
    }

    private let running = OSAllocatedUnfairLock<[String: Entry]>(initialState: [:])

    /// Le nombre de tâches partagées en cours (pour les tests).
    var count: Int { running.withLock { $0.count } }

    func run(_ key: String, _ work: @escaping @Sendable () async throws -> Value) async throws -> Value {
        let task = running.withLock { entries -> Task<Value, Error> in
            if var entry = entries[key] {
                entry.waiters += 1
                entries[key] = entry
                return entry.task
            }
            let task = Task { try await work() }
            entries[key] = Entry(task: task, waiters: 1)
            return task
        }
        // Appelé à l'annulation du demandeur et à la fin de l'attente : ne compte qu'une fois
        let left = OSAllocatedUnfairLock(initialState: false)
        let leave: @Sendable () -> Void = { [running] in
            let first = left.withLock { done -> Bool in
                defer { done = true }
                return !done
            }
            guard first else { return }
            running.withLock { entries in
                guard var entry = entries[key], entry.task == task else { return }
                entry.waiters -= 1
                if entry.waiters > 0 {
                    entries[key] = entry
                } else {
                    entries[key] = nil
                    task.cancel()
                }
            }
        }
        defer { leave() }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            leave()
        }
    }
}
