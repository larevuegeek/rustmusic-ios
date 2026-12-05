import SwiftUI

extension EnvironmentValues {
    /// Le profil actif (nil tant qu'il n'est pas chargé).
    @Entry var profil: Profil? = nil
}

struct AppRoot: View {
    @Binding var pairURL: URL?

    @Environment(AppContainer.self) private var app
    @Environment(SessionStore.self) private var store
    @Environment(Reachability.self) private var reach
    @State private var profil: Profil?
    @State private var splashDone = false
    @State private var alreadyPaired = false

    private var session: Session { store.session }
    private var ready: Bool { session.isSignedIn && session.profilId != nil }

    var body: some View {
        ZStack {
            if ready {
                // Un autre profil : coquille neuve (onglets, piles et chargements repartent de zéro)
                MainScaffold()
                    .environment(\.profil, profil)
                    .id(session.profilId)
            } else {
                OnboardingScreen(pairURL: $pairURL)
            }
            if !splashDone {
                SplashOverlay { splashDone = true }
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        // Le profil actif donne sa couleur à l'application
        .rustMusicTheme(accent: Color(hexString: session.accent) ?? .emerald, mode: session.themeMode)
        // À l'ouverture de la session et à chaque changement de profil : le profil, ses favoris
        .task(id: ProfilKey(ready: ready, profilId: session.profilId)) {
            profil = nil
            guard ready else { return }
            // Un appareil du réseau joue peut-être déjà pour ce profil : l'interface le reprend
            app.player.connect()
            await loadProfil()
            await app.repository.refreshLikes()
        }
        // Profil manqué au démarrage (serveur injoignable, rien en cache) : le reprendre au retour
        .onChange(of: reach.reconnections) {
            guard ready else { return }
            Task {
                if profil == nil { await loadProfil() }
                await app.repository.refreshLikes()
            }
        }
        // Lien d'appairage reçu alors qu'un compte est déjà ouvert : on l'écarte
        .onChange(of: pairURL) {
            if pairURL != nil, session.isSignedIn {
                pairURL = nil
                alreadyPaired = true
            }
        }
        .alert("Déjà connecté", isPresented: $alreadyPaired) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Déconnectez-vous pour appairer un autre compte.")
        }
    }

    private struct ProfilKey: Hashable { var ready: Bool; var profilId: Int64? }

    private func loadProfil() async {
        guard let me = try? await app.repository.me() else { return }
        profil = me.profils.first { $0.id == store.session.profilId }
    }
}
