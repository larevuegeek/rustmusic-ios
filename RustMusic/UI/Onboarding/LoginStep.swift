import SwiftUI

/// Identifiant et mot de passe, sur le serveur choisi.
struct LoginStep: View {
    var model: OnboardingModel
    var url: String
    var name: String?

    @State private var login = ""
    @State private var password = ""
    @State private var passwordFocused = false

    private var canSubmit: Bool {
        !login.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    private func submit() {
        if canSubmit { model.login(login, password: password) }
    }

    var body: some View {
        VStack(spacing: 0) {
            StepLogo()
            StepTitle(
                title: String(localized: "Connexion", comment: "Titre de l'étape de connexion"),
                subtitle: String(localized: "Identifiez-vous avec votre compte pour retrouver votre bibliothèque."),
                eyebrow: String(localized: "Votre compte", comment: "Surtitre, affiché en capitales espacées")
            )

            PremiumCard {
                ServerChip(name: name, url: url, onChange: { model.go(.server) })
                Spacer().frame(height: 14)
                Field(
                    text: $login, label: String(localized: "Nom d'utilisateur ou e-mail"), icon: "person.fill", onGlass: true,
                    keyboard: .emailAddress, contentType: .username, capitalization: .never, autocorrect: false,
                    submitLabel: .next, onSubmit: { passwordFocused = true }
                )
                Field(
                    text: $password, label: String(localized: "Mot de passe"), icon: "lock.fill", password: true, onGlass: true,
                    contentType: .password, submitLabel: .go, focus: $passwordFocused, onSubmit: submit
                )
                StepError(error: model.error)
                Spacer().frame(height: 8)
                StepButton(text: String(localized: "Se connecter"), busy: model.busy, enabled: canSubmit, action: submit)
            }
            .rise(3)

            Spacer().frame(height: 18)
            AltButtons(
                onScan: { model.go(.scan(back: .login(url: url, name: name))) },
                onPair: { model.go(.pair(url: url, name: name)) }
            )
            .rise(4)
            Spacer().frame(height: 14)
            InfoNote(text: String(localized: "Sans mot de passe : appairez cet appareil avec un QR code ou un code créé dans Réglages › Applications mobiles.", comment: "« Réglages › Applications mobiles » : menu de l'interface web de RustMusic Server"))
                .rise(4)
        }
    }
}

/// Longueur d'un code de double authentification (TOTP).
nonisolated let totpLength = 6

/// Le code à 6 chiffres de l'application d'authentification, après le mot de passe.
struct TwoFactorStep: View {
    var model: OnboardingModel
    var challenge: String

    @Environment(\.palette) private var rm
    @State private var code = ""

    /// Les chiffres de la saisie (ou du collage), 6 au plus.
    nonisolated static func digits(_ raw: String) -> String {
        String(raw.filter(\.isASCIIDigit).prefix(totpLength))
    }

    private func submit() {
        if code.count == totpLength { model.verify(challenge: challenge, code: code) }
    }

    var body: some View {
        VStack(spacing: 0) {
            GlassTile(size: 72, radius: 22) {
                Image(systemName: "checkmark.shield.fill").font(.system(size: 30, weight: .medium)).foregroundStyle(rm.accent)
            }
            .rise(0)
            StepTitle(
                title: String(localized: "Double authentification"),
                subtitle: String(localized: "Saisissez le code à 6 chiffres affiché par votre application d'authentification."),
                eyebrow: String(localized: "Sécurité")
            )

            PremiumCard {
                CodeHeader { pasted in
                    code = Self.digits(pasted)
                    if code.count == totpLength, !model.busy { model.verify(challenge: challenge, code: code) }
                }
                CodeInput(
                    code: code, length: totpLength, normalize: Self.digits,
                    onChange: { new in
                        let changed = new != code
                        code = new
                        // Le dernier chiffre saisi valide directement, comme sur les sites
                        if changed, new.count == totpLength, !model.busy { model.verify(challenge: challenge, code: new) }
                    },
                    onDone: submit, numeric: true, cellWidth: 40
                )
                Spacer().frame(height: 10)
                CodeHint(icon: "timer", text: String(localized: "Le code change toutes les 30 secondes"))
                StepError(error: model.error)
                Spacer().frame(height: 8)
                StepButton(text: String(localized: "Valider", comment: "Valider le code de double authentification"), busy: model.busy, enabled: code.count == totpLength, action: submit)
            }
            .rise(3)

            Spacer().frame(height: 18)
            InfoNote(text: String(localized: "Le code se trouve dans l'application où vous avez ajouté RustMusic : Google Authenticator, Aegis, 2FAS…"))
                .rise(4)
        }
    }
}

nonisolated private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
