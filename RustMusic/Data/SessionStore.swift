import Foundation
import Observation
import os
import Security

/// Qualité d'écoute : l'original (bit-perfect quand l'iPhone le lit) ou de l'AAC pour économiser les données.
nonisolated enum StreamQuality: Int, CaseIterable, Codable, Sendable, Identifiable {
    case lossless = 0, high, efficient

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .lossless: String(localized: "Sans perte")
        case .high: String(localized: "Haute qualité")
        case .efficient: String(localized: "Économie de données")
        }
    }

    var detail: String {
        switch self {
        case .lossless: String(localized: "Fichier d'origine, ou FLAC si le format n'est pas lu")
        case .high: String(localized: "AAC 320 kbit/s")
        case .efficient: String(localized: "AAC 160 kbit/s")
        }
    }

    var bitrate: Int? {
        switch self {
        case .lossless: nil
        case .high: 320
        case .efficient: 160
        }
    }
}

/// Normalisation du volume (ReplayGain) : aucune, au niveau du morceau, ou de l'album.
nonisolated enum Normalization: String, CaseIterable, Codable, Sendable, Identifiable {
    case off = "Off", track = "Track", album = "Album"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: String(localized: "Désactivée", comment: "Normalisation du volume : aucune")
        case .track: String(localized: "Par morceau", comment: "Normalisation du volume au niveau de chaque morceau")
        case .album: String(localized: "Par album", comment: "Normalisation du volume au niveau de l'album")
        }
    }

    var detail: String {
        switch self {
        case .off: String(localized: "Le volume d'origine de chaque fichier")
        case .track: String(localized: "Chaque morceau au même niveau : idéal en aléatoire")
        case .album: String(localized: "Garde l'écart voulu entre les morceaux d'un album")
        }
    }
}

/// Thème choisi dans les réglages.
nonisolated enum ThemeMode: Int, CaseIterable, Codable, Sendable, Identifiable {
    case dark = 0, light, system
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .dark: String(localized: "Sombre", comment: "Thème de l'app")
        case .light: String(localized: "Clair", comment: "Thème de l'app")
        case .system: String(localized: "Système", comment: "Thème de l'app : suit le réglage de l'iPhone")
        }
    }
}

nonisolated struct Session: Codable, Sendable, Hashable {
    var serverUrl: String?
    var serverName: String?
    var accessToken: String?
    var refreshToken: String?
    var sessionId: String?
    var profilId: Int64?
    var libraryId: Int64?
    var wifiQuality: StreamQuality = .lossless
    var cellularQuality: StreamQuality = .high
    /// Couleur d'accent choisie (#RRGGBB), sinon le vert RustMusic.
    var accent: String?
    var themeMode: ThemeMode = .dark
    /// Raccourcis masqués de l'accueil, sous la forme « profil|clé ».
    var hiddenShortcuts: Set<String> = []
    /// Onglets du bas, dans l'ordre (noms de `AppTab`) ; vide : ceux par défaut.
    var bottomTabs: [String] = []
    /// Taille maximale du cache d'écoute, en Mo.
    var audioCacheMb: Int = 2048
    /// Dernière durée personnalisée de la minuterie, en minutes.
    var sleepCustomMin: Int = 20
    /// Normalisation du volume (ReplayGain).
    var normalization: Normalization = .track

    var isSignedIn: Bool { serverUrl != nil && refreshToken != nil }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        serverUrl = c.o(.serverUrl); serverName = c.o(.serverName)
        sessionId = c.o(.sessionId); profilId = c.o(.profilId); libraryId = c.o(.libraryId)
        wifiQuality = c.v(.wifiQuality, .lossless); cellularQuality = c.v(.cellularQuality, .high)
        accent = c.o(.accent); themeMode = c.v(.themeMode, .dark); hiddenShortcuts = c.v(.hiddenShortcuts, [])
        bottomTabs = c.v(.bottomTabs, []); audioCacheMb = c.v(.audioCacheMb, 2048)
        sleepCustomMin = c.v(.sleepCustomMin, 20); normalization = c.v(.normalization, .track)
    }

    /// Les jetons ne vont pas dans les préférences : ils sont gardés dans le trousseau.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(serverUrl, forKey: .serverUrl)
        try c.encodeIfPresent(serverName, forKey: .serverName)
        try c.encodeIfPresent(sessionId, forKey: .sessionId)
        try c.encodeIfPresent(profilId, forKey: .profilId)
        try c.encodeIfPresent(libraryId, forKey: .libraryId)
        try c.encode(wifiQuality, forKey: .wifiQuality)
        try c.encode(cellularQuality, forKey: .cellularQuality)
        try c.encodeIfPresent(accent, forKey: .accent)
        try c.encode(themeMode, forKey: .themeMode)
        try c.encode(hiddenShortcuts, forKey: .hiddenShortcuts)
        try c.encode(bottomTabs, forKey: .bottomTabs)
        try c.encode(audioCacheMb, forKey: .audioCacheMb)
        try c.encode(sleepCustomMin, forKey: .sleepCustomMin)
        try c.encode(normalization, forKey: .normalization)
    }

    enum CodingKeys: String, CodingKey {
        case serverUrl, serverName, accessToken, refreshToken, sessionId, profilId, libraryId
        case wifiQuality, cellularQuality, accent, themeMode, hiddenShortcuts, bottomTabs
        case audioCacheMb, sleepCustomMin, normalization
    }
}

