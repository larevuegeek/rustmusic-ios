import Observation
import UIKit
import WidgetKit

/// Publie l'état du lecteur vers le widget « En lecture » : à chaque changement de morceau, de
/// lecture/pause ou d'accent. La pochette n'est rechargée que quand elle change ; le texte part
/// tout de suite, l'image quand elle arrive.
///
/// Les changements rapprochés (« suivant » répété, mise en mémoire tampon) sont regroupés : le
/// widget n'est redessiné qu'une fois, avec l'état où ils ont abouti.
@MainActor
final class WidgetPublisher {
    private let player: Player
    private let client: ApiClient
    private var last: NowPlayingSnapshot
    /// La publication à venir, le temps de regrouper les changements.
    private var pending: Task<Void, Never>?
    private var artTask: Task<Void, Never>?
    /// La pochette en cours de chargement (pour ne pas relancer le même chargement).
    private var artKey: String?

    /// Le temps de regrouper des changements rapprochés.
    private static let coalescing: Duration = .milliseconds(300)
    /// Côté de la pochette gardée pour le widget, en pixels.
    private static let artPixels = 720

    init(player: Player, client: ApiClient) {
        self.player = player
        self.client = client
        last = WidgetShared.load()
        // Lancement : rien ne joue encore, quoi qu'ait gardé la dernière session (app tuée en lecture)
        if last.playing {
            last.playing = false
            write(last)
        }
        observe()
        // App fermée : le widget montre la pause et garde le dernier morceau
        NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopped() }
        }
    }

    /// Déconnexion : le widget revient à « Rien en lecture ».
    func clear() {
        pending?.cancel()
        pending = nil
        artTask?.cancel()
        artTask = nil
        artKey = nil
        if let url = WidgetShared.coverURL { try? FileManager.default.removeItem(at: url) }
        last = NowPlayingSnapshot()
        write(last)
    }

    private func observe() {
        withObservationTracking {
            _ = player.current
            _ = player.isPlaying
            _ = player.isBuffering
            _ = player.store.session.accent
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.schedulePublish()
                self?.observe()
            }
        }
    }

    /// La lecture demandée, comme Android (`playWhenReady`) : vraie aussi le temps de charger.
    private var wantsPlayback: Bool {
        player.current != nil && (player.isPlaying || player.isBuffering)
    }

    private func schedulePublish() {
        // Lecture ou pause : tout de suite (l'app peut être suspendue juste après une pause
        // demandée depuis le widget). Le reste (morceaux qui défilent) est regroupé.
        if wantsPlayback != last.playing {
            pending?.cancel()
            pending = nil
            publish()
            return
        }
        guard pending == nil else { return }
        pending = Task { [weak self] in
            try? await Task.sleep(for: Self.coalescing)
            guard let self, !Task.isCancelled else { return }
            self.pending = nil
            self.publish()
        }
    }

    private func stopped() {
        guard last.playing else { return }
        last.playing = false
        write(last)
    }

    private func publish() {
        let track = player.current
        var next = last
        next.title = track?.title
        next.artist = track?.artist
        next.loaded = track != nil
        next.playing = wantsPlayback
        next.accent = Self.rgb(player.store.session.accent) ?? WidgetShared.defaultAccent
        // Le morceau d'avant est gardé (titre, pochette) quand le lecteur se vide : rien ne joue
        if track == nil, last.loaded { next.title = last.title; next.artist = last.artist }

        let key = track?.thumbnailPath
        if track != nil, key != last.coverKey {
            // Nouvelle pochette : le texte tout de suite (sans l'ancienne image), l'image quand elle arrive
            next.coverKey = nil
            next.tint = WidgetShared.defaultTint
            if let url = WidgetShared.coverURL { try? FileManager.default.removeItem(at: url) }
            // Déjà en chargement (une pause entre-temps) : le laisser aboutir
            if key != artKey { loadArt(key) }
        }
        guard next != last else { return }
        last = next
        write(next)
    }

    private func loadArt(_ key: String?) {
        artTask?.cancel()
        artTask = nil
        artKey = nil
        guard let key, let url = client.coverURL(key, full: true) else { return }
        let client = client
        let pixels = Self.artPixels
        artKey = key
        artTask = Task { [weak self] in
            defer { if self?.artKey == key { self?.artKey = nil } }
            guard let image = try? await ImagePipeline.shared.image(url, pixels: pixels, client: client) else { return }
            let prepared = await Task.detached(priority: .utility) { () -> (Data, UInt32)? in
                guard let square = image.widgetSquare(CGFloat(pixels)), let png = square.pngData() else { return nil }
                return (png, square.widgetTint() ?? WidgetShared.defaultTint)
            }.value
            // Un morceau suivant a pu passer pendant le chargement : il ne doit plus rien écrire
            guard !Task.isCancelled, let self, let (png, tint) = prepared,
                  self.player.current?.thumbnailPath == key, let file = WidgetShared.coverURL
            else { return }
            guard (try? png.write(to: file, options: .atomic)) != nil else { return }
            self.last.coverKey = key
            self.last.tint = tint
            self.write(self.last)
        }
    }

    private func write(_ snapshot: NowPlayingSnapshot) {
        WidgetShared.save(snapshot)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetShared.kind)
    }

    private static func rgb(_ hex: String?) -> UInt32? {
        guard var h = hex?.trimmingCharacters(in: .whitespaces) else { return nil }
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        return v
    }
}

