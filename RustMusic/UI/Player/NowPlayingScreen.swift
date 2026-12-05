import SwiftUI

/// Les vues du lecteur plein écran : la pochette, ou un des panneaux de la barre du bas.
private enum Panel: Hashable {
    case artwork, lyrics, info, queue
}

/// Les panneaux de la barre du bas, dans l'ordre.
private let panelTabs: [(panel: Panel, icon: String, label: String)] = [
    (.lyrics, "quote.bubble.fill", String(localized: "Paroles")),
    (.info, "info.circle.fill", String(localized: "Infos", comment: "Panneau du lecteur : la fiche du morceau")),
    (.queue, "music.note.list", String(localized: "À suivre", comment: "Panneau du lecteur : la file d'attente")),
]

/// Au-delà de ce glissement vers le bas, le lecteur se ferme.
private let closeThreshold: CGFloat = 160

/// Largeur à partir de laquelle (à l'horizontale) le lecteur passe sur deux colonnes : la tablette.
private let twoColumnsMinWidth: CGFloat = 840

/// Le lecteur plein écran, présenté par la coquille (`fullScreenCover`, transition zoom depuis le
/// mini-lecteur). Toujours sombre, quel que soit le thème : le fond est la pochette floutée, aux
/// couleurs de la pochette. Chaque partie ne lit que l'état du lecteur qu'elle affiche (morceau,
/// boutons, position) : un événement de lecture ne redessine que ce qui en dépend.
struct NowPlayingScreen: View {
    @Environment(Player.self) private var player
    @Environment(SessionStore.self) private var store

    var body: some View {
        Group {
            if let track = player.current {
                NowPlayingContent(initial: track)
            } else {
                Color.nightInk.ignoresSafeArea()
            }
        }
        // Fond sombre : la palette sombre, à l'accent choisi, même en thème clair
        .environment(\.palette, .dark(accent: Color(hexString: store.session.accent) ?? .emerald))
        .environment(\.colorScheme, .dark)
        .foregroundStyle(onPlayer)
    }
}

/// Le lecteur d'un morceau : mise en page (une ou deux colonnes), panneaux, feuilles et geste
/// de fermeture. Les parties (barre du haut, pochette, titre, contrôles, panneaux) sont des vues
/// à part : pendant le glissement, seul ce conteneur est réévalué.
private struct NowPlayingContent: View {
    @Environment(Player.self) private var player
    @Environment(Navigator.self) private var nav
    @Environment(\.dismiss) private var dismiss
    @State private var panel = Panel.artwork
    @State private var sleepMenu = false
    // Ici plutôt que dans la barre du haut : le choix ouvert survit au passage d'une à deux colonnes
    @State private var outputMenu = false
    /// Le menu du morceau : présenté d'ici (la coquille ne peut pas présenter par-dessus le lecteur).
    @State private var menuTrack: Track?
    @State private var colors: CoverColors
    /// Glisser vers le bas pour fermer (revient en place si le geste est abandonné).
    @GestureState(resetTransaction: Transaction(animation: .spring(response: 0.35, dampingFraction: 0.6)))
    private var drag: CGFloat = 0

    init(initial: Track) {
        _colors = State(initialValue: knownArtColors(initial.thumbnailPath, seed: initial.album ?? initial.title))
    }