/// La session de l'appareil : serveur, jetons, profil et réglages d'écoute.
///
/// Observée par l'interface (`session`) et lue à tout moment, de n'importe quel fil, par le
/// client HTTP (`current`). Les réglages vont dans les préférences, les jetons dans le trousseau.
///
/// La copie sous verrou (`current`) fait foi : chaque modification s'y applique d'un seul tenant,
/// d'où qu'elle vienne, puis l'interface et le disque la rattrapent sur le fil principal. Ainsi un
/// renouvellement de jetons (hors du fil principal) et un réglage changé au même instant ne
/// s'écrasent jamais l'un l'autre.
@Observable
final class SessionStore {
    private(set) var session: Session
    /// Le profil et la bibliothèque ouverts, observés à part : un écran qui n'en dépend pas
    /// autrement ne se redessine pas à chaque réglage changé (accent, qualité, jetons renouvelés…).
    private(set) var scope: SessionScope

    @ObservationIgnored private let snapshot: OSAllocatedUnfairLock<Session>
    @ObservationIgnored private let defaults: UserDefaults
    /// Ce qui est déjà sur le disque, pour n'écrire que ce qui change.
    @ObservationIgnored private var savedPrefs: Session
    @ObservationIgnored private var savedTokens: Tokens

    private static let prefsKey = "rustmusic.session"
    /// Marque une installation déjà lancée (lue aussi par les tests).
    nonisolated static let installedKey = "rustmusic.installed"
    private static let tokensKey = "session.tokens"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var s = defaults.data(forKey: Self.prefsKey).flatMap { try? JSONDecoder().decode(Session.self, from: $0) } ?? Session()
        // Une réinstallation garde le trousseau : on repart sans session
        if !defaults.bool(forKey: Self.installedKey) {
            Keychain.delete(Self.tokensKey)
            defaults.set(true, forKey: Self.installedKey)
        }
        let tokens = Keychain.read(Self.tokensKey).flatMap { try? JSONDecoder().decode(Tokens.self, from: $0) } ?? Tokens()
        s.accessToken = tokens.access
        s.refreshToken = tokens.refresh
        session = s
        scope = SessionScope(s)
        snapshot = OSAllocatedUnfairLock(initialState: s)
        savedPrefs = s.withoutTokens
        savedTokens = tokens
    }

    /// La session du moment, lisible de n'importe quel fil (intercepteurs du client HTTP).
    nonisolated var current: Session { snapshot.withLock { $0 } }

    /// Lecture, transformation et écriture d'un seul tenant. `transform` s'exécute sous le verrou :
    /// il ne doit pas relire le store lui-même (`current`, `update`).
    func update(_ transform: (inout Session) -> Void) {
        snapshot.withLockUnchecked { transform(&$0) }
        publish()
    }

    /// Variante utilisable hors du fil principal (renouvellement des jetons) : l'état partagé change
    /// tout de suite, l'interface et le disque suivent sur le fil principal. Rend ce que rend
    /// `transform` (par exemple : la modification a-t-elle eu lieu ?).
    @discardableResult
    nonisolated func updateFromAnyThread<R: Sendable>(_ transform: @Sendable (inout Session) -> R) -> R {
        let result = snapshot.withLock { transform(&$0) }
        Task { @MainActor in self.publish() }
        return result
    }

    /// Rattrape la copie sous verrou : l'interface, puis les préférences et le trousseau, seulement
    /// pour ce qui a changé.
    private func publish() {
        let next = current
        if next != session { session = next }
        let nextScope = SessionScope(next)
        if nextScope != scope { scope = nextScope }
        let prefs = next.withoutTokens
        if prefs != savedPrefs, let data = try? JSONEncoder().encode(prefs) {
            defaults.set(data, forKey: Self.prefsKey)
            savedPrefs = prefs
        }
        let tokens = Tokens(access: next.accessToken, refresh: next.refreshToken)
        if tokens != savedTokens {
            let saved = if tokens == Tokens() {
                Keychain.delete(Self.tokensKey)
            } else if let data = try? JSONEncoder().encode(tokens) {
                Keychain.write(Self.tokensKey, data)
            } else {
                false
            }
            // Un échec (trousseau verrouillé) sera retenté au prochain changement
            if saved { savedTokens = tokens }
        }
    }

    func signOut() {
        update {
            // Sortir de la démo : l'accueil ne doit pas reproposer son adresse factice
            if $0.serverUrl == DemoServer.url { $0.serverUrl = nil; $0.serverName = nil }
            $0.accessToken = nil; $0.refreshToken = nil; $0.sessionId = nil; $0.profilId = nil; $0.libraryId = nil
        }
    }

    private struct Tokens: Codable, Equatable { var access: String?; var refresh: String? }
}

