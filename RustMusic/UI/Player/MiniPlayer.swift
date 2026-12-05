import SwiftUI

/// Les mesures du mini-lecteur : la pochette posée à `inset` du bord, et les coins de la carte
/// concentriques à ceux de la pochette (rayon de la pochette + marge), comme sur Android.
private enum Mini {
    static let height: CGFloat = 64
    static let inset: CGFloat = 8
    static let art: CGFloat = height - 2 * inset
    static let artRadius: CGFloat = 10
    static let radius: CGFloat = artRadius + inset
}

/// Le mini-lecteur, carte flottante au-dessus de la barre d'onglets (le verre d'iOS 26, teinté des
/// couleurs de la pochette) : pochette, titre et « artiste · qualité », le temps écoulé et la durée,
/// lecture avec l'avancée en anneau, et suivant. Toucher ou glisser vers le haut ouvre le lecteur
/// (`onOpen`). Le corps ne lit que le morceau, la sortie et la durée : la position n'est lue que
/// par l'anneau et le temps.
struct MiniPlayer: View {
    var onOpen: () -> Void
    @Environment(Player.self) private var player
    @State private var colors = CoverColors.fallback(seed: "")

    var body: some View {
        if let track = player.current {
            let seed = track.album ?? track.title
            let shape = RoundedRectangle(cornerRadius: Mini.radius, style: .continuous)
            HStack(spacing: 0) {
                Artwork(track.thumbnailPath, seed: seed, shape: .rounded(Mini.artRadius))
                    .frame(width: Mini.art, height: Mini.art)
                    .padding(.leading, Mini.inset)
                MiniTitle(track: track, output: player.output)
                    .padding(.leading, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(track.id)
                    .transition(.opacity)
                if player.duration > 0 {
                    MiniTime(duration: player.duration)
                        .padding(.leading, 10)
                        .padding(.trailing, 4)
                }
                MiniButtons()
                    .padding(.trailing, 6)
            }
            .frame(height: Mini.height)
            .contentShape(shape)
            .glassEffect(.regular.tint(colors.top.opacity(0.55)).interactive(), in: shape)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04), .white.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1
                )
            )
            // Textes en blanc sur le verre sombre, quel que soit le thème (comme Android)
            .environment(\.colorScheme, .dark)
            .shadow(color: .black.opacity(0.28), radius: 16, y: 6)
            .onTapGesture(perform: onOpen)
            .gesture(DragGesture(minimumDistance: 12).onEnded { if $0.translation.height < -12 { onOpen() } })
            .artColors(track.thumbnailPath, seed: seed, into: $colors)
            .animation(.easeInOut(duration: 0.25), value: track.id)
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: Text("Ouvrir le lecteur"), onOpen)
            .accessibilityHint("Ouvrir le lecteur")
        }
    }
}

/// Titre, puis « Sur l'appareil · artiste · HI-RES » (la sortie en accent, le Hi-Res en or).
private struct MiniTitle: View {
    var track: Track
    var output: NetworkDevice?
    @Environment(\.palette) private var rm

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(track.title)
                .font(.rm(.text, size: 14, weight: .bold, relativeTo: .subheadline))
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(subtitle)
                .font(.rm(.bodySmall))
                .foregroundStyle(.white.opacity(0.68))
                .lineLimit(1)
        }
    }

    private var subtitle: AttributedString {
        var s = AttributedString()
        if let output {
            var on = AttributedString(localized: "Sur \(output.name)", comment: "L'appareil du réseau qui joue la musique")
            on.foregroundColor = rm.accentText
            s += on
            s += AttributedString(" · ")
        }
        s += AttributedString(track.artist ?? "")
        if let q = track.quality, q.hiRes {
            if track.artist != nil { s += AttributedString(" · ") }
            var tag = AttributedString(q.label.uppercased())
            tag.foregroundColor = rm.gold
            tag.font = .rm(.mono, size: 11, weight: .medium, relativeTo: .footnote)
            s += tag
        }
        return s
    }
}

/// Le temps écoulé et la durée, en chiffres de la police à chasse fixe.
private struct MiniTime: View {
    var duration: Double
    @Environment(Player.self) private var player

    var body: some View {
        HStack(spacing: 0) {
            Text(formatTime(player.clock.position)).foregroundStyle(.white.opacity(0.92))
            Text(" / " + formatTime(duration)).foregroundStyle(.white.opacity(0.45))
        }
        .font(.rm(.mono, size: 12, weight: .medium, relativeTo: .caption))
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// Lecture (l'avancée du morceau en anneau d'accent autour) et suivant.
private struct MiniButtons: View {
    @Environment(Player.self) private var player

    var body: some View {
        let playing = player.isPlaying
        HStack(spacing: 2) {
            Button { player.togglePlay() } label: {
                ZStack {
                    MiniRing(duration: player.duration)
                    PlayPauseGlyph(playing: playing, buffering: player.isBuffering, iconSize: 16, ink: .white)
                }
                .frame(width: 40, height: 40)
                .contentShape(.circle)
            }
            .buttonStyle(PressableStyle(scale: 0.88))
            .accessibilityLabel(playLabel(playing))

            Button { player.next() } label: {
                TrackSkipGlyph(forward: true, size: 17)
                    .foregroundStyle(.white.opacity(player.hasNext ? 1 : 0.35))
                    .frame(width: 40, height: 40)
                    .contentShape(.rect)
            }
            .buttonStyle(PressableStyle(scale: 0.85))
            .disabled(!player.hasNext)
            .accessibilityLabel("Suivant")
        }
    }
}

/// L'anneau d'avancée : lui seul suit la position.
private struct MiniRing: View {
    var duration: Double
    @Environment(Player.self) private var player
    @Environment(\.palette) private var rm

    var body: some View {
        let fraction = progressFraction(player.clock.position, of: duration)
        ProgressRing(fraction: fraction, color: rm.accent, trackColor: .white.opacity(0.16), lineWidth: 2.5)
    }
}
