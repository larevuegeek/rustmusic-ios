import SwiftUI

/// Bouton secondaire en verre (le verre de la barre d'onglets), 50 pt de haut. `width` nil :
/// toute la largeur offerte.
struct GlassButton: View {
    var text: String
    var icon: String
    var width: CGFloat?
    var action: () -> Void
    @Environment(\.palette) private var rm

    init(_ text: String, icon: String, width: CGFloat? = nil, action: @escaping () -> Void) {
        self.text = text
        self.icon = icon
        self.width = width
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                Text(text).rmStyle(.labelLarge).lineLimit(1)
            }
            .foregroundStyle(rm.label)
            .padding(.horizontal, 16)
            .frame(maxWidth: width == nil ? .infinity : nil, minHeight: 50, maxHeight: 50)
            .frame(width: width)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// Lire et Aléatoire sur toute la largeur, sous l'en-tête d'une page de téléphone : la pilule
/// d'accent et le bouton en verre. Les grands écrans ont `PosterButtons`.
struct PlayShuffleButtons: View {
    var playLabel = String(localized: "Lire", comment: "Bouton : lire la liste")
    var onPlay: () -> Void
    var onShuffle: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            PrimaryButton(playLabel, icon: Glyphs.play, wide: true, action: onPlay)
            GlassButton(String(localized: "Aléatoire", comment: "Bouton : lecture aléatoire"), icon: Glyphs.shuffle, action: onShuffle)
        }
        .padding(.horizontal, 20)
    }
}

/// Lire et Aléatoire, à leur taille plutôt que sur toute la largeur (en-têtes en affiche).
struct PosterButtons: View {
    var onPlay: () -> Void
    var onShuffle: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            PrimaryButton(String(localized: "Lire", comment: "Bouton : lire la liste"), icon: Glyphs.play, wide: true, action: onPlay).frame(width: 172)
            GlassButton(String(localized: "Aléatoire", comment: "Bouton : lecture aléatoire"), icon: Glyphs.shuffle, width: 172, action: onShuffle)
        }
        .padding(.top, 24)
    }
}

// MARK: - Barre du haut

/// Ce que dit le cœur « tout aimer », selon qu'on aime (`like` vrai) ou qu'on retire.
struct LikeAllTexts {
    /// La description du cœur vide.
    var likeLabel: String
    var dialogTitle: (_ like: Bool) -> String
    var dialogText: (_ like: Bool) -> String
    /// Le message une fois fait.
    var done: (_ like: Bool) -> String
}

/// Le cœur « tout aimer » d'une page : ses titres, ses textes, et s'il faut confirmer avant
/// d'aimer (`askToLike`, toute une discographie). Retirer demande toujours confirmation.
struct LikeAll {
    var tracks: [Track]
    var texts: LikeAllTexts
    var askToLike: Bool
}

extension View {
    /// En haut à droite d'une page : le cœur « tout aimer » (`likeAll`), puis « … » (`onMore`),
    /// groupés dans une même capsule de verre.
    func detailTopActions(likeAll: LikeAll? = nil, moreLabel: String = String(localized: "Plus d'options"), onMore: (() -> Void)?) -> some View {
        modifier(TopActions(likeAll: likeAll, moreLabel: moreLabel, onMore: onMore))
    }
}

private struct TopActions: ViewModifier {
    var likeAll: LikeAll?
    var moreLabel: String
    var onMore: (() -> Void)?

    @Environment(Repository.self) private var repository
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm
    /// Ce que la boîte de confirmation propose : aimer (vrai) ou retirer (faux).
    @State private var confirm: Bool?

    func body(content: Content) -> some View {
        let allLiked = likeAll.map { l in !l.tracks.isEmpty && l.tracks.allSatisfy { repository.isLiked($0) } } ?? false
        content
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if let likeAll {
                        Button {
                            if allLiked || likeAll.askToLike { confirm = !allLiked } else { setLiked(likeAll, true) }
                        } label: {
                            Image(systemName: allLiked ? Glyphs.liked : Glyphs.like)
                                .foregroundStyle(allLiked ? rm.accentText : rm.label)
                        }
                        .accessibilityLabel(allLiked ? String(localized: "Retirer des titres aimés") : likeAll.texts.likeLabel)
                        .disabled(likeAll.tracks.isEmpty)
                    }
                    if let onMore {
                        Button(moreLabel, systemImage: Glyphs.more, action: onMore)
                    }
                }
            }
            .alert(
                confirm.flatMap { on in likeAll?.texts.dialogTitle(on) } ?? "",
                isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                presenting: confirm
            ) { on in
                Button("Annuler", role: .cancel) {}
                Button(on ? "Aimer" : "Retirer", role: on ? nil : .destructive) {
                    if let likeAll { setLiked(likeAll, on) }
                }
            } message: { on in
                Text(likeAll?.texts.dialogText(on) ?? "")
            }
    }

    /// Hors de la vue : quitter la page ne doit pas interrompre la série.
    private func setLiked(_ l: LikeAll, _ on: Bool) {
        let todo = l.tracks.filter { repository.isLiked($0) != on }
        Task {
            do {
                for t in todo { try await repository.setLiked(t, on) }
                nav.show(l.texts.done(on))
            } catch {
                nav.show(error.readable)
            }
        }
    }
}
