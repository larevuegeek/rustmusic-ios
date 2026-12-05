import Foundation

/// Ce que montre le widget « En lecture » : l'app le publie dans le conteneur partagé (App Group)
/// à chaque changement de morceau ou de lecture/pause, pour que le widget reste juste quand l'app
/// est fermée. La pochette, déjà recadrée au carré, est un fichier à part (`WidgetShared.coverURL`).
nonisolated struct NowPlayingSnapshot: Codable, Hashable, Sendable {
    var title: String?
    var artist: String?
    var playing = false
    /// Un morceau est chargé dans le lecteur (sinon : « Rien en lecture »).
    var loaded = false
    /// Le chemin de la pochette gardée, pour ne la recharger que quand elle change.
    var coverKey: String?
    /// Le fond tiré de la pochette (0xRRGGBB), ou le vert sombre de RustMusic.
    var tint: UInt32 = WidgetShared.defaultTint
    /// L'accent choisi dans les réglages, pour le bouton lecture.
    var accent: UInt32 = WidgetShared.defaultAccent
}

nonisolated enum WidgetShared {
    static let appGroup = "group.dev.rustmusic.ios"
    static let kind = "NowPlaying"

    /// Fond sans pochette : le vert sombre de RustMusic.
    static let defaultTint: UInt32 = 0x16211C
    static let defaultAccent: UInt32 = 0x22C55E

    private static let key = "now_playing"

    static var container: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }

    static var coverURL: URL? { container?.appendingPathComponent("widget_cover.png") }

    static func load() -> NowPlayingSnapshot {
        guard let data = UserDefaults(suiteName: appGroup)?.data(forKey: key),
              let snapshot = try? JSONDecoder().decode(NowPlayingSnapshot.self, from: data)
        else { return NowPlayingSnapshot() }
        return snapshot
    }

    static func save(_ snapshot: NowPlayingSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        UserDefaults(suiteName: appGroup)?.set(data, forKey: key)
    }
}
