import SwiftUI

// MARK: - Suivi d'écoute

/// L'autorisation sur le site de Last.fm est attendue 3 minutes au plus : 90 relances, toutes les 2 s.
private let lastfmPollInterval: Duration = .seconds(2)
private let lastfmPollAttempts = 90

/// ListenBrainz (jeton) et Last.fm (autorisation sur le site) pour le profil actif ; une fois
/// relié, on peut aussi annoncer le morceau en cours. Le serveur envoie les écoutes.
struct ScrobbleSection: View {
    var title: String?
    var data: SettingsData
    @Environment(Repository.self) private var repository
    @Environment(Navigator.self) private var nav
    @Environment(\.openURL) private var openURL
    @State private var tokenSheet = false
    @State private var lastfmWaiting = false
    /// La demande d'autorisation part : un second toucher sur « Relier » n'en ouvre pas une autre.
    @State private var lastfmStarting = false
    @State private var poll: Task<Void, Never>?
    @State private var unlink: String?

    var body: some View {
        let loaded = data.scrobble
        SettingsSection(title, note: String(localized: "Une écoute compte à la moitié du morceau ou après 4 minutes ; le serveur l'envoie aux services reliés.")) {
            if loaded.error != nil {
                // Échec du chargement : le dire et proposer de relancer, plutôt que « Non relié » et « Relier »
                SettingsFailedRow(title: String(localized: "Suivi d'écoute indisponible"), icon: "clock.arrow.circlepath", loader: loaded)
            } else {
                // Pendant le chargement, rien n'est encore dit de la liaison ni proposé
                let state = loaded.value
                let known = state != nil
                ServiceRows(
                    name: "ListenBrainz", badge: "LB", color: Color(hex: 0xEB743B), account: state?.listenbrainz,
                    notLinked: known ? String(localized: "Non relié · jeton de votre compte ListenBrainz") : "…",
                    onLink: known ? { tokenSheet = true } : nil,
                    onUnlink: { unlink = "ListenBrainz" },
                    onNowPlaying: { on in nowPlaying(lastfm: false, on) }
                )
                .sheet(isPresented: $tokenSheet) {
                    ListenBrainzTokenSheet { loaded.reload(silent: true) }
                }
                ServiceRows(
                    name: "Last.fm", badge: "fm", color: Color(hex: 0xD51007), account: state?.lastfm,
                    notLinked: !known ? "…"
                        : state?.lastfmBuiltinKey == true ? String(localized: "Non relié · autorisation sur le site de Last.fm")
                        : String(localized: "Clé d'API Last.fm à poser depuis l'interface web"),
                    onLink: state?.lastfmBuiltinKey == true ? { beginLastfm() } : nil,
                    onUnlink: { unlink = "Last.fm" },
                    onNowPlaying: { on in nowPlaying(lastfm: true, on) }
                )
                .alert("Autoriser sur Last.fm", isPresented: $lastfmWaiting) {
                    Button("Annuler", role: .cancel) {
                        poll?.cancel()
                        let repository = repository
                        Task { await repository.lastfmCancel() }
                    }
                } message: {
                    Text("Autorisez RustMusic sur la page Last.fm qui vient de s'ouvrir, puis revenez ici : la liaison se fait toute seule.")
                }
                .alert(
                    "Délier \(unlink ?? "") ?",
                    isPresented: Binding(get: { unlink != nil }, set: { if !$0 { unlink = nil } }),
                    presenting: unlink
                ) { service in
                    Button("Annuler", role: .cancel) {}
                    Button("Délier", role: .destructive) { disconnect(service) }
                } message: { _ in
                    Text("Vos prochaines écoutes ne lui seront plus envoyées.")
                }
            }
        }
    }

    private func nowPlaying(lastfm: Bool, _ on: Bool) {
        // Tout de suite à l'écran ; le serveur suit
        data.scrobble.update { s in
            if lastfm { s.lastfm?.nowPlaying = on } else { s.listenbrainz?.nowPlaying = on }
        }
        let repository = repository
        write {
            if lastfm { try await repository.lastfmNowPlaying(on) } else { try await repository.listenbrainzNowPlaying(on) }
        }
    }

    private func disconnect(_ service: String) {
        let repository = repository
        write {
            if service == "Last.fm" { try await repository.lastfmDisconnect() } else { try await repository.listenbrainzDisconnect() }
        }
    }

    /// Une écriture du suivi d'écoute, après celles déjà en route ; l'état est relu une fois la
    /// dernière arrivée (une réponse intermédiaire ne fait pas clignoter l'interrupteur).
    private func write(_ request: @escaping () async throws -> Void) {
        let loaded = data.scrobble
        let nav = nav
        data.scrobbleWrites.enqueue(request) { result, isLatest in
            if case .failure(let error) = result, !error.isCancellation { nav.show(error.readable) }
            if isLatest { loaded.reload(silent: true) }
        }
    }

