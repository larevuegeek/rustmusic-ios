import SwiftUI

// MARK: - Sécurité

/// Appareils connectés (révocables), mot de passe, double authentification.
struct SecuritySection: View {
    var title: String?
    var data: SettingsData
    @Environment(\.palette) private var rm
    @State private var password = false

    var body: some View {
        let list = data.sessions.value ?? []
        SettingsSection(title) {
            NavigationLink {
                DevicesPage(data: data)
            } label: {
                SettingRow(String(localized: "Appareils connectés"), subtitle: list.isEmpty ? nil : String(localized: "\(list.count) appareils"), icon: "laptopcomputer.and.iphone")
            }
            Button { password = true } label: {
                SettingRow(String(localized: "Mot de passe"), subtitle: String(localized: "Celui de votre compte RustMusic"), icon: "lock") {
                    Text("Modifier").rmStyle(.labelLarge).foregroundStyle(rm.accentText)
                }
            }
            .buttonStyle(RowPressStyle())
            .sheet(isPresented: $password) { PasswordSheet() }

            let tf = data.twoFactor.value
            SettingRow(
                String(localized: "Double authentification"),
                subtitle: tf.map {
                    $0.enabled
                        ? String(localized: "Activée · \($0.recoveryCodesLeft) codes de secours", comment: "Double authentification activée ; nombre de codes de secours restants")
                        : String(localized: "Désactivée · à activer depuis l'interface web", comment: "Double authentification désactivée")
                },
                icon: "checkmark.shield"
            ) {
                if let tf {
                    FlatTag(
                        tf.enabled ? String(localized: "ACTIVÉE", comment: "Étiquette en capitales : double authentification activée") : String(localized: "DÉSACTIVÉE", comment: "Étiquette en capitales : double authentification désactivée"),
                        foreground: tf.enabled ? rm.lossless : rm.secondary,
                        background: tf.enabled ? rm.losslessBg : rm.label.opacity(0.07)
                    )
                }
            }
        }
    }
}

// MARK: - Appareils connectés

private extension DeviceSession {
    var label: String {
        if let clientName, !clientName.trimmingCharacters(in: .whitespaces).isEmpty { return clientName }
        let parts = [browser, os].compactMap { $0 }
        return parts.isEmpty ? String(localized: "Appareil", comment: "Appareil connecté inconnu (ni nom, ni navigateur, ni système)") : parts.joined(separator: " · ")
    }

    var symbol: String {
        if deviceType == "mobile" || clientType == "mobile" { return "iphone" }
        if clientType == "desktop" { return "desktopcomputer" }
        return "globe"
    }
}

/// Les appareils connectés au compte, celui-ci en tête ; les autres se retirent (glisser, ou
/// « Retirer »), après confirmation.
private struct DevicesPage: View {
    var data: SettingsData
    @Environment(Repository.self) private var repository
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm
    @State private var revoke: DeviceSession?

    var body: some View {
        List {
            SettingsSection {
                switch sessions.state {
                case .loading:
                    SettingsLoadingRow()
                case .failed:
                    SettingsFailedRow(title: String(localized: "Appareils connectés"), icon: nil, loader: sessions)
                case .loaded(let list, _):
                    ForEach(list) { s in
                        DeviceRow(session: s) { revoke = s }
                            .swipeActions(edge: .trailing) {
                                if !s.current {
                                    Button("Retirer", role: .destructive) { revoke = s }
                                }
                            }
                    }
                }
            }
        }
        .settingsList(rm)
        .refreshable { await sessions.refresh() }
        .navigationTitle("Appareils connectés")
        .navigationBarTitleDisplayMode(.inline)
        .alert(
            "Retirer cet appareil ?",
            isPresented: Binding(get: { revoke != nil }, set: { if !$0 { revoke = nil } }),
            presenting: revoke
        ) { s in
            Button("Annuler", role: .cancel) {}
            Button("Retirer", role: .destructive) { remove(s) }
        } message: { s in
            Text("« \(s.label) » devra se reconnecter pour accéder à votre musique.")
        }
    }

    private func remove(_ s: DeviceSession) {
        // Retiré de la liste tout de suite ; relu ensuite
        sessions.update { $0.removeAll { $0.id == s.id } }
        Task {
            do {
                try await repository.revokeSession(s.id)
                nav.show(String(localized: "Appareil retiré"))
            } catch {
                nav.show(error.readable)
            }
            sessions.reload(silent: true)
        }
    }

    private var sessions: Loader<[DeviceSession]> { data.sessions }
}

private struct DeviceRow: View {
    var session: DeviceSession
    var onRevoke: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        let s = session
        HStack(spacing: 12) {
            Image(systemName: s.symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(s.current ? rm.accentText : rm.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(s.label)
                    .rmStyle(.bodyMedium)
                    .lineLimit(1)
                Text(s.current ? String(localized: "Cet appareil") : relativeServerTime(s.lastUsedAt).map { String(localized: "Actif \($0)", comment: "Dernière activité d'un appareil ; %@ : temps écoulé, ex. « il y a 3 h »") } ?? "")
                    .rmStyle(.bodySmall)
                    .foregroundStyle(s.current ? rm.accentText : rm.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !s.current {
                TextAction(String(localized: "Retirer", comment: "Retirer un appareil connecté"), color: rm.danger, action: onRevoke)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Mot de passe

/// Changer le mot de passe : l'actuel, le nouveau deux fois ; l'erreur du serveur s'affiche dessous.
private struct PasswordSheet: View {
    @Environment(Repository.self) private var repository
    @Environment(Navigator.self) private var nav
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var rm
    @State private var current = ""
    @State private var next = ""
    @State private var again = ""
    @State private var busy = false
    @State private var error: String?

    private var valid: Bool { !current.isEmpty && !next.isEmpty && next == again }

    var body: some View {
        let mismatch = !again.isEmpty && again != next
        NavigationStack {
            List {
                SettingsSection {
                    SecureField("Mot de passe actuel", text: $current)
                        .textContentType(.password)
                    SecureField("Nouveau mot de passe", text: $next)
                        .textContentType(.newPassword)
                    SecureField("Confirmation", text: $again)
                        .textContentType(.newPassword)
                        .onSubmit(save)
                }
                if let message = error ?? (mismatch ? String(localized: "Les deux mots de passe ne sont pas identiques.") : nil) {
                    Section {} footer: {
                        Text(message).rmStyle(.bodySmall).foregroundStyle(rm.danger)
                    }
                }
            }
            .font(.rm(.bodyLarge))
            .onChange(of: [current, next, again]) { error = nil }
            .settingsList(rm)
            .navigationTitle("Changer le mot de passe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if busy {
                        ProgressView()
                    } else {
                        Button("Enregistrer", action: save).disabled(!valid)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(busy)
    }

    private func save() {
        guard valid, !busy else { return }
        busy = true
        Task {
            do {
                try await repository.changePassword(current: current, password: next)
                nav.show(String(localized: "Mot de passe modifié"))
                dismiss()
            } catch {
                self.error = error.readable
            }
            busy = false
        }
    }
}
