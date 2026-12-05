import SwiftUI

/// Les symboles SF partagés, pour que « aimé », « lire ensuite »… aient partout la même icône.
enum Glyphs {
    static let liked = "heart.fill"
    static let like = "heart"
    static let playNext = "text.line.first.and.arrowtriangle.forward"
    static let addToQueue = "text.append"
    static let addToPlaylist = "text.badge.plus"
    static let album = "opticaldisc"
    static let artist = "music.microphone"
    static let remove = "minus.circle"
    static let more = "ellipsis"
    static let play = "play.fill"
    static let shuffle = "shuffle"
    static let sort = "arrow.up.arrow.down"
    static let grid = "square.grid.2x2"
    static let list = "list.bullet"
}

/// Égaliseur animé du morceau en cours (figé en pause). L'animation n'existe que pendant la
/// lecture et ne redessine que le canevas.
struct NowPlayingBars: View {
    var playing: Bool
    var color: Color

    /// Durée d'une montée de chaque barre (s).
    private static let durations: [Double] = [0.42, 0.56, 0.38, 0.50]
    /// Les hauteurs figées de l'égaliseur en pause.
    private static let paused: [Double] = [0.45, 0.8, 0.35, 0.6]
    /// Origine commune : les égaliseurs de l'écran battent ensemble.
    private static let origin = Date.timeIntervalSinceReferenceDate

    init(playing: Bool, color: Color) {
        self.playing = playing
        self.color = color
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !playing)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate - Self.origin
            Canvas { ctx, size in
                let count = 4
                let gap = size.width * 0.12
                let barW = (size.width - gap * CGFloat(count - 1)) / CGFloat(count)
                for i in 0..<count {
                    let fraction = playing ? Self.height(i, at: t) : Self.paused[i]
                    let h = size.height * fraction
                    let rect = CGRect(x: CGFloat(i) * (barW + gap), y: size.height - h, width: barW, height: h)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: barW / 2), with: .color(color))
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// Aller-retour de 25 % à 100 % de la hauteur, adouci, décalé de 60 ms par barre.
    private static func height(_ i: Int, at t: Double) -> Double {
        let local = t - Double(i) * 0.06
        guard local > 0 else { return 0.25 }
        let phase = (local / durations[i]).truncatingRemainder(dividingBy: 2)
        let x = phase < 1 ? phase : 2 - phase
        let eased = x * x * (3 - 2 * x)
        return 0.25 + 0.75 * eased
    }
}
