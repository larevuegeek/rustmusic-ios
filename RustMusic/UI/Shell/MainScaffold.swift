import SwiftUI

/// La coquille de l'app connectée : les onglets (barre Liquid Glass d'iOS 26), une pile de
/// navigation par onglet, le mini-lecteur flottant au-dessus de la barre, le lecteur plein écran,
/// le menu d'un morceau et les messages brefs.
struct MainScaffold: View {
    @Environment(AppContainer.self) private var app
    @Environment(SessionStore.self) private var store
    @Environment(Player.self) private var player
    @Environment(Reachability.self) private var reach
    @Environment(\.palette) private var rm
    @State private var nav = Navigator()
    /// Clavier ouvert : le mini-lecteur s'efface, sinon il recouvre le champ de recherche.
    @State private var keyboardUp = false
    @Namespace private var playerZoom

    private var tabs: [AppTab] { AppTab.from(store.session.bottomTabs) }

    var body: some View {
        @Bindable var nav = nav
        TabView(selection: tabSelection) {
            ForEach(tabs) { tab in
                Tab(tab.label, systemImage: tab.icon, value: tab, role: tab == .search ? .search : nil) {
                    NavigationStack(path: nav.path(for: tab)) {
                        root(tab)
                            .navigationDestination(for: Route.self) { destination($0) }
                    }
                    // Le mini-lecteur flotte au-dessus de la barre d'onglets, dans chaque onglet ;
                    // seul celui de l'onglet ouvert sert de départ au zoom du lecteur
                    .safeAreaBar(edge: .bottom) {
                        if !keyboardUp {
                            MiniPlayer { nav.playerOpen = true }
                                .matchedTransitionSource(id: tab == nav.tab ? "player" : "player-\(tab.rawValue)", in: playerZoom)
                                // Aligné sur les bords de la barre d'onglets de l'iPhone
                                .padding(.horizontal, 21)
                                .padding(.bottom, 8)
                                .animation(.spring(duration: 0.35), value: player.current == nil)
                                .transition(.opacity)
                        }
                    }
                }
            }
        }
        .modifier(SearchTabActivation())
        .fullScreenCover(isPresented: $nav.playerOpen) {
            NowPlayingScreen()
                .navigationTransition(.zoom(sourceID: "player", in: playerZoom))
                .environment(nav)
        }
        .sheet(item: $nav.menuTrack) { track in
            TrackMenuSheet(track: track, onRemove: nav.menuRemove)
                .environment(nav)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            withAnimation(.easeOut(duration: 0.2)) { keyboardUp = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation(.easeOut(duration: 0.2)) { keyboardUp = false }
        }
        .overlay(alignment: .top) { ReachBanner() }
        .overlay(alignment: .bottom) { ToastHost(toast: $nav.toast) }
        .environment(nav)
        .background(rm.background.ignoresSafeArea())
        // Les erreurs de lecture passent par le même bandeau que les autres messages
        .onChange(of: player.toast) {
            if let t = player.toast { nav.toast = t; player.toast = nil }
        }
        // Plus rien à jouer (arrêt, changement de profil) : le lecteur plein écran se referme
        .onChange(of: player.current == nil) {
            if player.current == nil { nav.playerOpen = false }
        }
        // Au démarrage, la dernière écoute attend dans le mini-lecteur, en pause
        .task { await app.restoreLastListen() }
        // Le widget a été touché : le lecteur plein écran, s'il y a un morceau
        .task(id: app.openPlayerRequested) {
            guard app.openPlayerRequested else { return }
            app.openPlayerRequested = false
            if player.current == nil {
                await app.restoreLastListen()
                // La reprise passe par la file des commandes du lecteur : la laisser arriver (2 s au plus)
                for _ in 0..<20 where player.current == nil {
                    guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
                }
            }
            if player.current != nil { nav.playerOpen = true }
        }
    }

    /// Toucher l'onglet ouvert ramène à sa page de départ.
    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { nav.tab },
            set: { selected in
                if selected == nav.tab { nav.popToRoot(selected) } else { nav.tab = selected }
            }
        )
    }

    @ViewBuilder
    private func root(_ tab: AppTab) -> some View {
        switch tab {
        case .home: HomeScreen()
        case .mixes: MixesScreen()
        case .library: LibraryScreen()
        case .search: SearchScreen()
        default: LibrarySectionScreen(section: tab.section ?? "Albums")
        }
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        case .album(let library, let id): AlbumScreen(library: library, id: id)
        case .artist(let library, let id): ArtistScreen(library: library, id: id)
        case .playlist(let id): PlaylistScreen(id: id)
        case .liked: LikedScreen()
        case .mixEditor(let id): MixEditorScreen(id: id)
        case .mix(let mix): MixScreen(route: mix)
        case .genre(let name): GenreScreen(name: name)
        case .albums: AlbumsScreen()
        case .playlists: PlaylistsScreen()
        case .section(let s): LibrarySectionScreen(section: s)
        case .settings: SettingsScreen()
        case .tabsSettings: TabsSettingsScreen()
        }
    }
}

/// Hors ligne, ou serveur injoignable : une pastille discrète, avec « Réessayer ».
struct ReachBanner: View {
    @Environment(Reachability.self) private var reach
    @Environment(\.palette) private var rm

    var body: some View {
        Group {
            if reach.state != .online {
                HStack(spacing: 8) {
                    Image(systemName: reach.state == .noNetwork ? "wifi.slash" : "exclamationmark.icloud")
                    Text(reach.state == .noNetwork ? "Hors ligne" : "Serveur injoignable")
                        .rmStyle(.labelMedium)
                    if reach.state == .serverDown {
                        Button("Réessayer") { reach.retry() }
                            .rmStyle(.labelMedium)
                            .foregroundStyle(rm.accentText)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .glassEffect(.regular, in: .capsule)
                .padding(.top, 4)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: reach.state)
    }
}

/// Le bandeau des messages brefs, qui s'efface seul.
struct ToastHost: View {
    @Binding var toast: Toast?

    /// Le temps d'affichage d'un message.
    private static let lifetime: Duration = .seconds(3)
    /// Marge sous le bandeau : au-dessus de la barre d'onglets et du mini-lecteur.
    private static let bottomClearance: CGFloat = 150

    var body: some View {
        Group {
            if let toast {
                Text(toast.message)
                    .rmStyle(.bodyMedium)
                    .multilineTextAlignment(.center)
                    // Sur iPad, un bandeau, pas une barre d'un bord à l'autre
                    .frame(maxWidth: 520)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .glassEffect(.regular, in: .rect(cornerRadius: 16))
                    .padding(.horizontal, 16)
                    .padding(.bottom, Self.bottomClearance)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: toast.id) {
                        // Annulée quand un autre message arrive : c'est lui qui repart pour 3 s
                        guard (try? await Task.sleep(for: Self.lifetime)) != nil else { return }
                        withAnimation { self.toast = nil }
                    }
                    .onTapGesture { withAnimation { self.toast = nil } }
            }
        }
        .animation(.spring(duration: 0.35), value: toast)
    }
}

/// iOS 27 laisse l'onglet Rechercher dans la barre avec les autres et range le champ en haut,
/// caché tant qu'on ne tire pas la page : ouvrir l'onglet active donc le champ, qui vient en bas
/// comme sur iOS 26. Sur iOS 26, le champ est déjà là quand l'onglet est ouvert : rien ne change.
private struct SearchTabActivation: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 27, *) {
            content.tabViewSearchActivation(.searchTabSelection)
        } else {
            content
        }
    }
}