/// Les commandes des boutons du widget, exécutées dans l'app.
enum WidgetCommand { case toggle, next, previous }

enum WidgetCommands {
    static func run(_ command: WidgetCommand) async {
        let app = AppContainer.shared
        guard app.store.current.isSignedIn else { return }
        if app.player.current == nil {
            // Rien de chargé : « lecture » reprend la dernière écoute
            guard command == .toggle else { return }
            await app.restoreLastListen()
            // La reprise passe par la file des commandes du lecteur : l'attendre (3 s au plus)
            for _ in 0..<30 where app.player.current == nil { try? await Task.sleep(for: .milliseconds(100)) }
            guard app.player.current != nil else { return }
        }
        switch command {
        case .toggle: app.player.togglePlay()
        case .next: app.player.next()
        case .previous: app.player.previous()
        }
    }
}

nonisolated private extension UIImage {
    /// Recadre au carré et réduit : la pochette est collée au bord, le widget arrondit lui-même les
    /// coins. On rogne 3 % sur chaque bord : beaucoup de scans gardent un liseré sombre qui ferait une marge.
    func widgetSquare(_ size: CGFloat) -> UIImage? {
        guard let cg = cgImage else { return nil }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let side = min(w, h) * 0.94
        let crop = CGRect(x: (w - side) / 2, y: (h - side) / 2, width: side, height: side).integral
        guard let cropped = cg.cropping(to: crop) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { _ in
            UIImage(cgImage: cropped).draw(in: CGRect(x: 0, y: 0, width: size, height: size))
        }
    }

    /// La couleur de fond tirée de la pochette : moyenne pondérée par la saturation (les couleurs
    /// vives comptent plus que les gris), puis ramenée à une teinte sombre et posée pour que le
    /// texte blanc reste lisible.
    func widgetTint() -> UInt32? {
        guard let cg = cgImage, let pixels = rgbaPixels(cg, side: 24) else { return nil }
        var r = 0.0, g = 0.0, b = 0.0, total = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i + 3] == 255 {
            let c = UIColor(red: CGFloat(pixels[i]) / 255, green: CGFloat(pixels[i + 1]) / 255, blue: CGFloat(pixels[i + 2]) / 255, alpha: 1)
            var hue: CGFloat = 0, sat: CGFloat = 0, val: CGFloat = 0, a: CGFloat = 0
            c.getHue(&hue, saturation: &sat, brightness: &val, alpha: &a)
            let w = 0.08 + Double(sat * val)
            r += Double(pixels[i]) * w; g += Double(pixels[i + 1]) * w; b += Double(pixels[i + 2]) * w; total += w
        }
        guard total > 0 else { return nil }
        var hue: CGFloat = 0, sat: CGFloat = 0, val: CGFloat = 0, a: CGFloat = 0
        UIColor(red: r / total / 255, green: g / total / 255, blue: b / total / 255, alpha: 1)
            .getHue(&hue, saturation: &sat, brightness: &val, alpha: &a)
        // Une pochette noir et blanc garde un fond gris ; sinon une couleur franche mais pas criarde
        if sat >= 0.08 { sat = min(max(sat, 0.35), 0.65) }
        var outR: CGFloat = 0, outG: CGFloat = 0, outB: CGFloat = 0
        UIColor(hue: hue, saturation: sat, brightness: 0.38, alpha: 1).getRed(&outR, green: &outG, blue: &outB, alpha: &a)
        return UInt32(outR * 255) << 16 | UInt32(outG * 255) << 8 | UInt32(outB * 255)
    }
}
