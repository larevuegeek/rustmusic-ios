import SwiftUI

@main
struct RustMusicApp: App {
    @State private var app = AppContainer.shared
    /// Lien d'appairage reçu (`rustmusic://pair?...`), en attente d'être traité par l'accueil.
    @State private var pairURL: URL?

    init() {
        // Polices Sora dans les barres de navigation, dès la première
        NavigationBarFonts.install()
    }

    var body: some Scene {
        WindowGroup {
            AppRoot(pairURL: $pairURL)
                .environment(app)
                .environment(app.store)
                .environment(app.reach)
                .environment(app.repository)
                .environment(app.player)
                .onOpenURL { url in
                    guard url.scheme == "rustmusic" else { return }
                    switch url.host() {
                    case "pair": pairURL = url
                    // Le widget : ouvrir le lecteur sur le morceau en cours
                    case "player": app.openPlayerRequested = true
                    default: break
                    }
                }
        }
    }
}
