import AVFoundation
import Foundation

/// Un élément prêt à lire : l'élément AVFoundation, la clé de son flux dans le cache d'écoute, et
/// s'il passe par le chargeur (cache) ou se lit en direct.
struct BuiltItem {
    let item: AVPlayerItem
    let key: String
    let direct: Bool
}

/// Les éléments prêts à lire (flux, cache d'écoute) : la qualité selon le réseau du moment, une
/// version déjà gardée en entier si elle convient, et le chargeur qui renouvelle le jeton.
final class MediaItemFactory {
    let client: ApiClient
    let store: SessionStore
    let cache: AudioCache
    let loader: StreamLoader

    init(client: ApiClient, store: SessionStore, cacheDir: URL) {
        self.client = client
        self.store = store
        cache = AudioCache(
            dir: cacheDir.appendingPathComponent("audio", isDirectory: true),
            maxBytes: Int64(store.current.audioCacheMb) * 1024 * 1024
        )
        loader = StreamLoader(client: client, cache: cache)
        let cache = cache
        Task.detached(priority: .utility) { cache.preload() }
    }

    /// La qualité voulue sur le réseau du moment (cellulaire ou limité, sinon Wi-Fi).
    func quality() -> StreamQuality {
        client.reach.expensiveNetwork ? store.current.cellularQuality : store.current.wifiQuality
    }

    /// L'adresse du flux : une version déjà gardée en entier dans le cache d'écoute, si elle vaut
    /// au moins la qualité voulue (le sans perte gardé en Wi-Fi sert aussi en réseau cellulaire,
    /// sans rien télécharger) ; sans réseau, n'importe quelle version gardée. Sinon, la qualité
    /// voulue.
    func streamURL(for track: Track) -> (url: URL, quality: StreamQuality)? {
        let wanted = quality()
        let offline = client.reach.isOffline
        // Du meilleur au plus économe : sans perte, haute qualité, économie de données
        for q in StreamQuality.allCases where offline || q.rawValue <= wanted.rawValue {
            if let url = client.streamURL(trackId: track.id, quality: q), cache.isComplete(url: url) { return (url, q) }
        }
        return client.streamURL(trackId: track.id, quality: wanted).map { ($0, wanted) }
    }

    /// Le morceau est-il entièrement dans le cache d'écoute, dans une version ou une autre ?
    /// (lisible sans serveur)
    func isCached(_ track: Track) -> Bool {
        StreamQuality.allCases.contains { q in
            client.streamURL(trackId: track.id, quality: q).map { cache.isComplete(url: $0) } ?? false
        }
    }

    /// L'élément à lire pour `track`. `direct` : sans chargeur ni cache (flux sans taille, ou
    /// format que le chargeur n'a pas su faire lire).
    func item(for track: Track, direct forceDirect: Bool = false) -> BuiltItem? {
        guard let (url, q) = streamURL(for: track) else { return nil }
        let key = AudioCache.key(for: url)
        let direct = forceDirect || loader.isDirect(key)
        let asset: AVURLAsset
        if direct {
            asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": client.headers(for: url)])
        } else {
            guard let assetURL = StreamLoader.assetURL(for: url, typeHint: Self.typeHint(track, quality: q)) else { return nil }
            asset = AVURLAsset(url: assetURL)
            asset.resourceLoader.setDelegate(loader, queue: loader.queue)
        }
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .timeDomain
        return BuiltItem(item: item, key: key, direct: direct)
    }

    /// Le type attendu (UTI), au cas où le serveur n'en donnerait pas d'utile : l'AAC converti,
    /// sinon le format d'origine s'il est lu par l'iPhone, sinon du FLAC (converti par le serveur).
    static func typeHint(_ track: Track, quality: StreamQuality) -> String {
        if quality.bitrate != nil { return "public.aac-audio" }
        let ext = (track.extension ?? (track.path as NSString).pathExtension)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        let readable = ["flac", "mp3", "m4a", "alac", "aac", "wav", "aif", "aiff"]
        return readable.contains(ext) ? StreamLoader.uti(extension: ext) ?? "org.xiph.flac" : "org.xiph.flac"
    }
}