    private func beginLastfm() {
        guard !lastfmStarting, !lastfmWaiting else { return }
        lastfmStarting = true
        Task {
            do {
                let url = try await repository.lastfmBegin()
                lastfmWaiting = true
                if let u = URL(string: url) { openURL(u) }
                startPolling()
            } catch {
                if !error.isCancellation { nav.show(error.readable) }
            }
            lastfmStarting = false
        }
    }

    /// On redemande au serveur tant que l'autorisation n'est pas donnée sur le site. La tâche
    /// n'est pas liée à la ligne : elle continue pendant que Safari est au premier plan.
    private func startPolling() {
        poll?.cancel()
        let repository = repository
        let loaded = data.scrobble
        poll = Task {
            for _ in 0..<lastfmPollAttempts {
                try? await Task.sleep(for: lastfmPollInterval)
                if Task.isCancelled { return }
                if let name = (try? await repository.lastfmFinish()) ?? nil {
                    lastfmWaiting = false
                    loaded.reload(silent: true)
                    nav.show(String(localized: "Last.fm relié : \(name)", comment: "%@ : nom du compte Last.fm"))
                    return
                }
            }
            // Délai dépassé : abandonner aussi la demande côté serveur
            await repository.lastfmCancel()
            lastfmWaiting = false
        }
    }
}

/// Un service de suivi : relié ou non, et l'annonce du morceau en cours une fois relié.
private struct ServiceRows: View {
    var name: String
    var badge: String
    var color: Color
    var account: ScrobbleAccount?
    var notLinked: String
    var onLink: (() -> Void)?
    var onUnlink: () -> Void
    var onNowPlaying: (Bool) -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        let leading = Text(badge)
            .font(.rm(.text, size: 13, weight: .extraBold, relativeTo: .footnote))
            .foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(color, in: .rect(cornerRadius: 9, style: .continuous))
        // Une seule ligne de liste (l'interrupteur compris) : les alertes posées dessus ne sont
        // pas répétées
        if let account {
            VStack(spacing: 6) {
                SettingRow(
                    name,
                    subtitle: ([String(localized: "Relié · \(account.userName)", comment: "Service de suivi d'écoute relié ; %@ : nom du compte")]
                        + (account.pending > 0 ? [String(localized: "\(account.pending) en attente", comment: "Écoutes pas encore envoyées au service")] : [])).joined(separator: " · "),
                    leading: { leading }
                ) {
                    TextAction(String(localized: "Délier"), color: rm.secondary, action: onUnlink)
                }
                Toggle(isOn: Binding(get: { account.nowPlaying }, set: onNowPlaying)) {
                    Text("Annoncer le morceau en cours")
                        .rmStyle(.bodyMedium)
                        .foregroundStyle(rm.soft)
                }
                .padding(.leading, 48)
                .padding(.bottom, 4)
            }
        } else {
            SettingRow(name, subtitle: notLinked, leading: { leading }) {
                if let onLink { TextAction(String(localized: "Relier"), action: onLink) }
            }
            .onTapGesture { onLink?() }
        }
    }
}

/// Relier ListenBrainz : le jeton du compte, collé ; l'erreur du serveur s'affiche dessous.
private struct ListenBrainzTokenSheet: View {
    var onLinked: () -> Void
    @Environment(Repository.self) private var repository
    @Environment(Navigator.self) private var nav
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var rm
    @State private var token = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                SettingsSection(note: String(localized: "Collez le jeton de votre compte : listenbrainz.org, menu de votre profil, « Settings ».", comment: "« Settings » : nom du menu sur le site listenbrainz.org, en anglais")) {
                    TextField("Jeton utilisateur", text: $token)
                        .font(.rm(.mono, size: 14, weight: .regular, relativeTo: .body))
                        .keyboardType(.asciiCapable)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: token) { error = nil }
                        .onSubmit(save)
                    if let error {
                        Text(error).rmStyle(.bodySmall).foregroundStyle(rm.danger)
                    }
                }
            }
            .settingsList(rm)
            .navigationTitle("Relier ListenBrainz")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if busy {
                        ProgressView()
                    } else {
                        Button("Relier", action: save)
                            .disabled(token.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        guard !busy, !token.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        busy = true
        Task {
            do {
                try await repository.listenbrainzConnect(token)
                onLinked()
                nav.show(String(localized: "ListenBrainz relié"))
                dismiss()
            } catch {
                self.error = error.readable
            }
            busy = false
        }
    }
}
