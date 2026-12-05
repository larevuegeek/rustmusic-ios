import SwiftUI

// La marque RustMusic : l'icône (carré noir et casque vert) et le logotype « RustMusic ».

/// Le casque du logo officiel RustMusic (Phosphor headphones-fill), tracé dans une boîte de
/// 256 × 256 puis mis à l'échelle du cadre (toujours carré, centré).
struct HeadphonesShape: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let s = side / 256
        let ox = rect.midX - side / 2, oy = rect.midY - side / 2
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }

        // Repris de res/drawable/rm_headphones.xml (chemin SVG, arcs convertis en arcs de cercle)
        var path = Path()
        var cur = p(232, 128)
        path.move(to: cur)
        func line(_ x: CGFloat, _ y: CGFloat) { cur = p(x, y); path.addLine(to: cur) }
        func arc(_ r: CGFloat, large: Bool, sweep: Bool, _ x: CGFloat, _ y: CGFloat) {
            let end = p(x, y)
            path.addSVGArc(from: cur, to: end, radius: r * s, large: large, sweep: sweep)
            cur = end
        }
        line(232, 184)
        arc(24, large: false, sweep: true, 208, 208)
        line(192, 208)
        arc(24, large: false, sweep: true, 168, 184)
        line(168, 144)
        arc(24, large: false, sweep: true, 192, 120)
        line(215.65, 120)
        arc(87.71, large: false, sweep: false, 128.68, 40)
        line(128, 40)
        arc(88, large: false, sweep: false, 40.36, 120)
        line(64, 120)
        arc(24, large: false, sweep: true, 88, 144)
        line(88, 184)
        arc(24, large: false, sweep: true, 64, 208)
        line(48, 208)
        arc(24, large: false, sweep: true, 24, 184)
        line(24, 128)
        arc(104.11, large: false, sweep: true, 201.89, 54.66)
        arc(103.4, large: false, sweep: true, 232, 128)
        path.closeSubpath()
        return path
    }

    /// Le dégradé vert officiel de la 0.5 (#4ADE80 en haut du casque, #16A34A en bas).
    static let gradient = LinearGradient(
        colors: [Color(hex: 0x4ADE80), Color(hex: 0x16A34A)],
        startPoint: UnitPoint(x: 0.5, y: 24 / 256),
        endPoint: UnitPoint(x: 0.5, y: 208 / 256)
    )
}

private extension Path {
    /// Un arc SVG (`A r r 0 large sweep x y`, rayons égaux, sans rotation) en arc de cercle : on
    /// retrouve son centre à partir des deux extrémités (paramétrage « endpoint » de la norme SVG).
    mutating func addSVGArc(from p1: CGPoint, to p2: CGPoint, radius: CGFloat, large: Bool, sweep: Bool) {
        let x1 = (p1.x - p2.x) / 2, y1 = (p1.y - p2.y) / 2
        var r = radius
        let d2 = x1 * x1 + y1 * y1
        // Rayon trop court pour relier les deux points : la norme l'agrandit juste assez
        if d2 > r * r { r = d2.squareRoot() }
        let sign: CGFloat = large != sweep ? 1 : -1
        let coef = sign * max(0, (r * r - d2) / d2).squareRoot()
        let cx = coef * y1 + (p1.x + p2.x) / 2
        let cy = -coef * x1 + (p1.y + p2.y) / 2
        let start = atan2(p1.y - cy, p1.x - cx)
        let end = atan2(p2.y - cy, p2.x - cx)
        // Repère à y vers le bas : « sweep » SVG (angles croissants) = clockwise: false pour SwiftUI
        addArc(center: CGPoint(x: cx, y: cy), radius: r, startAngle: .radians(start), endAngle: .radians(end), clockwise: !sweep)
    }
}

/// Reflets de l'arête, en tour d'horloge depuis 3 h : reflet en haut, un peu vers la gauche (252°), rappel en face (72°).
private let glassRim = Gradient(stops: [
    .init(color: .white.opacity(0.04), location: 0),
    .init(color: .white.opacity(0.04), location: 0.10),
    .init(color: .white.opacity(0.12), location: 0.20),
    .init(color: .white.opacity(0.04), location: 0.30),
    .init(color: .white.opacity(0.04), location: 0.58),
    .init(color: .white.opacity(0.26), location: 0.70),
    .init(color: .white.opacity(0.04), location: 0.82),
    .init(color: .white.opacity(0.04), location: 1),
])

/// L'icône de RustMusic : le carré arrondi et le casque de la 0.5, sur un noir uni,
/// arête en verre liquide qui s'allume dans les coins, casque au dégradé vert officiel.
///
/// - `size` : côté de l'icône, en points.
/// - `glow` : halo vert autour de l'icône.
/// - `rim` : le liseré « verre » de l'arête (le splash s'en passe).
struct RustMusicIcon: View {
    var size: CGFloat
    var glow: Bool = false
    var rim: Bool = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 112 / 512, style: .continuous)
        ZStack {
            shape.fill(Color.black)
            HeadphonesShape()
                .fill(HeadphonesShape.gradient)
                .padding(size * 0.15)
            // Un fil très fin, presque invisible, qui s'allume en haut un peu vers la gauche
            // (reflet principal) et en bas en face (rappel), comme une arête de verre.
            if rim {
                shape.strokeBorder(AngularGradient(gradient: glassRim, center: .center), lineWidth: size < 48 ? 0.75 : 1)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: glow ? Color.emerald.opacity(0.55) : .clear, radius: glow ? size * 0.18 : 0)
        .accessibilityHidden(true)
    }
}

/// Le logotype « Rust**Music** » de la barre de titre de la 0.5 : Inter extra-gras, serré,
/// « Music » en accent. `color` remplace la couleur de « Rust » (le texte du thème sinon).
struct RustMusicWordmark: View {
    var fontSize: CGFloat = 17
    var color: Color? = nil

    @Environment(\.palette) private var rm

    var body: some View {
        var rust = AttributedString("Rust")
        rust.foregroundColor = color ?? rm.label
        var music = AttributedString("Music")
        music.foregroundColor = rm.accent
        return Text(rust + music)
            .font(.rm(.brand, size: fontSize, weight: .extraBold))
            .tracking(-0.055 * fontSize)
            .lineLimit(1)
            .fixedSize()
            .accessibilityLabel(Text(verbatim: "RustMusic"))
    }
}

#Preview {
    VStack(spacing: 24) {
        RustMusicIcon(size: 96, glow: true)
        RustMusicIcon(size: 40)
        RustMusicWordmark(fontSize: 38)
    }
    .padding(40)
    .background(Color.nightInk)
}
