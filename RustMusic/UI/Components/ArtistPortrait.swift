import SwiftUI

/// Portrait rond d'un artiste, cerclé d'un liseré clair qui s'efface vers le bas (opacité `rimTop`
/// en haut, `rimBottom` en bas) ; avec `shadow`, posé sur une ombre portée (en-têtes, meilleur
/// résultat). Sans portrait, ses initiales. Remplit son cadre.
struct ArtistPortrait: View {
    var image: String?
    var name: String
    var rimTop: Double = 0.22
    var rimBottom: Double = 0.03
    var shadow: CGFloat?
    var full = false

    init(_ image: String?, name: String, rimTop: Double = 0.22, rimBottom: Double = 0.03, shadow: CGFloat? = nil, full: Bool = false) {
        self.image = image
        self.name = name
        self.rimTop = rimTop
        self.rimBottom = rimBottom
        self.shadow = shadow
        self.full = full
    }

    var body: some View {
        Artwork(image, seed: name, shape: .circle, full: full, fallback: .initials)
            .overlay(
                Circle().strokeBorder(
                    LinearGradient(colors: [.white.opacity(rimTop), .white.opacity(rimBottom)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
            )
            .modifier(OptionalShadow(radius: shadow))
    }
}

private struct OptionalShadow: ViewModifier {
    var radius: CGFloat?

    func body(content: Content) -> some View {
        if let radius { content.coverShadow(radius: radius) } else { content }
    }
}
