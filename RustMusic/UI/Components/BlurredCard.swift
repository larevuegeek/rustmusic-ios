import SwiftUI

/// Le voile de la carte floutée : léger à gauche, presque noir à droite, sous le texte.
let blurredCardVeil: [Color] = [Color(hex: 0x0A0C0B, alpha: 0.2), Color(hex: 0x0A0C0B, alpha: 0.48), Color(hex: 0x0A0C0B, alpha: 0.78)]

/// La grande carte de « Reprendre l'écoute » (accueil) et du meilleur résultat (recherche), comme
/// la 0.5 : la pochette `art` floutée en fond, un voile sombre `veil` qui s'épaissit vers la
/// droite, un liseré clair. Toute la carte est un bouton ; le contenu y est posé en haut à gauche
/// (marges à sa charge, 16 pt d'habitude). Textes en blanc quel que soit le thème.
///
/// ```swift
/// BlurredCard(art: last.thumbnailPath, seed: seed, actionLabel: "Reprendre la lecture") { resume() } content: {
///     VStack(alignment: .leading, spacing: 16) {
///         BlurredCardHead(kicker: { Overline("Reprendre", color: .white.opacity(0.8)) }, title: t, subtitle: s) {
///             Artwork(last.thumbnailPath, seed: seed)
///         }
///         BlurredCardButton("Reprendre") { resume() }
///     }
///     .padding(16)
/// }
/// ```
struct BlurredCard<Content: View>: View {
    var art: String?
    var seed: String
    var veil: [Color] = blurredCardVeil
    /// Ce que fait le toucher, pour VoiceOver (« Reprendre la lecture »).
    var actionLabel: String?
    var action: () -> Void
    @ViewBuilder var content: Content

    init(
        art: String?, seed: String, veil: [Color] = blurredCardVeil, actionLabel: String? = nil,
        action: @escaping () -> Void, @ViewBuilder content: () -> Content
    ) {
        self.art = art
        self.seed = seed
        self.veil = veil
        self.actionLabel = actionLabel
        self.action = action
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        Button(action: action) {
            content
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background {
                    ZStack {
                        Color(hex: 0x121614)
                        BlurredArtwork(art, seed: seed, radius: 36).scaleEffect(1.5)
                        LinearGradient(colors: veil, startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
                .clipShape(shape)
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.26), .white.opacity(0.05), .white.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1
                    )
                )
                .contentShape(shape)
                .environment(\.colorScheme, .dark)
        }
        .buttonStyle(PressableStyle(scale: 0.98))
        .accessibilityHint(actionLabel ?? "")
    }
}

/// Le haut d'une `BlurredCard` : l'image `art` (92 pt), puis le surtitre `kicker`, le titre en
/// grand et `subtitle` (rien du tout s'il est nul).
struct BlurredCardHead<Art: View, Kicker: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder var kicker: Kicker
    @ViewBuilder var art: Art

    init(title: String, subtitle: String?, @ViewBuilder kicker: () -> Kicker, @ViewBuilder art: () -> Art) {
        self.title = title
        self.subtitle = subtitle
        self.kicker = kicker()
        self.art = art()
    }

    var body: some View {
        HStack(spacing: 16) {
            art.frame(width: 92, height: 92)
            VStack(alignment: .leading, spacing: 0) {
                kicker
                Text(title)
                    .font(.rm(.text, size: 22, weight: .extraBold, relativeTo: .title3))
                    .tracking(-0.66)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .padding(.top, 6)
                if let subtitle {
                    Text(subtitle)
                        .rmStyle(.bodySmall)
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Le bouton d'accent d'une `BlurredCard` : « Reprendre », « Écouter ».
struct BlurredCardButton: View {
    var text: String
    var action: () -> Void
    @Environment(\.palette) private var rm

    init(_ text: String, action: @escaping () -> Void) {
        self.text = text
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "play.fill").font(.system(size: 17, weight: .semibold))
                Text(text).rmStyle(.labelLarge).lineLimit(1)
            }
            // Jamais coupé : la barre de progression voisine cède la place (reprise des grands écrans)
            .fixedSize()
            .foregroundStyle(rm.onAccent)
            .padding(.leading, 14)
            .padding(.trailing, 20)
            .frame(height: 44)
            .background(rm.accent, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(PressableStyle())
    }
}
