import SwiftUI

/// Les rubriques des réglages : une seule page sur téléphone, une barre latérale sur grand écran.
enum SettingsPane: String, CaseIterable, Identifiable, Hashable {
    case profile, appearance, quality, volume, storage, scrobble, library, security, server

    var id: String { rawValue }

    var label: String {
        switch self {
        case .profile: String(localized: "Profil d'écoute")
        case .appearance: String(localized: "Apparence")
        case .quality: String(localized: "Qualité d'écoute")
        case .volume: String(localized: "Volume", comment: "Rubrique des réglages : normalisation du volume")
        case .storage: String(localized: "Stockage")
        case .scrobble: String(localized: "Suivi d'écoute")
        case .library: String(localized: "Ma bibliothèque")
        case .security: String(localized: "Sécurité")
        case .server: String(localized: "Serveur")
        }
    }

    var icon: String {
        switch self {
        case .profile: "person.crop.circle"
        case .appearance: "paintpalette"
        case .quality: "waveform"
        case .volume: "speaker.wave.2"
        case .storage: "internaldrive"
        case .scrobble: "clock.arrow.circlepath"
        case .library: "music.note.house"
        case .security: "lock"
        case .server: "server.rack"
        }
    }
}

/// Ce que chargent les réglages, partagé par les rubriques (une page sur téléphone, une rubrique
/// à la fois sur grand écran : les données restent quand on passe de l'une à l'autre).
@Observable
final class SettingsData {
    let me = Loader<MeResponse>()
    let libraries = Loader<[Library]>()
    let stats = Loader<(LibraryStats, String?)>()
    let scrobble = Loader<ScrobbleState>()
    let sessions = Loader<[DeviceSession]>()
    let twoFactor = Loader<TwoFactorStatus>()
    /// Les appareils du réseau (AirPlay, UPnP) activés sur le serveur ; en échec (403) pour qui
    /// n'est pas administrateur.
    let network = Loader<NetworkSettings>()

    /// Les écritures de chaque réglage du serveur, l'une après l'autre.
    let scrobbleWrites = SerialWrites()
    let networkWrites = SerialWrites()
}

/// Des écritures vers le serveur, faites l'une après l'autre dans l'ordre demandé.
///
/// Deux bascules rapides envoyées en parallèle pouvaient se croiser : le serveur recevait la
/// seconde avant la première (et gardait l'ancien réglage), ou la réponse de la première, arrivée
/// après celle de la seconde, remettait l'écran sur l'ancien état. Ici chacune attend la
/// précédente, et `then` dit si une autre a été demandée depuis (`isLatest` faux) : seule la
/// dernière doit montrer sa réponse.
final class SerialWrites {
    private var tail: Task<Void, Never>?
    private var requested = 0

    func enqueue<T>(
        _ write: @escaping () async throws -> T,
        then: @escaping (_ result: Result<T, Error>, _ isLatest: Bool) -> Void
    ) {
        requested += 1
        let ticket = requested
        let previous = tail
        tail = Task {
            await previous?.value
            let result: Result<T, Error>
            do { result = .success(try await write()) } catch { result = .failure(error) }
            then(result, ticket == requested)
        }
    }

    /// Attend la fin des écritures déjà demandées.
    func settle() async {
        await tail?.value
    }
}

/// La politique de confidentialité des apps (exigée par les stores), sur le site, dans la langue de
/// l'app : le français à la racine, les autres langues sous leur code.
let privacyPolicyURL: URL = {
    let language = Bundle.main.preferredLocalizations.first.map { String($0.prefix(2)) } ?? "en"
    let path = switch language {
    case "fr": "privacy/apps"
    case "es", "de", "it": "\(language)/privacy/apps"
    default: "en/privacy/apps"
    }
    return URL(string: "https://rustmusic.dev/\(path)")!
}()

/// Le libellé du lien vers la politique de confidentialité.
private let privacyPolicyLabel = String(localized: "Politique de confidentialité")

