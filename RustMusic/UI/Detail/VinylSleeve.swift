import SwiftUI

/// Une pochette posée devant son disque (album, playlist, mix, genre) : le vinyle dépasse à
/// droite, sort davantage et tourne quand un titre de `tracks` est en lecture (comme le lecteur
/// plein écran). `label` : l'étiquette du disque (déjà découpée en rond) ; `art` : la pochette.
struct VinylSleeve<Label: View, Art: View>: View {
    var tracks: [Track]
    var size: CGFloat
    @ViewBuilder var label: Label
    @ViewBuilder var art: Art

    @Environment(Player.self) private var player

    init(tracks: [Track], size: CGFloat, @ViewBuilder label: () -> Label, @ViewBuilder art: () -> Art) {
        self.tracks = tracks
        self.size = size
        self.label = label()
        self.art = art()
    }

    var body: some View {
        // Seuls le morceau en cours et la lecture comptent : la vue ne se redessine pas à chaque
        // événement du lecteur
        let playingId = player.current?.id
        let current = playingId != nil && tracks.contains { $0.id == playingId }
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        ZStack {
            SpinningDisc(spinning: current && player.isPlaying, secondsPerTurn: 4) {
                VinylDisc(size: size - 10, labelFraction: 0.34, hole: 6, holeColor: Color(hex: 0x0B0C0C)) { label }
            }
            .offset(x: size * (current ? 0.34 : 0.16))
            .animation(.spring(response: 0.9, dampingFraction: 0.8), value: current)
            .accessibilityHidden(true)
            art
                .frame(width: size, height: size)
                .clipShape(shape)
                .coverShadow(radius: 28)
        }
        .frame(width: size, height: size)
    }
}

/// Fait tourner `content` d'un tour toutes les `secondsPerTurn` secondes tant que `spinning` est
/// vrai ; à l'arrêt il garde son angle et repart de là (le disque du lecteur, celui des pages).
struct SpinningDisc<Content: View>: View {
    var spinning: Bool
    var secondsPerTurn: Double
    @ViewBuilder var content: Content

    /// L'angle parcouru aux tours précédents (degrés), et le début du tour en cours. L'angle
    /// n'est pas ramené dans [0, 360[ : un saut de 360° serait animé à l'arrêt.
    @State private var turned: Double = 0
    @State private var since: Date?

    init(spinning: Bool, secondsPerTurn: Double, @ViewBuilder content: () -> Content) {
        self.spinning = spinning
        self.secondsPerTurn = secondsPerTurn
        self.content = content()
    }

    var body: some View {
        TimelineView(.animation(paused: !spinning)) { timeline in
            content.rotationEffect(.degrees(angle(at: timeline.date)))
        }
        .onChange(of: spinning, initial: true) { _, now in
            if now {
                since = .now
            } else if let since {
                turned += Date.now.timeIntervalSince(since) * degreesPerSecond
                self.since = nil
            }
        }
    }

    private var degreesPerSecond: Double { 360 / max(secondsPerTurn, 0.1) }

    private func angle(at date: Date) -> Double {
        turned + (since.map { max(0, date.timeIntervalSince($0)) * degreesPerSecond } ?? 0)
    }
}
