import SwiftUI

/// Arrivée douce (le geste se pose) et sortie adoucie (le fondu final).
private let settle = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.22, y: 1), endControlPoint: UnitPoint(x: 0.36, y: 1))
private let fastOutSlowIn = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.4, y: 0), endControlPoint: UnitPoint(x: 0.2, y: 1))

// Chronologie, en millisecondes depuis l'apparition (la version Android dure 3,4 s : ici, ~1,1 s)
private let pulseFrom = 40.0
private let pulseTop = 200.0
private let pulseTo = 440.0
private let pairFrom = 120.0 // le disque sort de derrière l'icône
private let pairTo = 640.0
private let exitFrom = 760.0 // tout s'efface en s'agrandissant à peine
private let exitTo = 1140.0
private let spinPeriod = 900.0

private let iconSize: CGFloat = 92
private let vinylSize: CGFloat = 88
private let pairIcon: CGFloat = -22 // décalages qui recentrent le couple icône + disque
private let pairVinyl: CGFloat = 28

/// Avancement de `t` entre `from` et `to`, de 0 à 1, adouci par `curve`.
private func span(_ t: Double, _ from: Double, _ to: Double, _ curve: UnitCurve = settle) -> Double {
    curve.value(at: min(1, max(0, (t - from) / (to - from))))
}

/// Splash animé au démarrage, posé par-dessus l'application, une seule fois par lancement.
///
/// Il reprend l'icône au centre de l'écran sur le fond de l'écran de lancement (pour un passage
/// sans saut) : petite pulsation, un vinyle sort de derrière l'icône en tournant, puis tout
/// s'efface en s'agrandissant à peine. Sur Android le logo s'envole ensuite se poser dans la
/// barre de l'accueil ; sur iOS le splash reste court et s'efface sur place.
/// Avec « Réduire les animations », un simple fondu.
struct SplashOverlay: View {
    var onFinished: () -> Void

    @Environment(\.palette) private var rm
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSince(start) * 1000
            let exit = span(t, exitFrom, exitTo, fastOutSlowIn)
            let pair = reduceMotion ? 0 : span(t, pairFrom, pairTo)
            let pulse = reduceMotion ? 0 : span(t, pulseFrom, pulseTop) - span(t, pulseTop, pulseTo)
            ZStack {
                Color.nightInk
                // Le vinyle, derrière l'icône
                vinyl(angle: t * 360 / spinPeriod)
                    .offset(x: pairVinyl * pair)
                    .opacity(reduceMotion ? 0 : 1)
                // L'icône, au-dessus du disque, avec une ombre qui l'en détache
                RustMusicIcon(size: iconSize, rim: false)
                    .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
                    .scaleEffect(1 + 0.05 * pulse)
                    .offset(x: pairIcon * pair)
            }
            .scaleEffect(reduceMotion ? 1 : 1 + 0.04 * exit)
            .opacity(1 - exit)
        }
        .ignoresSafeArea()
        // Absorbe les touches tant que le splash est visible
        .contentShape(Rectangle())
        .onTapGesture {}
        .accessibilityHidden(true)
        .task {
            try? await Task.sleep(for: .milliseconds(Int(exitTo)))
            onFinished()
        }
    }

    /// Le disque du splash : galette, étiquette d'accent et un repère clair pour le voir tourner.
    private func vinyl(angle: Double) -> some View {
        let label = vinylSize * 0.36
        return ZStack {
            VinylGrooves()
            ZStack(alignment: .top) {
                Circle().fill(LinearGradient(colors: [rm.accent, rm.accent.lerp(.black, 0.35)], startPoint: .topLeading, endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: 1).fill(.white.opacity(0.6)).frame(width: 2, height: 7).padding(.top, 2)
            }
            .frame(width: label, height: label)
            .rotationEffect(.degrees(angle))
            Circle().fill(Color(hex: 0x0A0B0B)).frame(width: 3, height: 3)
        }
        .frame(width: vinylSize, height: vinylSize)
    }
}
