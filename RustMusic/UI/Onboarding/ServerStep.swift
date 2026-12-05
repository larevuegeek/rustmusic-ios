import SwiftUI

/// Premier écran : la marque, les serveurs trouvés sur le réseau, ou une adresse à saisir.
struct ServerStep: View {
    var model: OnboardingModel

    @Environment(SessionStore.self) private var store
    @Environment(\.palette) private var rm
    @State private var address = ""
    @State private var servers: [DiscoveredServer] = []

    var body: some View {
        VStack(spacing: 0) {
            // Marque : icône officielle, logotype, promesse
            RustMusicIcon(size: 96)
                .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
                .rise(0)
            Spacer().frame(height: 24)
            RustMusicWordmark(fontSize: 38).rise(1)
            Spacer().frame(height: 8)
            Text("Votre musique en qualité studio, partout.")
                .rmStyle(.bodyLarge)
                .foregroundStyle(rm.soft)
                .multilineTextAlignment(.center)
                .rise(2)
            Spacer().frame(height: 10)
            // Ce que RustMusic est, en une ligne discrète
            HStack(spacing: 0) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(rm.accent)
                Spacer().frame(width: 5)
                Text("Open source").rmStyle(.bodySmall).foregroundStyle(rm.secondary)
                Circle().fill(rm.tertiary).frame(width: 3, height: 3).padding(.horizontal, 10)
                Image(systemName: "heart").font(.system(size: 12, weight: .semibold)).foregroundStyle(rm.accent)
                Spacer().frame(width: 5)
                Text("Gratuit").rmStyle(.bodySmall).foregroundStyle(rm.secondary)
            }
            .rise(2)
            Spacer().frame(height: 18)
            // Les qualités audio que l'application sait lire (le reste est converti en FLAC par le serveur)
            HStack(spacing: 6) {
                ForEach(["HI-RES", "DSD", "SACD", "FLAC", "ALAC", "WAV"], id: \.self) { GoldPill(label: $0) }
            }
            .rise(2)
            Spacer().frame(height: 32)

            PremiumCard {
                HStack(spacing: 0) {
                    Image(systemName: "wifi").font(.system(size: 12, weight: .semibold)).foregroundStyle(rm.heading)
                    Spacer().frame(width: 7)
                    Text("SUR CE RÉSEAU")
                        .font(.rm(.text, size: 11, weight: .bold, relativeTo: .caption))
                        .tracking(0.1 * 11)
                        .foregroundStyle(rm.heading)
                    Spacer(minLength: 8)
                    if servers.isEmpty {
                        ProgressView().controlSize(.mini).tint(rm.secondary)
                        Spacer().frame(width: 6)
                        Text("Recherche…").rmStyle(.bodySmall).foregroundStyle(rm.secondary)
                    }
                }
                .padding(.bottom, 10)

                VStack(spacing: 0) {
                    if servers.isEmpty {
                        HStack(spacing: 12) {
                            GlassTile(size: 38, radius: 11) {
                                Image(systemName: "wifi.exclamationmark").font(.system(size: 16, weight: .medium)).foregroundStyle(rm.soft)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Aucun serveur détecté").rmStyle(.bodyMedium).foregroundStyle(rm.soft)
                                Text("Le serveur doit être sur le même Wi-Fi").rmStyle(.bodySmall).foregroundStyle(rm.tertiary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                    }
                    ForEach(Array(servers.enumerated()), id: \.element.id) { i, server in
                        if i > 0 { rm.separator.frame(height: 1).padding(.leading, 64) }
                        Button { model.connect(server.url) } label: {
                            HStack(spacing: 12) {
                                ServerTile(size: 38, radius: 11, icon: 17)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(server.name).rmStyle(.titleMedium).foregroundStyle(rm.label).lineLimit(1)
                                    Text(server.url.replacingOccurrences(of: "http://", with: ""))
                                        .font(.rm(.mono, size: 12, weight: .medium, relativeTo: .caption))
                                        .foregroundStyle(rm.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                DisclosureChevron()
                            }
                            .padding(14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(model.busy)
                    }
                }
                .frame(maxWidth: .infinity)
                .glassInset(cornerRadius: 16, dark: rm.isDark)
                .animation(.easeInOut(duration: 0.25), value: servers)

                OrDivider()

                Field(
                    text: $address, label: String(localized: "Adresse du serveur"), icon: "link", onGlass: true,
                    keyboard: .URL, contentType: .URL, capitalization: .never, autocorrect: false,
                    submitLabel: .go, onSubmit: { if address.nonBlank != nil { model.connect(address) } }
                )
                Text("Ex. 192.168.1.20:3000 ou musique.exemple.fr")
                    .rmStyle(.bodySmall)
                    .foregroundStyle(rm.tertiary)
                    .padding(.leading, 4)
                    .padding(.bottom, 10)
                StepError(error: model.error)
                StepButton(text: String(localized: "Continuer"), busy: model.busy, enabled: address.nonBlank != nil) { model.connect(address) }
            }
            .rise(3)

            Spacer().frame(height: 18)
            AltButtons(onScan: { model.go(.scan(back: .server)) }, onPair: { model.go(.pair(url: nil, name: nil)) })
                .rise(4)
            Spacer().frame(height: 14)
            InfoNote(text: String(localized: "QR code et code d'appairage se créent dans Réglages › Applications mobiles, sur l'interface web.", comment: "« Réglages › Applications mobiles » : menu de l'interface web de RustMusic Server, à traduire comme dans cette interface"))
                .rise(4)

            // Pas encore de serveur : une bibliothèque de démonstration, sans compte ni réseau
            Spacer().frame(height: 22)
            VStack(spacing: 8) {
                Text("Pas encore de serveur ? Découvrez l'app avec une bibliothèque de démonstration.")
                    .rmStyle(.bodySmall)
                    .foregroundStyle(rm.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                GhostButton(String(localized: "Essayer la démo"), icon: "play.circle", wide: true) { model.startDemo() }
                    .disabled(model.busy)
            }
            .rise(5)
        }
        .onAppear { if address.isEmpty { address = store.current.serverUrl ?? "" } }
        .task {
            for await found in discoverServers() { servers = found }
        }
    }
}

/// Le serveur visé, rappelé en haut de la carte ; `onChange` ajoute « Changer ».
struct ServerChip: View {
    var name: String?
    var url: String
    var onChange: (() -> Void)? = nil

    @Environment(\.palette) private var rm

    var body: some View {
        HStack(spacing: 12) {
            ServerTile(size: 34, radius: 10, icon: 15)
            VStack(alignment: .leading, spacing: 1) {
                Text(name ?? String(localized: "Votre serveur", comment: "Serveur choisi dont on ne connaît pas le nom")).rmStyle(.titleSmall).foregroundStyle(rm.label).lineLimit(1)
                Text(url.components(separatedBy: "://").last ?? url)
                    .font(.rm(.mono, size: 12, weight: .medium, relativeTo: .caption))
                    .foregroundStyle(rm.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 0)
            if let onChange {
                TextAction(
                    String(localized: "Changer", comment: "Changer de serveur"), style: .labelMedium, cornerRadius: 100,
                    padding: EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10), action: onChange
                )
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .glassInset(cornerRadius: 14, dark: rm.isDark)
    }
}

/// Pastille d'un serveur : icône de serveur d'accent sur fond d'accent doux.
private struct ServerTile: View {
    var size: CGFloat
    var radius: CGFloat
    var icon: CGFloat
    @Environment(\.palette) private var rm

    var body: some View {
        Image(systemName: "server.rack")
            .font(.system(size: icon, weight: .medium))
            .foregroundStyle(rm.accentText)
            .frame(width: size, height: size)
            .background(rm.accentSoft, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

private struct OrDivider: View {
    @Environment(\.palette) private var rm

    var body: some View {
        HStack(spacing: 12) {
            rm.separator.frame(height: 1)
            Text("ou").rmStyle(.bodySmall).foregroundStyle(rm.tertiary)
            rm.separator.frame(height: 1)
        }
        .padding(.vertical, 18)
    }
}

/// Pilule d'un format audio, en aplat : or sur fond or très atténué, sans bordure ni dégradé.
private struct GoldPill: View {
    var label: String

    var body: some View {
        Text(label)
            .font(.rm(.text, size: 10, weight: .semibold, relativeTo: .caption2))
            .tracking(0.12 * 10)
            .foregroundStyle(Color.gold)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .onboardingGoldPill()
    }
}
