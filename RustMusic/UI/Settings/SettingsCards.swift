import SwiftUI

// Les rubriques simples des réglages : profils, apparence, qualité, volume, serveur.

// MARK: - Profil d'écoute

/// Tous les profils du compte en rangée de disques, l'actif cerclé d'accent ; toucher un autre y passe.
struct ProfileSection: View {
    var title: String?
    var data: SettingsData
    @Environment(\.profil) private var profil

    var body: some View {
        let profils = data.me.value?.profils ?? []
        let shown = profils.isEmpty ? [profil].compactMap { $0 } : profils
        let account = data.me.value.map { String(localized: "Compte \($0.user.displayName ?? $0.user.username)", comment: "%@ : nom du compte RustMusic") }
        SettingsSection(title, note: account) {
            ProfilesRow(profils: shown)
                .listRowInsets(EdgeInsets())
        }
    }
}

private struct ProfilesRow: View {
    var profils: [Profil]
    @Environment(SessionStore.self) private var store
    @Environment(Repository.self) private var repository
    @Environment(Player.self) private var player
    @Environment(\.palette) private var rm

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 16) {
                ForEach(profils) { p in
                    let active = p.id == store.session.profilId
                    Button { switchTo(p) } label: {
                        VStack(spacing: 6) {
                            ProfileDisc(p, size: 64, active: active)
                            Text(p.name)
                                .rmStyle(.bodySmall)
                                .fontWeight(active ? .semibold : .regular)
                                .foregroundStyle(active ? rm.label : rm.secondary)
                                .lineLimit(1)
                        }
                        .frame(width: 72)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(active)
                    .accessibilityHint(active ? "" : String(localized: "Changer de profil"))
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
    }

    /// Comme sur le bureau : la lecture du profil quitté s'arrête, puis la coquille repart sur
    /// l'accueil du nouveau (AppRoot la recrée à chaque profil).
    private func switchTo(_ p: Profil) {
        player.stop()
        repository.clearCaches()
        store.update {
            $0.profilId = p.id
            $0.libraryId = nil
        }
    }
}

// MARK: - Apparence

/// Couleur d'accent, thème, onglets du bas et raccourcis masqués de l'accueil.
struct AppearanceSection: View {
    var title: String?
    @Environment(SessionStore.self) private var store
    @Environment(\.palette) private var rm

    var body: some View {
        let session = store.session
        let accent = (Color(hexString: session.accent) ?? .emerald).hexString
        SettingsSection(title) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Couleur d'accent").rmStyle(.bodyLarge)
                    Spacer()
                    Text(accentPresets.first { $0.1.hexString == accent }?.0 ?? String(localized: "Personnalisée", comment: "Couleur d'accent choisie hors des couleurs proposées"))
                        .rmStyle(.bodyMedium)
                        .foregroundStyle(rm.secondary)
                }
                HStack(spacing: 0) {
                    ForEach(accentPresets.indices, id: \.self) { i in
                        let (name, color) = accentPresets[i]
                        if i > 0 { Spacer(minLength: 4) }
                        AccentSwatch(color: color, selected: color.hexString == accent, name: name) {
                            store.update { $0.accent = color.hexString }
                        }
                    }
                }
            }
            .padding(.vertical, 8)

            Picker(selection: Binding(get: { session.themeMode }, set: { m in store.update { $0.themeMode = m } })) {
                ForEach(ThemeMode.allCases) { Text($0.label).tag($0) }
            } label: {
                Text("Thème").rmStyle(.bodyLarge)
            }
            .pickerStyle(.menu)

            // Onglets du bas : leur choix et leur ordre, sur un écran à part. Sur iPad, la barre est en haut
            NavigationLink(value: Route.tabsSettings) {
                SettingRow(UIDevice.current.userInterfaceIdiom == .pad ? String(localized: "Onglets") : String(localized: "Onglets du bas"), subtitle: AppTab.from(session.bottomTabs).map(\.label).joined(separator: " · "), icon: nil, subtitleLines: 1)
            }

            // Raccourcis masqués de l'accueil (par appui long), pour ce profil
            let prefix = "\(session.profilId ?? 0)|"
            let hidden = session.hiddenShortcuts.filter { $0.hasPrefix(prefix) }.count
            SettingRow(
                String(localized: "Raccourcis de l'accueil"),
                subtitle: hidden == 0 ? String(localized: "Appui long sur un raccourci pour le masquer") : String(localized: "\(hidden) raccourcis masqués"),
                icon: nil, subtitleLines: nil
            ) {
                if hidden > 0 {
                    TextAction(String(localized: "Tout réafficher")) {
                        store.update { s in s.hiddenShortcuts = s.hiddenShortcuts.filter { !$0.hasPrefix(prefix) } }
                    }
                }
            }
        }
    }
}

