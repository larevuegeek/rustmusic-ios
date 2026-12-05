import SwiftUI

// Les verres de l'app. Sur Android, Haze floutait ce qui défile derrière ; ici, le verre liquide
// d'iOS 26 (`glassEffect`) et les matériaux du système jouent ce rôle. Ces modificateurs gardent
// les dosages de RustMusic (ombre, reflet, liseré) par-dessus.

extension View {
    /// Verre liquide (barres flottantes, bulles, capsules) : le verre natif d'iOS 26 dans `shape`,
    /// sur une ombre portée douce.
    func liquidGlass<S: Shape>(_ shape: S, shadow: CGFloat = 24, interactive: Bool = false) -> some View {
        self
            .glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
            .shadow(color: .black.opacity(shadow > 0 ? 0.25 : 0), radius: shadow * 0.5, y: shadow * 0.2)
    }

    /// Verre dépoli teinté : le matériau du système, voilé de `color` à `tintOpacity` (fonds de
    /// barres et de panneaux qui laissent deviner le contenu dessous).
    func frosted<S: Shape>(_ shape: S, color: Color, tintOpacity: Double) -> some View {
        background {
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(color.opacity(tintOpacity))
            }
        }
    }

    /// Panneau sombre (menus maison, bulles d'information) : ombre portée, fond surélevé presque
    /// opaque (`opacity`), reflet léger en diagonale et liseré clair.
    func menuPanel<S: Shape>(_ shape: S, elevation: CGFloat = 24, opacity: Double = 0.97) -> some View {
        modifier(MenuPanel(shape: shape, elevation: elevation, opacity: opacity))
    }

    /// Verre en dégradé vertical : voile blanc (opacités `fillTop` → `fillBottom`) et liseré plus
    /// vif en haut (`edgeTop` → `edgeBottom`).
    func verticalGlass<S: Shape>(_ shape: S, fillTop: Double, fillBottom: Double, edgeTop: Double, edgeBottom: Double) -> some View {
        self
            .background(LinearGradient(colors: [.white.opacity(fillTop), .white.opacity(fillBottom)], startPoint: .top, endPoint: .bottom), in: shape)
            .overlay(shape.stroke(LinearGradient(colors: [.white.opacity(edgeTop), .white.opacity(edgeBottom)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .clipShape(shape)
    }
}

/// Pastille de verre posée sur un verre liquide : l'élément actif d'une barre segmentée.
struct GlassPill<S: Shape>: View {
    var shape: S
    @Environment(\.palette) private var rm

    init(_ shape: S) { self.shape = shape }

    var body: some View {
        let dark = rm.isDark
        Color.clear.verticalGlass(shape, fillTop: dark ? 0.16 : 0.9, fillBottom: dark ? 0.07 : 0.6, edgeTop: dark ? 0.30 : 1, edgeBottom: 0.04)
    }
}

private struct MenuPanel<S: Shape>: ViewModifier {
    var shape: S
    var elevation: CGFloat
    var opacity: Double
    @Environment(\.palette) private var rm

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(rm.surfaceHigh.opacity(opacity))
                    shape.fill(LinearGradient(colors: [.white.opacity(0.07), .white.opacity(0.01), .white.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            .overlay(shape.stroke(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04), .white.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
            .clipShape(shape)
            .shadow(color: .black.opacity(0.35), radius: elevation * 0.5, y: elevation * 0.2)
    }
}
