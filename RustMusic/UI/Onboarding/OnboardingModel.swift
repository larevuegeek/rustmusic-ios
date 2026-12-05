import Foundation
import Observation

// MARK: - Étapes

/// Les étapes de l'accueil, du choix du serveur à celui du profil.
indirect enum OnboardingStep: Equatable {
    case server
    case login(url: String, name: String?)
    case twoFactor(url: String, challenge: String)
    case pair(url: String?, name: String?)
    /// Scan du QR code ; `back` : l'étape d'où l'on vient.
    case scan(back: OnboardingStep)
    case profiles([Profil])

    var isScan: Bool { if case .scan = self { true } else { false } }

    var isProfiles: Bool { if case .profiles = self { true } else { false } }

    /// Une clé par écran, pour les transitions (le scan s'affiche par-dessus l'étape d'où l'on vient).
    var screenKey: String {
        switch self {
        case .server: "server"
        case .login: "login"
        case .twoFactor: "2fa"
        case .pair: "pair"
        case .scan(let back): back.screenKey
        case .profiles: "profiles"
        }
    }

    /// L'étape affichée sous le scan.
    var underlying: OnboardingStep {
        if case .scan(let back) = self { back.underlying } else { self }
    }

    /// Où ramène « Retour » : la connexion depuis la double authentification (`serverName` : le nom
    /// du serveur choisi, rappelé en haut de la carte), l'étape d'origine depuis le scan, sinon le
    /// choix du serveur.
    func previous(serverName: String?) -> OnboardingStep {
        switch self {
        case .twoFactor(let url, _): .login(url: url, name: serverName)
        case .scan(let back): back
        default: .server
        }
    }
}

/// Un lien d'appairage, celui du QR code de l'interface web : `rustmusic://pair?url=…&id=…&code=…`.
/// nil s'il manque l'adresse du serveur ou le code.
struct PairingLink: Equatable {
    let server: String
    let code: String

    init?(_ link: URL) {
        let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let server = items.first(where: { $0.name == "url" })?.value,
              let code = items.first(where: { $0.name == "code" })?.value
        else { return nil }
        self.server = server
        self.code = code
    }
}

// MARK: - Modèle

/// L'état et les actions de l'accueil (port de `OnboardingViewModel`).
///
/// Une seule action à la fois (`busy`). `errorId` change à chaque erreur, pour qu'un même message
/// répété soit vu comme une nouvelle erreur (le scan reprend la visée sur chacune).
///
/// Changer d'étape (`go`, `back`) abandonne l'action en cours : une connexion lancée puis quittée
/// ne ramène plus l'écran sur ses pas en aboutissant.
@Observable
final class OnboardingModel {
    private(set) var step: OnboardingStep = .server
    private(set) var busy = false
    private(set) var error: String?
    private(set) var errorId = 0

    @ObservationIgnored private let app: AppContainer
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Change à chaque action et à chaque abandon : une tâche d'avant n'écrit plus dans l'état.
    @ObservationIgnored private var generation = 0

    private var store: SessionStore { app.store }

    init(app: AppContainer) {
        self.app = app
    }

    /// Accueil neuf ; jetons présents mais aucun profil choisi : reprendre au choix du profil.
    ///
    /// Sur iOS l'écran d'accueil est recréé à chaque déconnexion (il quitte la hiérarchie quand
    /// l'app s'ouvre) : il suffit de l'appeler à son apparition.
    func restart() {
        abandonAction()
        show(.server)
        if store.session.isSignedIn && store.session.profilId == nil { loadProfiles() }
    }

    /// La session a changé sous nos pieds : révoquée pendant le choix du profil (et pas nos
    /// propres jetons retirés après un échec, qui arrive pendant une action en cours).
    func sessionChanged(signedIn: Bool) {
        if !signedIn, step.isProfiles, !busy { restart() }
    }

    // MARK: Navigation

    /// Changement d'étape demandé par l'utilisateur : l'action en cours est abandonnée.
    func go(_ next: OnboardingStep) {
        abandonAction()
        show(next)
    }

    func back() {
        go(step.previous(serverName: store.session.serverName))
    }

    private func show(_ next: OnboardingStep) {
        step = next
        error = nil
    }

    // MARK: Actions

    private func fail(_ message: String) {
        error = message
        errorId += 1
    }

    /// Lance `action` ; `false` si une autre action est déjà en cours (rien n'est fait).
    ///
    /// L'action vérifie l'abandon (`Task.checkCancellation`) après chaque attente : une réponse
    /// arrivée juste après l'abandon ne change plus l'étape.
    @discardableResult
    private func run(_ action: @escaping () async throws -> Void) -> Bool {
        if busy { return false }
        generation += 1
        let gen = generation
        busy = true
        error = nil
        task = Task {
            do {
                try await action()
            } catch {
                if gen == generation, !error.isCancellation { fail(error.readable) }
            }
            if gen == generation {
                busy = false
                task = nil
            }
        }
        return true
    }

    /// Abandonne l'action en cours, sans attendre sa fin : l'accueil est aussitôt libre.
    private func abandonAction() {
        generation += 1
        task?.cancel()
        task = nil
        busy = false
    }