/// Une pastille de couleur d'accent ; la choisie cerclée de l'encre du thème.
private struct AccentSwatch: View {
    var color: Color
    var selected: Bool
    var name: String
    var action: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(color)
                .padding(selected ? 4 : 0)
                .overlay { Circle().strokeBorder(selected ? rm.label : .clear, lineWidth: 2) }
                .frame(width: 26, height: 26)
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .sensoryFeedback(.selection, trigger: selected) { _, now in now }
    }
}

// MARK: - Qualité d'écoute

/// Qualité d'écoute en Wi-Fi et en réseau mobile, chacune avec son menu de choix.
struct QualitySection: View {
    var title: String?
    @Environment(SessionStore.self) private var store

    var body: some View {
        SettingsSection(
            title,
            note: String(localized: "« Sans perte » envoie le fichier d'origine quand l'iPhone sait le lire (FLAC, MP3, AAC, ALAC, WAV). Les autres formats (DSD, SACD, APE, Opus…) sont convertis en FLAC par le serveur.")
        ) {
            QualityRow(title: "Wi-Fi", icon: "wifi", quality: store.session.wifiQuality) { q in
                store.update { $0.wifiQuality = q }
            }
            QualityRow(title: String(localized: "Réseau mobile"), icon: "cellularbars", quality: store.session.cellularQuality) { q in
                store.update { $0.cellularQuality = q }
            }
        }
    }
}

/// Qualité d'un réseau : la valeur et son étiquette plate ; toucher ouvre le menu de choix.
private struct QualityRow: View {
    var title: String
    var icon: String
    var quality: StreamQuality
    var onPick: (StreamQuality) -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        let lossless = quality == .lossless
        let all = StreamQuality.allCases
        ChoiceMenu(
            String(localized: "Qualité · \(title)", comment: "Titre du menu de qualité ; %@ : « Wi-Fi » ou « Réseau mobile »"), options: all.map(\.label), selected: all.firstIndex(of: quality) ?? 0,
            subtitles: all.map(\.detail), onSelect: { onPick(all[$0]) }
        ) {
            SettingRow(title, subtitle: quality.label, icon: icon, subtitleLines: nil) {
                FlatTag(
                    lossless ? String(localized: "SANS PERTE", comment: "Étiquette en capitales : qualité sans perte") : "AAC \(quality.bitrate ?? 0)",
                    foreground: lossless ? rm.lossless : rm.secondary,
                    background: lossless ? rm.losslessBg : rm.label.opacity(0.07)
                )
            }
        }
        .tint(rm.label)
    }
}

// MARK: - Volume

/// Normalisation du volume (ReplayGain), au menu de choix.
struct VolumeSection: View {
    var title: String?
    @Environment(SessionStore.self) private var store
    @Environment(\.palette) private var rm

    var body: some View {
        let all = Normalization.allCases
        let current = store.session.normalization
        SettingsSection(
            title,
            note: String(localized: "Tous les morceaux sortent au même niveau, d'après leurs infos ReplayGain. Ceux qui n'en ont pas sont réglés au niveau moyen de la bibliothèque.")
        ) {
            ChoiceMenu(
                String(localized: "Normaliser le volume"), options: all.map(\.label), selected: all.firstIndex(of: current) ?? 0,
                subtitles: all.map(\.detail), onSelect: { i in store.update { $0.normalization = all[i] } }
            ) {
                SettingRow(String(localized: "Normaliser le volume"), subtitle: current.label, icon: "speaker.wave.2", subtitleLines: nil) {
                    SettingsMenuChevron()
                }
            }
            .tint(rm.label)
        }
    }
}

