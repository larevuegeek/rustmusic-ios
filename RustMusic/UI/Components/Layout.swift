import SwiftUI

// MARK: - Largeur du contenu (iPad)

/// À partir de cette largeur, l'app passe en mise en page large (iPad, grand iPhone en paysage).
let wideMinWidth: CGFloat = 600

extension EnvironmentValues {
    /// Largeur du contenu de l'écran, posée par `RootScaffold` et `DetailScaffold` : les grilles
    /// en tirent leur nombre de colonnes.
    @Entry var contentWidth: CGFloat = 390
    /// Écran large (iPad) : grilles plus larges, en-têtes en affiche plus hauts.
    @Entry var isWide: Bool = false
}

extension View {
    /// Mesure la largeur disponible et la donne aux vues du dessous (`contentWidth`, `isWide`).
    /// Déjà fait par les scaffolds ; utile pour un écran qui n'en a pas.
    func measuresContentWidth() -> some View { modifier(ContentWidthReader()) }
}

private struct ContentWidthReader: ViewModifier {
    @State private var width: CGFloat = 390

    func body(content: Content) -> some View {
        content
            .environment(\.contentWidth, width)
            .environment(\.isWide, width >= wideMinWidth)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

// MARK: - Titres

/// Titre de section, extra-gras et serré comme les titres de page, avec un lien « Tout voir » éventuel.
struct SectionHeader: View {
    var title: String
    var action: String = String(localized: "Tout voir")
    var onSeeAll: (() -> Void)?
    @Environment(\.palette) private var rm

    init(_ title: String, action: String = String(localized: "Tout voir"), onSeeAll: (() -> Void)? = nil) {
        self.title = title
        self.action = action
        self.onSeeAll = onSeeAll
    }

    var body: some View {
        HStack(alignment: .center) {
            Text(title)
                .font(.rm(.text, size: 22, weight: .extraBold, relativeTo: .title3))
                .tracking(-0.66)
                .foregroundStyle(rm.label)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            if let onSeeAll {
                Button(action: onSeeAll) {
                    Text(action)
                        .rmStyle(.labelMedium)
                        .foregroundStyle(rm.accentText)
                        .padding(8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .padding(.top, 28)
        .padding(.bottom, 12)
    }
}

/// Surtitre d'accent en petites capitales espacées (« À SUIVRE », « DISQUE 2 », « ARTISTE ») :
/// le labelSmall du thème en demi-gras. Les en-têtes d'affiche l'espacent davantage (0,16 em).
struct Overline: View {
    var text: String
    var color: Color?
    /// Interlettrage, en em.
    var tracking: CGFloat = 0.14
    var size: CGFloat = 11
    @Environment(\.palette) private var rm

    init(_ text: String, color: Color? = nil, tracking: CGFloat = 0.14, size: CGFloat = 11) {
        self.text = text
        self.color = color
        self.tracking = tracking
        self.size = size
    }

    var body: some View {
        Text(text.uppercased())
            .font(.rm(.text, size: size, weight: .semibold, relativeTo: .caption))
            .tracking(tracking * size)
            .foregroundStyle(color ?? rm.accentText)
    }
}

/// Libellé gris d'un groupe (« SUR CE RÉSEAU », « QUALITÉ D'ÉCOUTE ») : le labelSmall du thème tel quel.
struct GroupLabel: View {
    var text: String
    @Environment(\.palette) private var rm

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .rmStyle(.labelSmall)
            .foregroundStyle(rm.heading)
    }
}

/// Le `GroupLabel` posé au-dessus d'une carte `Grouped` (réglages, éditeur de mix).
struct GroupHeader: View {
    var text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        GroupLabel(text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 24)
            .padding(.top, 28)
            .padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Listes groupées

/// Trait fin entre deux lignes, retiré de `start` à gauche (52 sous une icône de `MenuRow`).
struct Separator: View {
    var start: CGFloat = 20
    @Environment(\.palette) private var rm

    init(start: CGFloat = 20) { self.start = start }

    var body: some View {
        Rectangle()
            .fill(rm.separator)
            .frame(height: 1)
            .padding(.leading, start)
    }
}

/// Carte arrondie des listes groupées (réglages, menus) : voile de verre en sombre, surface en
/// clair, liseré fin. Les lignes s'empilent sans écart ; séparez-les avec `Separator`.
///
/// ```swift
/// Grouped {
///     MenuRow("Lire ensuite", icon: "text.line.first.and.arrowtriangle.forward") { … }
///     Separator(start: 52)
///     MenuRow("Ajouter à la file d'attente", icon: "text.append") { … }
/// }
/// ```
struct Grouped<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.palette) private var rm

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(spacing: 0) { content }
            .background(
                rm.isDark
                    ? AnyShapeStyle(LinearGradient(colors: [.white.opacity(0.065), .white.opacity(0.035)], startPoint: .top, endPoint: .bottom))
                    : AnyShapeStyle(rm.surface),
                in: shape
            )
            .overlay(
                shape.strokeBorder(
                    rm.isDark
                        ? AnyShapeStyle(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom))
                        : AnyShapeStyle(rm.border),
                    lineWidth: 1
                )
            )
            .clipShape(shape)
            .padding(.horizontal, 20)
    }
}