    /// Nouveau serveur : les jetons de l'ancien ne doivent jamais lui être envoyés.
    private func useServer(_ url: String, name: String?) {
        store.update { s in
            if s.serverUrl == url {
                s.serverName = name
            } else {
                s.serverUrl = url; s.serverName = name
                s.accessToken = nil; s.refreshToken = nil; s.sessionId = nil; s.profilId = nil; s.libraryId = nil
            }
        }
    }

    /// Choisir un serveur : on vérifie qu'il répond avant de demander les identifiants.
    func connect(_ raw: String) {
        run { [self] in
            let (url, info) = try await app.client.probe(raw)
            try Task.checkCancellation()
            if !info.installed {
                throw ApiError.invalid(String(localized: "Ce serveur n'est pas encore installé : terminez l'installation depuis son interface web."))
            }
            useServer(url, name: info.name)
            show(.login(url: url, name: info.name))
        }
    }

    func login(_ login: String, password: String) {
        run { [self] in
            let request = LoginRequest(login: login.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
            try await handle(app.client.login(request).unwrap())
        }
    }

    func verify(challenge: String, code: String) {
        run { [self] in
            let request = TwoFactorRequest(challenge: challenge, code: code.trimmingCharacters(in: .whitespaces))
            try await handle(app.client.verifyTwoFactor(request).unwrap())
        }
    }

    /// Code saisi, ou QR code : `rustmusic://pair?url=…&id=…&code=…`.
    @discardableResult
    func pair(url: String?, code: String) -> Bool {
        run { [self] in
            guard let server = url ?? store.current.serverUrl else { throw ApiError.invalid(String(localized: "Choisissez d'abord un serveur")) }
            let (normalized, info) = try await app.client.probe(server)
            try Task.checkCancellation()
            useServer(normalized, name: info.name)
            let request = PairingClaimRequest(code: code.trimmingCharacters(in: .whitespaces))
            try await handle(app.client.claimPairing(request).unwrap())
        }
    }

    /// Le mode démo : le serveur intégré à l'app (`DemoServer`) répond à la place d'un vrai
    /// serveur, avec une session factice. On en sort par « Se déconnecter », comme d'un serveur.
    func startDemo() {
        run { [self] in
            useServer(DemoServer.url, name: String(localized: "Démo RustMusic", comment: "Mode démo : le nom du serveur de démonstration"))
            try await handle(app.client.login(LoginRequest(login: "demo", password: "demo")).unwrap())
        }
    }

    /// `false` si le lien n'a pas été pris (une action est déjà en cours) : à reproposer plus tard.
    func handleURL(_ link: URL) -> Bool {
        if let pairing = PairingLink(link) { return pair(url: pairing.server, code: pairing.code) }
        if busy { return false }
        fail(String(localized: "QR code non reconnu"))
        return true
    }

    /// La réponse d'une connexion (mot de passe, double authentification ou appairage).
    private func handle(_ data: LoginData) async throws {
        if Task.isCancelled {
            // Abandonné pendant la requête : la session ouverte par le serveur ne sert à personne
            if let session = data.session { closeServerSession(session.refreshToken) }
            throw CancellationError()
        }
        if data.twoFactor, let challenge = data.challenge {
            show(.twoFactor(url: store.current.serverUrl ?? "", challenge: challenge))
            return
        }
        guard let session = data.session else {
            throw ApiError.invalid(String(localized: "Le serveur n'a pas ouvert de session pour l'application"))
        }
        app.repository.clearCaches()
        // Les jetons servent à lire le compte ; s'il ne répond pas (ou si l'on quitte l'étape
        // entre-temps), on les retire aussitôt : pas de session à moitié ouverte (jetons sans
        // profil) laissée derrière une erreur
        store.update {
            $0.accessToken = session.accessToken
            $0.refreshToken = session.refreshToken
            $0.sessionId = session.sessionId
            $0.profilId = nil
            $0.libraryId = nil
        }
        do {
            try await pickProfiles()
        } catch {
            store.signOut()
            closeServerSession(session.refreshToken)
            throw error
        }
    }

    /// Ferme aussi la session côté serveur, au mieux et sans attendre.
    private func closeServerSession(_ refreshToken: String) {
        let client = app.client
        Task { _ = try? await client.logout(RefreshRequest(refreshToken: refreshToken)) }
    }

    private func loadProfiles() {
        run { [self] in try await pickProfiles() }
    }

    private func pickProfiles() async throws {
        let me = try await app.repository.me()
        try Task.checkCancellation()
        switch me.profils.count {
        case 0: throw ApiError.invalid(String(localized: "Aucun profil d'écoute sur ce compte"))
        case 1: choose(me.profils[0])
        default: show(.profiles(me.profils))
        }
    }

    /// Depuis le choix du profil : oublier la session et revenir au choix du serveur.
    func changeServer() {
        abandonAction()
        store.signOut()
        show(.server)
    }

    /// Le profil choisi : l'app s'ouvre dessus (la coquille bascule dès que `profilId` est posé).
    ///
    /// Sans session (« Changer » touché pendant que le disque tourne), rien : un profil posé sans
    /// jetons resterait dans la session du prochain compte.
    func choose(_ profil: Profil) {
        guard store.session.isSignedIn else { return }
        app.repository.clearCaches()
        store.update { $0.profilId = profil.id; $0.libraryId = nil }
    }
}