// MARK: - Serveur

/// Le serveur : son nom, son adresse et l'état du réseau ; pour un administrateur, les appareils
/// du réseau (AirPlay, UPnP) que le serveur peut chercher.
struct ServerSection: View {
    var title: String?
    var data: SettingsData
    @Environment(SessionStore.self) private var store
    @Environment(Reachability.self) private var reach
    @Environment(\.palette) private var rm

    var body: some View {
        let session = store.session
        SettingsSection(title) {
            HStack(spacing: 14) {
                RowIcon("server.rack")
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.serverName ?? "RustMusic Server").rmStyle(.bodyLarge)
                    Text(session.serverUrl.map { $0.components(separatedBy: "://").last ?? $0 } ?? "")
                        .font(.rm(.mono, size: 12, weight: .regular, relativeTo: .caption))
                        .foregroundStyle(rm.secondary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // L'état du réseau, pas celui du compte : /me peut venir du cache hors ligne
                ServerStatus(online: reach.state == .online && data.me.value != nil, known: reach.state == .online && data.me.error == nil)
            }
            .padding(.vertical, 6)
        }
        if let network = data.network.value {
            NetworkPlayersSection(data: data, settings: network)
        }
    }
}

private struct ServerStatus: View {
    var online: Bool
    /// Faux : hors ligne pour sûr ; vrai sans `online` : on ne sait pas encore.
    var known: Bool
    @Environment(\.palette) private var rm

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(online ? rm.accent : rm.tertiary).frame(width: 6, height: 6)
            Text(online ? String(localized: "Connecté", comment: "État du serveur") : !known ? String(localized: "Hors ligne", comment: "État du serveur") : "…")
                .rmStyle(.labelMedium)
                .foregroundStyle(online ? rm.accentText : rm.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(online ? rm.accentSoft : rm.surfaceHigh, in: .capsule)
    }
}

/// Les familles d'appareils du réseau que le serveur cherche (réglage du serveur, réservé aux
/// administrateurs : la rubrique n'apparaît pas pour les autres).
private struct NetworkPlayersSection: View {
    var data: SettingsData
    var settings: NetworkSettings
    @Environment(AppContainer.self) private var app
    @Environment(Navigator.self) private var nav

    var body: some View {
        SettingsSection(
            String(localized: "Sur le réseau", comment: "Rubrique : appareils du réseau local (AirPlay, UPnP)"),
            note: String(localized: "La musique part du serveur vers l'appareil choisi ; ce téléphone devient la télécommande.")
        ) {
            Toggle(isOn: binding(\.airplay)) {
                SettingRow("AirPlay", icon: "airplayaudio")
            }
            Toggle(isOn: binding(\.upnp)) {
                SettingRow("UPnP / DLNA", icon: "hifispeaker.2")
            }
        }
    }

    /// Tout de suite à l'écran ; le serveur suit, une écriture après l'autre (voir `SerialWrites`).
    private func binding(_ key: WritableKeyPath<NetworkSettings, Bool>) -> Binding<Bool> {
        Binding(get: { settings[keyPath: key] }, set: { on in
            var next = settings
            next[keyPath: key] = on
            let network = data.network
            let client = app.client
            let nav = nav
            network.set(next)
            data.networkWrites.enqueue({ try await client.saveNetworkSettings(next).unwrap() }) { result, isLatest in
                switch result {
                case .success(let saved):
                    if isLatest { network.set(saved) }
                case .failure(let error):
                    if !error.isCancellation { nav.show(error.readable) }
                    if isLatest { network.reload(silent: true) }
                }
            }
        })
    }
}