/// « RustMusic pour iOS 0.1.0 ».
private let versionLine = String(localized: "RustMusic pour iOS \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")")

struct SettingsScreen: View {
    @Environment(AppContainer.self) private var app
    @Environment(Repository.self) private var repository
    @Environment(Player.self) private var player
    @Environment(\.palette) private var rm
    @State private var data = SettingsData()
    @State private var confirmLogout = false
    @State private var width: CGFloat = 0

    var body: some View {
        Group {
            if width >= 760 {
                SettingsSidebarLayout(data: data, onLogout: { confirmLogout = true })
            } else {
                List {
                    ForEach(SettingsPane.allCases) { pane in
                        SettingsPaneContent(pane: pane, data: data, titled: true)
                    }
                    SettingsSection {
                        Button { confirmLogout = true } label: {
                            SettingRow(String(localized: "Se déconnecter"), icon: "rectangle.portrait.and.arrow.right", titleColor: rm.danger)
                        }
                        .buttonStyle(RowPressStyle())
                    }
                    Section {
                        EmptyView()
                    } footer: {
                        VStack(spacing: 10) {
                            Text(versionLine)
                                .font(.rm(.mono, size: 11, weight: .medium, relativeTo: .caption2))
                                .foregroundStyle(rm.tertiary)
                            Link(destination: privacyPolicyURL) {
                                Text(privacyPolicyLabel)
                                    .rmStyle(.bodySmall)
                                    .underline()
                                    .foregroundStyle(rm.secondary)
                                    .padding(.vertical, 6)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .settingsList(rm)
                .navigationTitle("Réglages")
                .navigationBarTitleDisplayMode(.large)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .settingsLoads(data, repository: repository, player: player)
        .alert("Se déconnecter ?", isPresented: $confirmLogout) {
            Button("Annuler", role: .cancel) {}
            Button("Se déconnecter", role: .destructive) { signOut() }
        } message: {
            Text("Cet appareil sera retiré des appareils connectés de votre compte.")
        }
    }

    /// D'abord sur l'appareil, tout de suite ; puis le serveur, au mieux et hors de l'écran : un
    /// serveur lent ou injoignable ne doit pas empêcher de se déconnecter.
    private func signOut() {
        let refresh = app.store.session.refreshToken
        let client = app.client
        app.endSession()
        if let refresh {
            Task.detached { _ = try? await client.logout(RefreshRequest(refreshToken: refresh)) }
        }
    }
}

extension View {
    /// Les chargements des réglages, posés une fois sur l'écran.
    fileprivate func settingsLoads(_ data: SettingsData, repository: Repository, player: Player) -> some View {
        self
            .load(data.me, library: false) { try await repository.me() }
            .load(data.libraries, library: false) { try await repository.libraries(force: true) }
            .load(data.stats) { try await repository.libraryStats() }
            .load(data.scrobble, library: false) { try await repository.scrobbleState() }
            .load(data.sessions, library: false) {
                try await repository.sessions().sorted {
                    if $0.current != $1.current { return $0.current }
                    return ($0.lastUsedAt ?? "") > ($1.lastUsedAt ?? "")
                }
            }
            .load(data.twoFactor, library: false) { try await repository.twoFactor() }
            .load(data.network, library: false) { try await player.networkSettings() }
    }
}

/// Le contenu d'une rubrique : ses sections, titrées (`titled`) sur la page unique du téléphone.
struct SettingsPaneContent: View {
    var pane: SettingsPane
    var data: SettingsData
    var titled: Bool

    var body: some View {
        let title = titled ? pane.label : nil
        switch pane {
        case .profile: ProfileSection(title: title, data: data)
        case .appearance: AppearanceSection(title: title)
        case .quality: QualitySection(title: title)
        case .volume: VolumeSection(title: title)
        case .storage: StorageSection(title: title)
        case .scrobble: ScrobbleSection(title: title, data: data)
        case .library: LibraryStatsSection(title: title, data: data)
        case .security: SecuritySection(title: title, data: data)
        case .server: ServerSection(title: title, data: data)
        }
    }
}

/// Les réglages des grands écrans, comme sur une tablette : à gauche le profil et la liste des
/// rubriques, à droite la rubrique choisie dans une colonne lisible.
private struct SettingsSidebarLayout: View {
    var data: SettingsData
    var onLogout: () -> Void
    @Environment(\.profil) private var profil
    @Environment(\.palette) private var rm
    @State private var pane: SettingsPane = .appearance

    var body: some View {
        HStack(spacing: 0) {
            List {
                Section {
                    // Le profil actif en tête, comme le compte en haut des réglages d'une tablette
                    sidebarButton(.profile) {
                        HStack(spacing: 12) {
                            if let profil { ProfileDisc(profil, size: 52, active: true) }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(profil?.name ?? String(localized: "Profil", comment: "Profil d'écoute, à défaut de son nom"))
                                    .rmStyle(.titleMedium)
                                    .lineLimit(1)
                                if let user = data.me.value?.user {
                                    Text("Compte \(user.displayName ?? user.username)")
                                        .rmStyle(.bodySmall)
                                        .foregroundStyle(rm.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 4)
                    }
                }
                Section {
                    ForEach(SettingsPane.allCases.dropFirst()) { p in
                        sidebarButton(p) {
                            Label {
                                Text(p.label).rmStyle(.bodyLarge)
                            } icon: {
                                Image(systemName: p.icon).foregroundStyle(p == pane ? rm.accentText : rm.secondary)
                            }
                        }
                    }
                }
                Section {
                    // Les règles de confidentialité : une rubrique comme les autres, qui ouvre le site
                    Link(destination: privacyPolicyURL) {
                        Label {
                            Text(privacyPolicyLabel).rmStyle(.bodyLarge).foregroundStyle(rm.label)
                        } icon: {
                            Image(systemName: "hand.raised").foregroundStyle(rm.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(RowPressStyle())
                    .listRowSeparator(.hidden)
                }
                .listRowBackground(Color.clear)
                Section {
                    Button(action: onLogout) {
                        Label {
                            Text("Se déconnecter").rmStyle(.bodyLarge)
                        } icon: {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                        }
                        .foregroundStyle(rm.danger)
                    }
                    .buttonStyle(RowPressStyle())
                    .listRowSeparator(.hidden)
                } footer: {
                    Text(versionLine)
                        .font(.rm(.mono, size: 11, weight: .medium, relativeTo: .caption2))
                        .foregroundStyle(rm.tertiary)
                }
                .listRowBackground(Color.clear)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .frame(width: 320)

            Rectangle().fill(rm.separator).frame(width: 1).ignoresSafeArea()

            // La rubrique, centrée dans une colonne de 680 pt au plus
            GeometryReader { geo in
                List {
                    Section {
                        EmptyView()
                    } header: {
                        Text(pane.label)
                            .rmStyle(.headlineMedium)
                            .foregroundStyle(rm.label)
                            .textCase(nil)
                            .padding(.leading, -4)
                    }
                    SettingsPaneContent(pane: pane, data: data, titled: false)
                }
                .contentMargins(.horizontal, max(0, (geo.size.width - 680) / 2), for: .scrollContent)
                .settingsList(rm)
                .id(pane)
                .transition(.opacity)
            }
            .animation(.easeOut(duration: 0.2), value: pane)
        }
        .background(rm.background.ignoresSafeArea())
        .navigationTitle("Réglages")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Une rubrique de la barre latérale : la choisie sur un fond voilé.
    private func sidebarButton<Content: View>(_ p: SettingsPane, @ViewBuilder content: () -> Content) -> some View {
        Button { pane = p } label: {
            content()
                .foregroundStyle(rm.label)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowSeparator(.hidden)
        .listRowBackground(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(p == pane ? rm.label.opacity(0.08) : .clear)
        )
        .accessibilityAddTraits(p == pane ? .isSelected : [])
    }
}
