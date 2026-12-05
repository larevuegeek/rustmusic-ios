import SwiftUI

// Le bas du lecteur plein écran : la carte du titre suivant (qui ouvre la file d'attente), puis
// une rangée d'icônes nues (paroles, sortie audio, minuterie, infos).

/// Le titre qui vient ensuite, en carte de verre fumé : petite pochette, « À suivre », titre et
/// artiste. La toucher ouvre la file (`open` vrai : elle est ouverte, la toucher la referme).
struct UpNextCard: View {
    var open: Bool
    var action: () -> Void
    @Environment(Player.self) private var player

    var body: some View {
        let next = player.upNext.first?.track
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Button(action: action) {
            HStack(spacing: 12) {
                Group {
                    if let next {
                        Artwork(next.thumbnailPath, seed: next.album ?? next.title, shape: .rounded(8))
                    } else {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(onPlayer.opacity(0.1))
                            .overlay(Image(systemName: "music.note.list").font(.system(size: 15, weight: .semibold)).foregroundStyle(onPlayer.opacity(0.5)))
                    }
                }
                .frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "À suivre", comment: "Panneau du lecteur : la file d'attente").uppercased())
                        .font(.rm(.text, size: 10, weight: .bold, relativeTo: .caption2))
                        .tracking(1.2)
                        .foregroundStyle(onPlayer.opacity(0.55))
                    Group {
                        if let next {
                            Text(titleLine(next))
                        } else {
                            Text("Fin de la file", comment: "Carte « À suivre » du lecteur : aucun morceau après celui-ci")
                                .foregroundStyle(onPlayer.opacity(0.6))
                        }
                    }
                    .font(.rm(.text, size: 14, weight: .semibold, relativeTo: .subheadline))
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(next?.id)
                .transition(.opacity)
                Image(systemName: open ? "chevron.down" : "chevron.up")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(onPlayer.opacity(0.55))
                    .contentTransition(.symbolEffect(.replace))
                    .padding(.trailing, 4)
            }
            .padding(8)
            .contentShape(shape)
        }
        .buttonStyle(PressableStyle(scale: 0.98))
        .glassEffect(.clear.tint(.black.opacity(0.24)).interactive(), in: shape)
        .animation(.easeInOut(duration: 0.25), value: next?.id)
        .accessibilityLabel(String(localized: "File d'attente"))
        .accessibilityValue(next.map { "\($0.title), \($0.artist ?? "")" } ?? String(localized: "Fin de la file", comment: "Carte « À suivre » du lecteur : aucun morceau après celui-ci"))
        .accessibilityAddTraits(open ? .isSelected : [])
    }

    /// « Titre · artiste », l'artiste estompé.
    private func titleLine(_ track: Track) -> AttributedString {
        var title = AttributedString(track.title)
        title.foregroundColor = onPlayer
        guard let artist = track.artist else { return title }
        var rest = AttributedString(" · " + artist)
        rest.foregroundColor = onPlayer.opacity(0.6)
        return title + rest
    }
}

/// Les icônes nues du bas du lecteur : paroles et infos (des panneaux, en accent quand ouverts ;
/// `panels` faux : absentes, l'iPad à l'horizontale a sa barre de panneaux), sortie audio (en
/// accent sur un appareil du réseau) et minuterie (en accent quand elle tourne).
struct PlayerActionsRow: View {
    var panels = true
    var lyricsOpen = false
    var infoOpen = false
    var onLyrics: () -> Void = {}
    var onInfo: () -> Void = {}
    var onOutput: () -> Void
    var onSleep: () -> Void
    @Environment(Player.self) private var player
    @Environment(\.palette) private var rm

    var body: some View {
        let remote = player.output != nil
        HStack(spacing: 0) {
            if panels {
                action(lyricsOpen ? "quote.bubble.fill" : "quote.bubble", active: lyricsOpen,
                       label: String(localized: "Paroles"), action: onLyrics)
                Spacer(minLength: 0)
            }
            // En contour comme les autres ; plein (deux enceintes) sur un appareil du réseau
            action(remote ? outputIcon(true) : "hifispeaker", active: remote, label: String(localized: "Écouter sur…"), action: onOutput)
            Spacer(minLength: 0)
            SleepAction(action: onSleep)
            if panels {
                Spacer(minLength: 0)
                action(infoOpen ? "info.circle.fill" : "info.circle", active: infoOpen,
                       label: String(localized: "Infos", comment: "Panneau du lecteur : la fiche du morceau"), action: onInfo)
            }
        }
        .padding(.horizontal, panels ? 16 : 64)
    }

    private func action(_ icon: String, active: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(active ? rm.accentText : onPlayer.opacity(0.62))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(HaloStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: active)
    }
}

/// La minuterie en icône nue : une lune ; en accent quand elle tourne, avec le temps restant
/// (ou la lune pleine pour « Fin du morceau »).
private struct SleepAction: View {
    var action: () -> Void
    @Environment(Player.self) private var player
    @Environment(\.palette) private var rm

    var body: some View {
        Button(action: action) {
            Group {
                switch player.sleep {
                case nil:
                    Image(systemName: "moon.zzz")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(onPlayer.opacity(0.62))
                case .endOfTrack:
                    Image(systemName: "moon.fill")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(rm.accentText)
                case .at(let endsAt, _):
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(SleepTimes.short(max(0, endsAt.timeIntervalSince(context.date))))
                            .font(.rm(.mono, size: 12, weight: .semibold, relativeTo: .caption))
                            .foregroundStyle(rm.accentText)
                            .monospacedDigit()
                            .fixedSize()
                    }
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(HaloStyle())
        .accessibilityLabel(label)
    }

    private var label: String {
        if case .endOfTrack = player.sleep { return String(localized: "Minuterie : fin du morceau") }
        return String(localized: "Minuterie")
    }
}
