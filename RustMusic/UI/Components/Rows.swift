import SwiftUI

/// Retour visuel d'un toucher pour les boutons sans chrome (cartes, tuiles, liens) : léger
/// enfoncement et atténuation, comme l'effet d'appui des cartes Android.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    /// Opacité pendant l'appui (1 : sans atténuation, pour un disque ou une image).
    var dim: Double = 0.85

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? dim : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

/// Retour d'un toucher pour une ligne pleine largeur (menus, listes, réglages) : la ligne se
/// voile légèrement de l'encre du thème.
struct RowPressStyle: ButtonStyle {
    @Environment(\.palette) private var rm

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(rm.label.opacity(configuration.isPressed ? 0.07 : 0))
            .animation(.easeOut(duration: configuration.isPressed ? 0.05 : 0.25), value: configuration.isPressed)
    }
}

/// Gabarit des lignes à icône (menus, réglages) : `leading` (une icône le plus souvent), 14 pt
/// d'écart, puis le contenu. Les marges, le fond et le geste sont à la charge de l'appelant.
struct IconRow<Leading: View, Content: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var content: Content

    init(@ViewBuilder leading: () -> Leading, @ViewBuilder content: () -> Content) {
        self.leading = leading()
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 14) {
            leading
            content
        }
    }
}

extension IconRow where Leading == EmptyView {
    init(@ViewBuilder content: () -> Content) {
        self.init(leading: { EmptyView() }, content: content)
    }
}

/// L'icône d'accent d'une ligne de menu ou de réglage (symbole SF, 22 pt de large).
struct RowIcon: View {
    var symbol: String
    var tint: Color?
    @Environment(\.palette) private var rm

    init(_ symbol: String, tint: Color? = nil) {
        self.symbol = symbol
        self.tint = tint
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(tint ?? rm.accent)
            .frame(width: 22, height: 22)
    }
}

/// Une ligne de menu (feuilles du bas, cartes `Grouped`) : icône d'accent et libellé, ou tout en
/// `tint` (`rm.danger` pour retirer).
struct MenuRow: View {
    var text: String
    var icon: String
    var tint: Color?
    var action: () -> Void
    @Environment(\.palette) private var rm

    init(_ text: String, icon: String, tint: Color? = nil, action: @escaping () -> Void) {
        self.text = text
        self.icon = icon
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            IconRow {
                RowIcon(icon, tint: tint)
            } content: {
                Text(text)
                    .rmStyle(.bodyLarge)
                    .foregroundStyle(tint ?? rm.label)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }
}

/// Le chevron d'une ligne qui ouvre une page ou une liste (« › » à droite) : 13 pt demi-gras,
/// discret (`color`, `rm.tertiary` par défaut).
struct DisclosureChevron: View {
    var color: Color?
    @Environment(\.palette) private var rm

    init(color: Color? = nil) { self.color = color }

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(color ?? rm.tertiary)
            .accessibilityHidden(true)
    }
}
