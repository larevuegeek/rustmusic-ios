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

/// Aléatoire, −10 s, précédent, lecture, suivant, +10 s, répéter : sept commandes sur une ligne,
/// des plus discrètes (les modes, aux bouts) à la plus marquée (la lecture, au centre).
struct PlayerControlsRow: View {
    @Environment(Player.self) private var player
    @Environment(\.palette) private var rm

    var body: some View {
        let accent = rm.accentText
        let playing = player.isPlaying
        let seekable = player.duration > 0
        HStack(spacing: 0) {
            ModeButton(
                icon: "shuffle",
                label: player.shuffle ? String(localized: "Désactiver la lecture aléatoire") : String(localized: "Lecture aléatoire"),
                active: player.shuffle, accent: accent
            ) { player.toggleShuffle() }
            Spacer(minLength: 0)
            ControlButton(frame: 44, label: String(localized: "Reculer de 10 secondes"), enabled: seekable) {
                player.seek(by: -10)
            } glyph: {
                Image(systemName: "gobackward.10").font(.system(size: 20, weight: .semibold))
            }
            Spacer(minLength: 0)
            ControlButton(frame: 48, label: String(localized: "Précédent", comment: "Bouton : morceau précédent")) {
                player.previous()
            } glyph: {
                TrackSkipGlyph(forward: false, size: 20)
            }
            Spacer(minLength: 0)
            // Lecture : un disque blanc plein, icône sombre
            Button { player.togglePlay() } label: {
                PlayPauseGlyph(playing: playing, buffering: player.isBuffering, iconSize: 25)
                    .frame(width: 66, height: 66)
                    .background(onPlayer, in: .circle)
                    .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
                    .contentShape(.circle)
            }
            .buttonStyle(PressableStyle(scale: 0.9, dim: 1))
            .accessibilityLabel(playLabel(playing))
            .sensoryFeedback(.impact(weight: .light), trigger: playing)
            Spacer(minLength: 0)
            ControlButton(frame: 48, label: String(localized: "Suivant", comment: "Bouton : morceau suivant"), enabled: player.hasNext) {
                player.next()
            } glyph: {
                TrackSkipGlyph(forward: true, size: 20)
            }
            Spacer(minLength: 0)
            ControlButton(frame: 44, label: String(localized: "Avancer de 10 secondes"), enabled: seekable) {
                player.seek(by: 10)
            } glyph: {
                Image(systemName: "goforward.10").font(.system(size: 20, weight: .semibold))
            }
            Spacer(minLength: 0)
            ModeButton(
                icon: player.repeatMode == .one ? "repeat.1" : "repeat",
                label: repeatLabel(player.repeatMode),
                active: player.repeatMode != .off, accent: accent
            ) { player.cycleRepeat() }
        }
        .padding(.vertical, 6)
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
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(active ? accent : onPlayer.opacity(0.6))
                    .contentTransition(.symbolEffect(.replace))
                Circle().fill(active ? accent : .clear).frame(width: 4, height: 4)
            }
            .frame(width: 38, height: 44)
            .contentShape(.circle)
        }
        .buttonStyle(HaloStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: active)
    }
}

/// Précédent / suivant / sauts de 10 s : un glyphe sans fond (dans un rond de `frame`), un halo
/// sous le doigt, estompé quand inactif.
private struct ControlButton<Glyph: View>: View {
    var frame: CGFloat
    var label: String
    var enabled = true
    var action: () -> Void
    @ViewBuilder var glyph: Glyph

    var body: some View {
        Button(action: action) {
            glyph
                .foregroundStyle(onPlayer.opacity(enabled ? 1 : 0.35))
                .frame(width: frame, height: frame)
                .contentShape(.circle)
        }
        .buttonStyle(HaloStyle())
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

/// Morceau suivant (ou précédent, `forward` faux) : le triangle plein et arrondi de la lecture, et
/// une barre fine (celle de `forward.end` ; le symbole plein du système a une barre épaisse).
struct TrackSkipGlyph: View {
    var forward: Bool
    var size: CGFloat

    var body: some View {
        HStack(spacing: size * 0.08) {
            Image(systemName: "play.fill").font(.system(size: size, weight: .medium))
            Capsule().frame(width: size * 0.12, height: size * 0.86)
        }
        .scaleEffect(x: forward ? 1 : -1)
    }
}

/// Les commandes sans fond du lecteur : sous le doigt, l'icône se tasse et un halo clair apparaît
/// derrière elle (le disque de la taille du bouton).
struct HaloStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .scaleEffect(pressed ? 0.86 : 1)
            .background {
                Circle()
                    .fill(onPlayer.opacity(pressed ? 0.14 : 0))
                    .scaleEffect(pressed ? 1 : 0.6)
            }
            .animation(pressed ? .easeOut(duration: 0.08) : .spring(duration: 0.35), value: pressed)
    }
}
