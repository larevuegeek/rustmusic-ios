import SwiftUI

/// Fond des onglets : noir profond, avec une lueur très discrète en haut. Sans lecture elle est
/// verte ; pendant l'écoute elle prend, en fondu, la couleur de la pochette du morceau.
/// Limitée à la taille d'un téléphone pour que la tablette reste sombre.
struct AmbientGlow: View {
    @Environment(Player.self) private var player
    @Environment(\.palette) private var rm

    var body: some View {
        if rm.isDark {
            // Seul le morceau compte : la vue ne suit pas les autres événements du lecteur
            AmbientGlowLayer(track: player.current, accent: rm.accent)
        }
    }
}

private struct AmbientGlowLayer: View {
    var track: Track?
    var accent: Color
    @State private var art: CoverColors

    init(track: Track?, accent: Color) {
        self.track = track
        self.accent = accent
        _art = State(initialValue: knownArtColors(track?.thumbnailPath, seed: track?.album ?? track?.title ?? ""))
    }

    var body: some View {
        let playing = track != nil
        // La couleur de la pochette, ravivée (les couleurs du lecteur sont assombries)
        let color = playing ? art.top.lerp(.white, 0.08) : accent
        let strength = playing ? 0.22 : 0.09
        GeometryReader { geo in
            let unit = min(geo.size.width, 420)
            ZStack(alignment: .topLeading) {
                glow(color, alpha: strength, center: CGPoint(x: unit * 0.15, y: 0), radius: unit * 1.05)
                glow(color, alpha: strength * 0.55, center: CGPoint(x: geo.size.width, y: unit * 0.35), radius: unit * 0.8)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.9), value: color)
        .animation(.easeInOut(duration: 0.9), value: strength)
        .artColors(track?.thumbnailPath, seed: track?.album ?? track?.title ?? "", into: $art)
        .accessibilityHidden(true)
    }

    private func glow(_ c: Color, alpha: Double, center: CGPoint, radius: CGFloat) -> some View {
        RadialGradient(colors: [c.opacity(alpha), c.opacity(0)], center: .center, startRadius: 0, endRadius: radius)
            .frame(width: radius * 2, height: radius * 2)
            .offset(x: center.x - radius, y: center.y - radius)
    }
}
