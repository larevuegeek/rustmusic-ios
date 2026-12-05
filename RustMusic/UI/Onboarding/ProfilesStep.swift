import SwiftUI
import UIKit

// MARK: - Choix du profil : chaque profil est un disque vinyle, étiquette à sa couleur

struct ProfilesStep: View {
    var model: OnboardingModel
    var profils: [Profil]

    @Environment(SessionStore.self) private var store
    /// Un seul choix à la fois : pendant qu'un disque tourne, les autres ne répondent plus.
    @State private var picked: Int64?
    @State private var width: CGFloat = 0

    var body: some View {
        let many = profils.count > 4
        VStack(spacing: 0) {
            if !many { StepLogo() }
            StepTitle(
                title: String(localized: "Qui écoute ?", comment: "Titre du choix du profil d'écoute"),
                subtitle: String(localized: "Choisissez votre disque : chaque profil garde ses favoris, ses playlists et son historique.", comment: "Chaque profil est dessiné comme un disque vinyle"),
                eyebrow: String(localized: "Bienvenue", comment: "Surtitre, affiché en capitales espacées")
            )
            grid(many: many)
            Spacer().frame(height: 28)
            if let url = store.session.serverUrl {
                ServerChip(name: store.session.serverName, url: url, onChange: model.changeServer).rise(6)
            }
        }
    }

    private func grid(many: Bool) -> some View {
        let columns = max(1, min(profils.count, many && width >= 420 ? 4 : (many || width >= 420 ? 3 : 2)))
        let gap: CGFloat = columns >= 3 ? 14 : 22
        let disc = max(40, min(150, (width - gap * CGFloat(columns - 1)) / CGFloat(columns)))
        let rows = stride(from: 0, to: profils.count, by: columns).map { Array(profils[$0..<min($0 + columns, profils.count)]) }
        return VStack(spacing: 20) {
            if width > 0 {
                ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
                    HStack(alignment: .top, spacing: gap) {
                        ForEach(Array(row.enumerated()), id: \.element.id) { i, profil in
                            VinylProfile(
                                profil: profil, size: disc, enabled: picked == nil || picked == profil.id,
                                onPick: { picked = profil.id }, onChosen: { model.choose(profil) }
                            )
                            .rise(3 + min(r * columns + i, 5))
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// Un profil en disque vinyle : sillons fins, reflets fixes, étiquette à la couleur du profil
/// portant son icône ou son initiale. Touché, le disque s'enfonce à peine puis tourne
/// (l'étiquette avec lui, les reflets restent) avant d'ouvrir le profil.
private struct VinylProfile: View {
    var profil: Profil
    var size: CGFloat
    var enabled: Bool
    var onPick: () -> Void
    var onChosen: () -> Void

    @Environment(\.palette) private var rm
    @State private var spin: Double = 0
    @State private var spinning = false

    var body: some View {
        let color = Color(hexString: profil.color) ?? rm.accent
        Button {
            guard !spinning else { return }
            spinning = true
            onPick()
            withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.9)) {
                spin = 540
            } completion: {
                onChosen()
            }
        } label: {
            VStack(spacing: 0) {
                ZStack {
                    VinylGrooves()
                    // Étiquette : tourne avec le disque
                    ProfileDiscLabel(profil: profil, size: size * 0.40)
                        .rotationEffect(.degrees(spin))
                }
                .frame(width: size, height: size)
                .shadow(color: color.opacity(0.45), radius: 14)
                Spacer().frame(height: 12)
                Text(profil.name)
                    .rmStyle(.titleMedium)
                    .foregroundStyle(rm.label)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if isAdmin(profil.role) {
                    Spacer().frame(height: 5)
                    AdminBadge()
                }
            }
            .frame(width: size)
            .contentShape(Rectangle())
        }
        .buttonStyle(DiscPressStyle())
        .disabled(!enabled || spinning)
        .opacity(enabled ? 1 : 0.35)
        .animation(.easeInOut(duration: 0.25), value: enabled)
        .accessibilityHint("Choisir ce profil")
    }
}

/// Le disque s'enfonce à peine sous le doigt.
private struct DiscPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Badge « Admin » : couronne et texte dorés sur un fond doré très atténué, en aplat.
private struct AdminBadge: View {
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "crown.fill").font(.system(size: 10, weight: .semibold))
            Text("Admin").font(.rm(.text, size: 11, weight: .semibold, relativeTo: .caption))
        }
        .foregroundStyle(Color.gold)
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .padding(.vertical, 3)
        .onboardingGoldPill()
    }
}

private func isAdmin(_ role: String) -> Bool {
    ["admin", "owner", "administrateur"].contains(role.lowercased())
}

// MARK: - Étiquette

/// L'étiquette ronde d'un disque de profil : sa couleur en dégradé, et son visage dessus
/// (icône choisie, photo servie par le serveur, ou initiale).
private struct ProfileDiscLabel: View {
    var profil: Profil
    var size: CGFloat

    @Environment(AppContainer.self) private var app
    @Environment(\.palette) private var rm
    @Environment(\.displayScale) private var displayScale
    @State private var photo: UIImage?

    var body: some View {
        let color = Color(hexString: profil.color) ?? rm.accent
        ZStack {
            Circle().fill(LinearGradient(colors: [color, color.lerp(.black, 0.3)], startPoint: .topLeading, endPoint: .bottomTrailing))
            if let icon = profilePresetIcon(profil.avatar) {
                Image(systemName: icon).font(.system(size: size * 0.36, weight: .semibold)).foregroundStyle(.white)
            } else if let photo {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                Text(firstGrapheme(profil.name)?.uppercased() ?? "?")
                    .font(.rm(.text, size: size * 0.46, weight: .extraBold))
                    .tracking(-0.04 * size * 0.46)
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .task(id: profil.avatar) { await loadPhoto() }
    }

    /// La photo du profil (elle n'est pas publique : le pipeline d'images l'envoie avec les
    /// en-têtes de la session), décodée hors du fil principal à la taille de l'étiquette.
    private func loadPhoto() async {
        guard let avatar = profil.avatar, avatar.hasPrefix("/"), let base = app.client.serverURL() else { return }
        let url = base.appending(path: "api/account/profils/\(profil.id)/avatar")
        guard let image = try? await ImagePipeline.shared.image(url, pixels: ImagePipeline.bucket(size * displayScale), client: app.client),
              !Task.isCancelled
        else { return }
        photo = image
    }
}
