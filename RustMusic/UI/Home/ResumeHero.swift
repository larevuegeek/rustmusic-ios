import SwiftUI

/// « Reprendre l'écoute » : grande carte en verre sur la pochette floutée (comme la 0.5),
/// titre en grand, progression, bouton vert. `wide` : la version des grands écrans, à côté des
/// raccourcis (212 pt de haut).
struct ResumeHero: View {
    var last: RecentFile
    var wide: Bool
    var onResume: () -> Void

    var body: some View {
        let title = last.title ?? last.path.components(separatedBy: "/").last ?? last.path
        let seed = last.album ?? title
        let subtitle = [last.artist, last.album].compactMap { $0 }.joined(separator: " · ")
        BlurredCard(
            art: last.thumbnailPath, seed: seed,
            // En grand, le voile est plus dense : le texte y passe sur les parties claires de la pochette
            veil: wide ? [Color(hex: 0x0A0C0B, alpha: 0.55), Color(hex: 0x0A0C0B, alpha: 0.70), Color(hex: 0x0A0C0B, alpha: 0.85)] : blurredCardVeil,
            actionLabel: String(localized: "Reprendre la lecture"), action: onResume
        ) {
            if wide {
                WideResume(last: last, title: title, seed: seed, subtitle: subtitle, onResume: onResume)
                    .frame(height: 212)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    BlurredCardHead(title: title, subtitle: subtitle) {
                        Overline(String(localized: "Reprendre l'écoute"), tracking: 0.16)
                    } art: {
                        Artwork(last.thumbnailPath, seed: seed, shape: .rounded(14)).coverShadow(radius: 16)
                    }
                    HStack(spacing: 10) {
                        ResumeTime(last: last)
                            .font(.rm(.mono, size: 11, weight: .medium, relativeTo: .caption2))
                            .foregroundStyle(.white.opacity(0.7))
                        ResumeBar(last: last, track: .white.opacity(0.16), fill: .white)
                        Text(formatTime(last.duration ?? 0))
                            .font(.rm(.mono, size: 11, weight: .medium, relativeTo: .caption2))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .padding(.top, 16)
                    BlurredCardButton(String(localized: "Reprendre", comment: "Bouton : reprendre la lecture là où elle s'était arrêtée"), action: onResume)
                        .padding(.top, 14)
                }
                .padding(16)
            }
        }
    }
}

/// La reprise des grands écrans, à côté des raccourcis : la pochette sur toute la hauteur, le titre
/// en grand, et en bas le bouton avec la progression et le temps.
private struct WideResume: View {
    var last: RecentFile
    var title: String
    var seed: String
    var subtitle: String
    var onResume: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        HStack(spacing: 22) {
            Artwork(last.thumbnailPath, seed: seed, shape: .rounded(16))
                .aspectRatio(1, contentMode: .fit)
                .coverShadow(radius: 18)
            VStack(alignment: .leading, spacing: 0) {
                Overline(String(localized: "Reprendre l'écoute"), color: .white.opacity(0.62), tracking: 0.16)
                Text(title)
                    .font(.rm(.text, size: 28, weight: .extraBold, relativeTo: .title))
                    .tracking(-0.84)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .padding(.top, 8)
                Text(subtitle)
                    .rmStyle(.bodyMedium)
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
                    .padding(.top, 4)
                Spacer(minLength: 0)
                HStack(spacing: 18) {
                    BlurredCardButton(String(localized: "Reprendre", comment: "Bouton : reprendre la lecture là où elle s'était arrêtée"), action: onResume)
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 0) {
                            ResumeTime(last: last).foregroundStyle(.white.opacity(0.92))
                            Text(" / " + formatTime(last.duration ?? 0)).foregroundStyle(.white.opacity(0.45))
                        }
                        .font(.rm(.mono, size: 12, weight: .medium, relativeTo: .caption))
                        ResumeBar(last: last, track: .white.opacity(0.14), fill: rm.accent)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }
        .padding(16)
    }
}

/// Où en est l'écoute : la position réelle du lecteur si c'est ce morceau qui y est chargé,
/// sinon celle gardée par le serveur. Seules les vues qui la lisent suivent l'horloge.
private func resumePosition(_ last: RecentFile, player: Player) -> Double {
    let bound = max(last.duration ?? 0, 0)
    let raw = player.currentPath == last.path ? player.clock.position : last.lastPosition
    return min(max(raw, 0), bound)
}

/// Le temps écoulé.
private struct ResumeTime: View {
    var last: RecentFile
    @Environment(Player.self) private var player

    var body: some View {
        Text(formatTime(resumePosition(last, player: player)))
            .monospacedDigit()
    }
}

/// La barre de progression (4 pt).
private struct ResumeBar: View {
    var last: RecentFile
    var track: Color
    var fill: Color
    @Environment(Player.self) private var player

    var body: some View {
        let duration = last.duration ?? 0
        let fraction = progressFraction(resumePosition(last, player: player), of: duration)
        Capsule()
            .fill(track)
            .frame(height: 4)
            .overlay(alignment: .leading) {
                GeometryReader { geo in
                    Capsule().fill(fill).frame(width: geo.size.width * fraction)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }
}
