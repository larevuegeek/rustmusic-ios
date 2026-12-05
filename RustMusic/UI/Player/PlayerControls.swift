import SwiftUI

/// Barre de progression d'accent : la réglette native, qui suit la lecture tant qu'on ne la
/// touche pas et ne saute qu'au lâcher (le temps visé s'affiche pendant le glissement).
struct PlayerScrubber: View {
    @Environment(Player.self) private var player
    /// Le temps visé pendant un glissement.
    @State private var scrubbing: Double?

    var body: some View {
        let duration = player.duration
        // Durée inconnue (flux, début de chargement) : pas de barre à remplir ni de saut possible
        let known = duration > 0
        VStack(spacing: 2) {
            ScrubberSlider(duration: duration, known: known, scrubbing: $scrubbing)
            HStack(spacing: 0) {
                ScrubberTime(duration: duration, known: known, scrubbing: scrubbing, remaining: false)
                Group {
                    if let t = player.current {
                        QualityBadge(t.quality, onDark: true, text: t.qualityLine)
                    }
                }
                .frame(maxWidth: .infinity)
                ScrubberTime(duration: duration, known: known, scrubbing: scrubbing, remaining: true)
            }
        }
    }
}

/// La réglette seule : elle seule (et les deux temps) suit la position, quatre fois par seconde.
private struct ScrubberSlider: View {
    var duration: Double
    var known: Bool
    @Binding var scrubbing: Double?
    @Environment(Player.self) private var player
    @Environment(\.palette) private var rm

    var body: some View {
        RmSlider(
            value: known ? player.clock.position : 0,
            in: 0...max(duration, 1),
            tint: rm.accent,
            onChanging: { scrubbing = $0 },
            onCommit: { player.seek(to: $0) }
        )
        .disabled(!known)
        .accessibilityLabel("Position dans le morceau")
        .accessibilityValue(formatTime(player.clock.position))
    }
}

/// Un temps de la barre de progression : écoulé, ou restant (« -2:31 »).
private struct ScrubberTime: View {
    var duration: Double
    var known: Bool
    var scrubbing: Double?
    var remaining: Bool
    @Environment(Player.self) private var player

    var body: some View {
        let shown = scrubbing ?? player.clock.position
        let text = if remaining {
            known ? "-" + formatTime(max(0, duration - shown.rounded(.down))) : "--:--"
        } else {
            formatTime(shown)
        }
        Text(text)
            .font(.rm(.mono, size: 12, weight: .medium, relativeTo: .caption))
            .foregroundStyle(onPlayer.opacity(0.6))
            .monospacedDigit()
            .frame(minWidth: 52, alignment: remaining ? .trailing : .leading)
    }
}

/// Ce que fait le bouton de lecture : « Pause » pendant la lecture, « Lecture » sinon.
func playLabel(_ playing: Bool) -> String {
    playing ? String(localized: "Pause", comment: "Bouton : mettre en pause") : String(localized: "Lecture", comment: "Bouton : lancer la lecture")
}

/// Le contenu du disque de lecture : l'icône lecture/pause en `ink`, ou un indicateur pendant le
/// chargement. Le disque lui-même (taille, fond) est posé par l'appelant.
struct PlayPauseGlyph: View {
    var playing: Bool
    var buffering: Bool
    var iconSize: CGFloat
    var ink: Color = .nightInk

    var body: some View {
        if buffering && !playing {
            ProgressView().tint(ink).controlSize(iconSize > 30 ? .large : .regular)
        } else {
            Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.system(size: iconSize, weight: .bold))
                .foregroundStyle(ink)
                .contentTransition(.symbolEffect(.replace))
        }
    }
}

/// Aléatoire, précédent, lecture, suivant, répéter.
struct PlayerControlsRow: View {
    @Environment(Player.self) private var player
    @Environment(\.palette) private var rm

    var body: some View {
        let accent = rm.accentText
        let playing = player.isPlaying
        HStack {
            ModeButton(
                icon: "shuffle",
                label: player.shuffle ? String(localized: "Désactiver la lecture aléatoire") : String(localized: "Lecture aléatoire"),
                active: player.shuffle, accent: accent
            ) { player.toggleShuffle() }
            Spacer(minLength: 0)
            ControlButton(icon: "backward.fill", label: String(localized: "Précédent", comment: "Bouton : morceau précédent")) { player.previous() }
            Spacer(minLength: 0)
            // Lecture : disque clair, icône sombre
            Button { player.togglePlay() } label: {
                PlayPauseGlyph(playing: playing, buffering: player.isBuffering, iconSize: 34)
                    .frame(width: 76, height: 76)
                    .background(onPlayer, in: .circle)
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 5)
            }
            .buttonStyle(PressableStyle(scale: 0.9))
            .accessibilityLabel(playLabel(playing))
            .sensoryFeedback(.impact(weight: .light), trigger: playing)
            Spacer(minLength: 0)
            ControlButton(icon: "forward.fill", label: String(localized: "Suivant", comment: "Bouton : morceau suivant"), enabled: player.hasNext) {
                player.next()
            }
            Spacer(minLength: 0)
            ModeButton(
                icon: player.repeatMode == .one ? "repeat.1" : "repeat",
                label: repeatLabel(player.repeatMode),
                active: player.repeatMode != .off, accent: accent
            ) { player.cycleRepeat() }
        }
        .padding(.vertical, 4)
    }
}

/// Ce que fait le bouton répéter, selon le mode en cours.
private func repeatLabel(_ mode: RepeatMode) -> String {
    switch mode {
    case .off: String(localized: "Répéter")
    case .all: String(localized: "Répéter le titre")
    case .one: String(localized: "Ne plus répéter")
    }
}

/// Aléatoire / répéter : teinte d'accent et point quand actif.
private struct ModeButton: View {
    var icon: String
    var label: String
    var active: Bool
    var accent: Color
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(active ? accent : onPlayer.opacity(0.65))
                    .contentTransition(.symbolEffect(.replace))
                Circle().fill(active ? accent : .clear).frame(width: 4, height: 4)
            }
            .frame(width: 48, height: 48)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: active)
    }
}

/// Précédent / suivant : grande icône qui se tasse sous le doigt, estompée quand inactive.
private struct ControlButton: View {
    var icon: String
    var label: String
    var enabled = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(onPlayer.opacity(enabled ? 1 : 0.35))
                .frame(width: 60, height: 60)
                .contentShape(.circle)
        }
        .buttonStyle(PressableStyle(scale: 0.82))
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}
