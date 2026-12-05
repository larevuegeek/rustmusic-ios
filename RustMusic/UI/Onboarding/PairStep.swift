import SwiftUI

/// Longueur d'un code d'appairage (celui de l'interface web).
nonisolated let pairCodeLength = 10

/// Le code tel que le serveur l'attend : 10 lettres ou chiffres, sans tiret ni espace (« abcde-fghjk » → « ABCDEFGHJK »).
nonisolated func normalizePairCode(_ raw: String) -> String {
    String(raw.uppercased().filter { ("A"..."Z").contains($0) || ("0"..."9").contains($0) }.prefix(pairCodeLength))
}

/// Connexion sans mot de passe : le code d'appairage créé sur l'interface web (ou un lien collé).
struct PairStep: View {
    var model: OnboardingModel
    /// Le serveur déjà choisi (sinon l'adresse est à saisir).
    var url: String?
    var name: String?

    @Environment(\.palette) private var rm
    @State private var address = ""
    @State private var code = ""

    private var ready: Bool {
        code.count == pairCodeLength && !address.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func submit() {
        if ready { model.pair(url: address, code: code) }
    }

    private func open(_ link: URL) {
        _ = model.handleURL(link)
    }

    var body: some View {
        VStack(spacing: 0) {
            GlassTile(size: 72, radius: 22) {
                Image(systemName: "key.fill").font(.system(size: 28, weight: .medium)).foregroundStyle(rm.accent)
            }
            .rise(0)
            StepTitle(
                title: String(localized: "Code d'appairage"),
                subtitle: String(localized: "Saisissez le code à 10 caractères créé sur l'interface web de votre serveur."),
                eyebrow: String(localized: "Sans mot de passe", comment: "Surtitre, affiché en capitales espacées : connexion sans mot de passe")
            )

            PremiumCard {
                if let url {
                    ServerChip(name: name, url: url)
                    Spacer().frame(height: 18)
                } else {
                    Field(
                        text: $address, label: String(localized: "Adresse du serveur"), icon: "link", onGlass: true,
                        keyboard: .URL, contentType: .URL, capitalization: .never, autocorrect: false, submitLabel: .next
                    )
                }
                Spacer().frame(height: 8)
                CodeHeader { pasted in
                    let text = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                    if text.hasPrefix("rustmusic://"), let link = URL(string: text) { open(link) } else { code = normalizePairCode(text) }
                }
                CodeInput(
                    code: code, length: pairCodeLength, normalize: normalizePairCode,
                    onChange: { code = $0 }, onLink: open, onDone: submit
                )
                Spacer().frame(height: 10)
                CodeHint(icon: "timer", text: String(localized: "Valable 5 minutes · lettres et chiffres", comment: "Le code d'appairage"))
                StepError(error: model.error)
                Spacer().frame(height: 8)
                StepButton(text: String(localized: "Appairer", comment: "Bouton : connecter cet appareil avec le code d'appairage"), busy: model.busy, enabled: ready, action: submit)
            }
            .rise(3)

            Spacer().frame(height: 18)
            GhostButton(String(localized: "Scanner le QR code"), icon: "qrcode.viewfinder", wide: true) {
                model.go(.scan(back: .pair(url: url, name: name)))
            }
            .rise(4)
            Spacer().frame(height: 28)
            PairHowTo().rise(5)
        }
        .onAppear { if address.isEmpty { address = url ?? "" } }
    }
}

/// Où trouver le code : trois étapes numérotées.
private struct PairHowTo: View {
    @Environment(\.palette) private var rm

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Overline(String(localized: "OÙ TROUVER LE CODE ?", comment: "Surtitre en capitales"), color: rm.heading)
                .padding(.leading, 4)
                .padding(.bottom, 2)
            ForEach(Array([
                String(localized: "Ouvrez l'interface web de votre serveur", comment: "Étape 1 de 3 pour trouver le code d'appairage"),
                String(localized: "Allez dans Réglages › Applications mobiles", comment: "Étape 2 de 3 pour trouver le code d'appairage ; « Réglages › Applications mobiles » : menu de l'interface web de RustMusic Server"),
                String(localized: "Créez un code, ou affichez le QR code", comment: "Étape 3 de 3 pour trouver le code d'appairage"),
            ].enumerated()), id: \.offset) { i, text in
                HStack(spacing: 12) {
                    GlassTile(size: 28, radius: 14) {
                        Text(i + 1, format: .number)
                            .font(.rm(.mono, size: 12, weight: .semibold, relativeTo: .caption))
                            .foregroundStyle(rm.accentText)
                    }
                    Text(text).rmStyle(.bodyMedium).foregroundStyle(rm.soft)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
