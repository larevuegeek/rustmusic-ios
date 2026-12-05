import SwiftUI

/// Le trou central d'un vinyle.
let vinylHole = Color(hex: 0x0A0B0B)

/// Galette d'un vinyle (sans étiquette) : noir profond, sillons fins, deux reflets fixes et une
/// tranche claire. Partagée par le choix du profil, les playlists et les pochettes de l'app.
/// Remplit son cadre (le disque est centré, au plus petit côté).
struct VinylGrooves: View {
    var body: some View {
        Canvas { ctx, size in drawVinylDisc(&ctx, size: size) }
            .accessibilityHidden(true)
    }
}

/// Dessine la galette dans un `Canvas` (pour les dessins qui la combinent à autre chose).
func drawVinylDisc(_ ctx: inout GraphicsContext, size: CGSize) {
    let r = min(size.width, size.height) / 2
    let c = CGPoint(x: size.width / 2, y: size.height / 2)
    func circle(_ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
    }
    ctx.fill(circle(r), with: .radialGradient(Gradient(colors: [Color(hex: 0x1A1C1B), Color(hex: 0x0A0B0B)]), center: c, startRadius: 0, endRadius: r))
    // Les sillons, un sur deux un peu plus clair
    var g: CGFloat = 0.44
    while g < 0.97 {
        let alpha = (Int(g * 100) / 3) % 2 == 0 ? 0.045 : 0.025
        ctx.stroke(circle(r * g), with: .color(.white.opacity(alpha)), lineWidth: 0.6)
        g += 0.028
    }
    // Deux reflets fixes, en éventail
    let sheen = Gradient(stops: [
        .init(color: .clear, location: 0), .init(color: .white.opacity(0.10), location: 0.06), .init(color: .clear, location: 0.13),
        .init(color: .clear, location: 0.50), .init(color: .white.opacity(0.07), location: 0.56), .init(color: .clear, location: 0.63),
        .init(color: .clear, location: 1),
    ])
    ctx.fill(circle(r * 0.97), with: .conicGradient(sheen, center: c, angle: .zero))
    // La tranche
    ctx.stroke(circle(r - 0.5), with: .color(.white.opacity(0.10)), lineWidth: 1)
}

/// Étiquette unie d'un vinyle : la couleur `color`, qui fonce de `darken` vers le bas à droite.
func vinylLabel(_ color: Color, darken: Double = 0.35) -> LinearGradient {
    LinearGradient(colors: [color, color.lerp(.black, darken)], startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// Un vinyle de `size` : l'étiquette `label` au centre, sur `labelFraction` du diamètre (déjà
/// découpée en rond), puis le trou central de `hole` (aucun à 0).
struct VinylDisc<Label: View>: View {
    var size: CGFloat
    var labelFraction: CGFloat = 0.36
    var hole: CGFloat = 0
    var holeColor: Color = vinylHole
    @ViewBuilder var label: Label

    init(size: CGFloat, labelFraction: CGFloat = 0.36, hole: CGFloat = 0, holeColor: Color = vinylHole, @ViewBuilder label: () -> Label) {
        self.size = size
        self.labelFraction = labelFraction
        self.hole = hole
        self.holeColor = holeColor
        self.label = label()
    }

    var body: some View {
        ZStack {
            VinylGrooves()
            label
                .frame(width: size * labelFraction, height: size * labelFraction)
                .clipShape(.circle)
            if hole > 0 { Circle().fill(holeColor).frame(width: hole, height: hole) }
        }
        .frame(width: size, height: size)
    }
}

/// L'étiquette unie d'un vinyle (voir `vinylLabel`).
struct VinylColorLabel: View {
    var color: Color
    var body: some View { Rectangle().fill(vinylLabel(color)) }
}

extension VinylDisc where Label == VinylColorLabel {
    /// Le même vinyle, étiquette unie à la couleur `color` (playlists, raccourcis sans pochette).
    init(size: CGFloat, color: Color, labelFraction: CGFloat = 0.36, hole: CGFloat = 0) {
        self.init(size: size, labelFraction: labelFraction, hole: hole) { VinylColorLabel(color: color) }
    }
}