    var body: some View {
        @Bindable var nav = nav
        if let track = player.current {
            GeometryReader { geo in
                // Tablette à l'horizontale : le lecteur à gauche, paroles, infos ou file d'attente à droite
                let twoColumns = geo.size.width >= twoColumnsMinWidth && geo.size.width > geo.size.height
                Group {
                    if twoColumns {
                        wideLayout(track, width: geo.size.width)
                    } else {
                        phoneLayout(track, wide: geo.size.width >= wideMinWidth)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .background { PlayerBackdrop(track: track, colors: colors) }
            // Les coins s'arrondissent pendant le glissement ; le masque déborde des zones sûres,
            // sinon il couperait le fond en bandes noires en haut et en bas de l'écran
            .mask { RoundedRectangle(cornerRadius: min(drag / 4, 40), style: .continuous).ignoresSafeArea() }
            .overlay(alignment: .bottom) { ToastHost(toast: $nav.toast) }
            .offset(y: drag)
            .scaleEffect(1 - min(drag / (closeThreshold * 3), 0.08))
            .artColors(track.thumbnailPath, seed: track.album ?? track.title, into: $colors)
            .sheet(isPresented: $sleepMenu) { SleepTimerSheet() }
            .outputPicker(isPresented: $outputMenu)
            .sheet(item: $menuTrack) { TrackMenuSheet(track: $0, onRemove: nil) }
            .accessibilityAction(.escape) { dismiss() }
        }
    }

    // MARK: Mises en page

    /// `wide` : une tablette à la verticale. La barre du haut garde toute la largeur ; le reste
    /// (pochette, panneaux, contrôles) tient dans une colonne centrée, à la largeur des réglages.
    private func phoneLayout(_ track: Track, wide: Bool) -> some View {
        VStack(spacing: 0) {
            topBar(track)
            VStack(spacing: 0) {
                ZStack {
                    switch panel {
                    case .artwork:
                        VStack(spacing: 0) {
                            BigArtwork(track: track, colors: colors)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(.rect)
                                .gesture(dismissGesture)
                            PlayerTitleRow(track: track)
                        }
                        .transition(.opacity)
                    default:
                        VStack(spacing: 0) {
                            CompactHeader(track: track)
                                .contentShape(.rect)
                                .gesture(dismissGesture)
                            panelView(panel, track: track)
                        }
                        .transition(.opacity)
                    }
                }
                .frame(maxHeight: .infinity)
                .animation(.easeInOut(duration: 0.25), value: panel)

                PlayerScrubber()
                PlayerControlsRow().padding(.top, 16)
                // Sur un appareil du réseau, les touches de l'iPhone n'y changent rien : sa réglette ici
                if player.output != nil {
                    VolumeControl(remote: true, width: 220).padding(.top, 6)
                }
                UpNextCard(open: panel == .queue) { toggle(.queue) }
                    .padding(.top, 14)
                PlayerActionsRow(
                    lyricsOpen: panel == .lyrics, infoOpen: panel == .info,
                    onLyrics: { toggle(.lyrics) }, onInfo: { toggle(.info) },
                    onOutput: { outputMenu = true }, onSleep: { sleepMenu = true }
                )
                .padding(.top, 8)
            }
            .frame(maxWidth: wide ? 680 : .infinity)
        }
        .padding(.horizontal, 24)
    }

    private func wideLayout(_ track: Track, width: CGFloat) -> some View {
        // À droite, toujours un panneau : la file d'attente quand aucun n'est choisi
        let side = panel == .artwork ? Panel.queue : panel
        return VStack(spacing: 0) {
            topBar(track)
            HStack(spacing: 48) {
                VStack(spacing: 0) {
                    BigArtwork(track: track, colors: colors)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(.rect)
                        .gesture(dismissGesture)
                    PlayerTitleRow(track: track)
                    PlayerScrubber()
                    PlayerControlsRow().padding(.top, 16)
                    // Le lecteur couvre la barre du bas : le volume est ici
                    VolumeControl(remote: player.output != nil, width: 220).padding(.top, 6)
                    // Les panneaux ont leur barre à droite : ici, sortie audio et minuterie seules
                    PlayerActionsRow(panels: false, onOutput: { outputMenu = true }, onSleep: { sleepMenu = true })
                        .padding(.top, 10)
                }
                .frame(width: max(0, (width - 48 - 64) * 0.46))
                VStack(spacing: 0) {
                    PanelBar(panel: side) { p in panel = p }
                        .padding(.top, 4)
                        .padding(.bottom, 8)
                    ZStack { panelView(side, track: track).id(side).transition(.opacity) }
                        .frame(maxHeight: .infinity)
                        .animation(.easeInOut(duration: 0.25), value: side)
                }
            }
            .padding(.bottom, 16)
        }
        .padding(.horizontal, 32)
    }

    @ViewBuilder
    private func panelView(_ panel: Panel, track: Track) -> some View {
        switch panel {
        case .lyrics: LyricsPanel(track: track)
        case .info: InfoPanel(track: track)
        default: QueuePanel()
        }
    }

    /// Ouvre le panneau `p` à la place de la pochette, ou revient à la pochette s'il l'est déjà.
    private func toggle(_ p: Panel) {
        panel = panel == p ? .artwork : p
    }

    private func topBar(_ track: Track) -> some View {
        PlayerTopBar(
            track: track,
            onClose: { dismiss() },
            onMenu: { menuTrack = track }
        )
        .contentShape(.rect)
        .gesture(dismissGesture)
    }

    // MARK: Fermeture par glissement

    private var dismissGesture: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($drag) { value, state, _ in
                // Vers le bas seulement, et seulement si le geste est surtout vertical
                guard abs(value.translation.height) > abs(value.translation.width) else { return }
                state = max(0, value.translation.height)
            }
            .onEnded { value in
                if value.translation.height > closeThreshold || value.predictedEndTranslation.height > closeThreshold * 2.5 {
                    dismiss()
                }
            }
    }
}

// MARK: - Barre des panneaux

/// Paroles, Infos, À suivre : capsule de verre comme la barre d'onglets, pastille qui glisse sous
/// le panneau ouvert (aucune quand c'est la pochette).
private struct PanelBar: View {
    var panel: Panel
    var onToggle: (Panel) -> Void

    var body: some View {
        GlassSegmentedBar(count: panelTabs.count, selected: panelTabs.firstIndex { $0.panel == panel } ?? -1, fadePill: true) { i in
            let tab = panelTabs[i]
            let active = tab.panel == panel
            Button { onToggle(tab.panel) } label: {
                HStack(spacing: 7) {
                    Image(systemName: tab.icon).font(.system(size: 15, weight: .semibold))
                    Text(tab.label).font(.rm(.text, size: 13, weight: .semibold, relativeTo: .footnote)).lineLimit(1)
                }
                .foregroundStyle(active ? onPlayer : onPlayer.opacity(0.62))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(active ? [.isSelected, .isButton] : .isButton)
        }
        .frame(height: 44)
        .padding(4)
        .liquidGlass(Capsule(), shadow: 14)
        .sensoryFeedback(.selection, trigger: panel)
    }
}