/// Ce que désigne la session : le profil et la bibliothèque ouverts.
nonisolated struct SessionScope: Hashable, Sendable {
    var profilId: Int64?
    var libraryId: Int64?

    init(_ session: Session) {
        profilId = session.profilId
        libraryId = session.libraryId
    }
}

nonisolated private extension Session {
    /// Ce qui va dans les préférences : tout sauf les jetons (gardés dans le trousseau).
    var withoutTokens: Session {
        var s = self
        s.accessToken = nil
        s.refreshToken = nil
        return s
    }
}

/// Un petit accès au trousseau (éléments génériques de l'app). Les échecs sont journalisés : un
/// jeton qui n'a pas pu être gardé ferait perdre la session au prochain lancement.
nonisolated enum Keychain {
    private static let service = "dev.rustmusic.ios"
    private static let log = Logger(subsystem: "dev.rustmusic.ios", category: "keychain")

    private static func query(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
    }

    static func read(_ key: String) -> Data? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status != errSecSuccess && status != errSecItemNotFound {
            log.error("Lecture de \(key, privacy: .public) impossible : \(status)")
        }
        return status == errSecSuccess ? out as? Data : nil
    }

    /// Crée ou remplace l'élément ; `false` en cas d'échec.
    @discardableResult
    static func write(_ key: String, _ data: Data) -> Bool {
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            // Lecture possible en arrière-plan (lecture en cours, écran verrouillé)
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        var status = SecItemUpdate(query(key) as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query(key).merging(attrs) { $1 } as CFDictionary, nil)
        }
        if status != errSecSuccess { log.error("Écriture de \(key, privacy: .public) impossible : \(status)") }
        return status == errSecSuccess
    }

    /// Supprime l'élément ; `true` s'il n'existe plus.
    @discardableResult
    static func delete(_ key: String) -> Bool {
        let status = SecItemDelete(query(key) as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            log.error("Suppression de \(key, privacy: .public) impossible : \(status)")
        }
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
