import SwiftUI

/// Largeur du mini-lecteur à partir de laquelle le temps s'affiche (grands écrans, iPhone à l'horizontale).
private let miniTimeMinWidth: CGFloat = 480

/// Le mini-lecteur, dans l'accessoire de la barre d'onglets (le verre liquide d'iOS 26) : pochette,
/// titre et « artiste · qualité », le temps (s'il y a la place), lecture avec l'avancée en anneau,
/// et suivant. Barre d'onglets réduite (`.inline`) : la version compacte, sans sous-titre ni temps.
/// Le toucher (ouvrir le lecteur) est géré par la coquille. Le corps ne lit que le morceau, la
/// sortie et la durée : la position n'est lue que par l'anneau et le temps.
struct MiniPlayer: View {
    @Environment(Player.self) private var player
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    /// Assez de place pour le temps : seul le passage du seuil redessine la barre, pas chaque largeur.
    @State private var roomForTime = false

    var body: some View {
        let inline = placement == .inline
        HStack(spacing: 0) {
            if let track = player.current {
                Artwork(track.thumbnailPath, seed: track.album ?? track.title, shape: .rounded(inline ? 6 : 8))
                    .frame(width: inline ? 28 : 36, height: inline ? 28 : 36)
                    .padding(.leading, inline ? 8 : 6)
                MiniTitle(track: track, output: player.output, compact: inline)
                    .padding(.leading, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(track.id)
                    .transition(.opacity)
                // Le temps, si la barre est assez large
                if !inline, roomForTime, player.duration > 0 {
                    MiniTime(duration: player.duration)
                        .padding(.horizontal, 10)
                }
                MiniButtons(compact: inline)
                    .padding(.trailing, inline ? 4 : 6)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: player.current?.id)
        .onGeometryChange(for: Bool.self) { $0.size.width >= miniTimeMinWidth } action: { roomForTime = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityHint("Ouvrir le lecteur")
    }
}

/// Titre, puis « Sur l'appareil · artiste · HI-RES » (la sortie en accent, le Hi-Res en or).
private struct MiniTitle: View {
    var track: Track
    var output: NetworkDevice?
    var compact: Bool
    @Environment(\.palette) private var rm

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(track.title)
                .font(.rm(.text, size: compact ? 13 : 14, weight: .bold, relativeTo: .subheadline))
                .foregroundStyle(rm.label)
                .lineLimit(1)
            if !compact {
                Text(subtitle)
                    .font(.rm(.bodySmall))
                    .foregroundStyle(rm.label.opacity(0.68))
                    .lineLimit(1)
            }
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
    @Environment(\.palette) private var rm

    var body: some View {
        HStack(spacing: 0) {
            Text(formatTime(player.clock.position)).foregroundStyle(rm.label.opacity(0.92))
            Text(" / " + formatTime(duration)).foregroundStyle(rm.label.opacity(0.45))
        }
        .font(.rm(.mono, size: 12, weight: .medium, relativeTo: .caption))
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
    }
}

/// Lecture (l'avancée du morceau en anneau d'accent autour) et suivant.
private struct MiniButtons: View {
    var compact: Bool
    @Environment(Player.self) private var player
    @Environment(\.palette) private var rm

    var body: some View {
        let playing = player.isPlaying
        HStack(spacing: compact ? 0 : 2) {
            Button { player.togglePlay() } label: {
                ZStack {
                    MiniRing(duration: player.duration)
                    PlayPauseGlyph(playing: playing, buffering: player.isBuffering, iconSize: compact ? 14 : 16, ink: rm.label)
                }
                .frame(width: compact ? 32 : 38, height: compact ? 32 : 38)
                .contentShape(.circle)
            }
            .buttonStyle(PressableStyle(scale: 0.88))
            .accessibilityLabel(playLabel(playing))

            Button { player.next() } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: compact ? 16 : 19, weight: .semibold))
                    .foregroundStyle(rm.label.opacity(player.hasNext ? 1 : 0.35))
                    .frame(width: compact ? 32 : 38, height: compact ? 32 : 38)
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
        ProgressRing(fraction: fraction, color: rm.accent, trackColor: rm.label.opacity(0.14), lineWidth: 2.5)
    }
}
