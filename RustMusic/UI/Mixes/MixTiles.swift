import SwiftUI

/// Icône d'un mix sans pochette.
nonisolated func mixIcon(_ kind: String) -> String {
    switch kind {
    case "oublies": "clock.arrow.circlepath"
    case "hires": "waveform"
    case "hasard": "shuffle"
    case "perso": "sparkles"
    default: "opticaldisc"
    }
}

/// Ce qu'on dit d'un tirage sous sa tuile : pochettes, artistes principaux, compte et durée.
nonisolated struct MixPreview: Hashable, Sendable {
    var covers: [String]
    var artists: String
    var meta: String
}

nonisolated func mixPreview(_ tracks: [Track]) -> MixPreview {
    let covers = Array(tracks.compactMap(\.thumbnailPath).uniqued().prefix(4))
    var counts: [String: Int] = [:]
    for t in tracks {
        guard let a = t.artist, !a.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
        counts[a, default: 0] += 1
    }
    // Le plus présent d'abord, puis par ordre alphabétique
    let head = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
    let names = head.prefix(3).map(\.key).joined(separator: ", ")
    let artists = head.count > 3 ? String(localized: "\(names) et d'autres", comment: "Les trois artistes principaux d'un mix (%@, séparés par des virgules), puis d'autres") : names
    let meta = "\(String(localized: "\(tracks.count) titres")) · \(formatLongDuration(tracks.reduce(0) { $0 + ($1.duration ?? 0) }))"
    return MixPreview(covers: covers, artists: artists, meta: meta)
}

/// Le tirage d'un mix et ce qu'on en dit sous sa tuile : calculé une fois à son arrivée, pas à
/// chaque `body` de chaque tuile.
nonisolated struct MixDraw: Sendable {
    var tracks: [Track]
    /// nil : un tirage vide (« Pas assez de titres »).
    var preview: MixPreview?

    init(_ tracks: [Track]) {
        self.tracks = tracks
        preview = tracks.isEmpty ? nil : mixPreview(tracks)
    }
}

/// Couleur des textes posés sur un mix (étiquette, « ANNÉES »).
private func mixInk(_ hue: Double) -> Color { .hsv(hue, 0.32, 0.98) }

/// Voile du bas d'une tuile : la teinte du mix monte depuis le bas (comme le bureau).
private func mixVeil(_ hue: Double) -> LinearGradient {
    let tint = Color.hsv(hue, 0.6, 0.17)
    return LinearGradient(stops: [
        .init(color: tint.opacity(0), location: 0),
        .init(color: tint.opacity(0), location: 0.30),
        .init(color: tint.opacity(0.72), location: 0.66),
        .init(color: tint.opacity(0.96), location: 1),
    ], startPoint: .top, endPoint: .bottom)
}

/// Le liseré clair des cartes de mix, plus marqué en haut.
private let mixRim = LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom)

/// Le style des surtitres de tuile (« GENRE », « VOTRE MIX »).
private let mixEyebrow = Font.rm(.text, size: 10.5, weight: .bold, relativeTo: .caption2)

/// L'image d'un mix : mosaïque du tirage, sinon des pochettes prévues, sinon sa couleur et son icône.
private struct MixArt: View {
    var mix: Mix
    var covers: [String]
    var iconSize: CGFloat = 52

    var body: some View {
        if !covers.isEmpty {
            Mosaic(covers, seed: mix.title, shape: .square)
        } else {
            ZStack {
                LinearGradient(colors: [.hsv(mix.hue, 0.45, 0.34), .hsv(mix.hue, 0.55, 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: mixIcon(mix.kind))
                    .font(.system(size: iconSize * 0.8, weight: .regular))
                    .foregroundStyle(mixInk(mix.hue).opacity(0.5))
            }
        }
    }
}

/// Le disque vert « Lire le mix ».
private struct PlayDisc: View {
    var size: CGFloat
    var action: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        Button(action: action) {
            Image(systemName: "play.fill")
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(rm.onAccent)
                .frame(width: size, height: size)
                .background(rm.accent, in: .circle)
                .shadow(color: .black.opacity(0.45), radius: 6, y: 3)
                .contentShape(.circle)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Lire le mix")
    }
}

/// Le petit disque « … » des actions du mix.
private struct MoreDisc: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(.black.opacity(0.45), in: .circle)
                .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 1))
                // Une zone de toucher plus large que le disque
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Actions du mix")
    }
}

// MARK: - Carte de l'accueil

/// Carte de mix, comme sur le bureau : mosaïque des pochettes du tirage, voile sombre teinté de la
/// couleur du mix, étiquette et titre en bas, bouton de lecture vert. `width` nil : la largeur de
/// sa case.
struct MixCard: View {
    var mix: Mix
    var width: CGFloat? = 164
    var onPlay: () -> Void
    var onOpen: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        let ink = Color.hsv(mix.hue, 0.35, 0.97)
        let tint = Color.hsv(mix.hue, 0.6, 0.22)
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topTrailing) {
                Button(action: onOpen) {
                    ZStack(alignment: .bottomLeading) {
                        Color.clear
                        if mix.covers.isEmpty {
                            ZStack {
                                LinearGradient(colors: [.hsv(mix.hue, 0.45, 0.34), .hsv(mix.hue, 0.55, 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                Image(systemName: mixIcon(mix.kind))
                                    .font(.system(size: 44))
                                    .foregroundStyle(ink.opacity(0.5))
                            }
                        } else {
                            Mosaic(mix.covers, seed: mix.title, shape: .square)
                        }
                        // Voile : la couleur du mix en haut, presque noir en bas pour le titre
                        LinearGradient(stops: [
                            .init(color: tint.opacity(0.10), location: 0),
                            .init(color: tint.opacity(0.30), location: 0.40),
                            .init(color: Color(hex: 0x060807, alpha: 0.95), location: 1),
                        ], startPoint: .top, endPoint: .bottom)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(mix.tag)
                                .font(.rm(.mono, size: 10.5, weight: .semibold, relativeTo: .caption2))
                                .tracking(0.84)
                                .foregroundStyle(ink)
                                .lineLimit(1)
                            Text(mix.title)
                                .font(.rm(.text, size: 23, weight: .extraBold, relativeTo: .title3))
                                .tracking(-0.69)
                                .foregroundStyle(.white)
                                .lineLimit(mix.title.trimmingCharacters(in: .whitespaces).contains(" ") ? 2 : 1)
                                .minimumScaleFactor(14.0 / 23)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(.leading, 14)
                        .padding(.trailing, 12)
                        .padding(.bottom, 13)
                    }
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(mixRim, lineWidth: 1))
                    .contentShape(shape)
                }
                .buttonStyle(PressableStyle(scale: 0.97))
                .accessibilityLabel(Text(verbatim: "\(mix.title), \(mix.subtitle)"))
                PlayDisc(size: 38, action: onPlay).padding(10)
            }
            Text(mix.subtitle)
                .rmStyle(.bodySmall)
                .foregroundStyle(rm.secondary)
                .lineLimit(2)
                .padding(.top, 8)
                .padding(.leading, 2)
        }
        .frame(width: width)
    }
}

// MARK: - Tuiles de l'onglet Mix

/// Tuile de l'onglet Mix : mosaïque du tirage, voile teinté, étiquette et titre, lecture ; dessous,
/// artistes et durée. `draw` nil : le tirage est en cours.
struct MixTile: View {
    var mix: Mix
    var draw: MixDraw?
    var onPlay: () -> Void
    var onMenu: () -> Void
    var onOpen: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        let preview = draw?.preview
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let ink = mixInk(mix.hue)
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                Button(action: onOpen) {
                    ZStack(alignment: .bottomLeading) {
                        Color.clear
                        MixArt(mix: mix, covers: preview?.covers ?? mix.covers)
                        mixVeil(mix.hue)
                        label(ink: ink)
                    }
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(mixRim, lineWidth: 1))
                    .contentShape(shape)
                    .shadow(color: .black.opacity(0.35), radius: 9, y: 5)
                }
                .buttonStyle(PressableStyle(scale: 0.97))
                .accessibilityLabel(Text(verbatim: "\(mix.title), \(mix.subtitle)"))
                MoreDisc(action: onMenu)
                    .padding(2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                PlayDisc(size: 40, action: onPlay)
                    .padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
            .aspectRatio(1, contentMode: .fit)
            Group {
                if let preview {
                    Text(preview.artists)
                        .rmStyle(.bodySmall)
                        .foregroundStyle(rm.soft)
                        .lineLimit(2)
                    Text(preview.meta)
                        .font(.rm(.text, size: 12, relativeTo: .footnote))
                        .foregroundStyle(rm.secondary)
                        .lineLimit(1)
                        .padding(.top, 2)
                } else {
                    (draw == nil ? Text("Tirage en cours…") : Text("Pas assez de titres"))
                        .rmStyle(.bodySmall)
                        .foregroundStyle(rm.secondary)
                }
            }
            .padding(.horizontal, 2)
            .padding(.top, 9)
        }
    }

    @ViewBuilder private func label(ink: Color) -> some View {
        if let decade = mix.decade {
            let short = (1910...1999).contains(decade)
            VStack(alignment: .leading, spacing: 0) {
                Text("ANNÉES", comment: "Surtitre en capitales d'un mix de décennie, au-dessus du nombre (« 70 », « 2010 »)")
                    .font(mixEyebrow)
                    .tracking(1.26)
                    .foregroundStyle(ink)
                    .lineLimit(1)
                Text(String(format: "%02d", short ? decade % 100 : decade))
                    .font(.rm(.text, size: short ? 44 : 34, weight: .extraBold, relativeTo: .largeTitle))
                    .tracking(-0.04 * (short ? 44 : 34))
                    .foregroundStyle(.white)
            }
            .padding(.leading, 14)
            .padding(.bottom, 10)
        } else {
            // Le mot le plus long doit tenir sur une ligne : jamais « Alternativ / e Rock »
            let longest = max(1, mix.title.split(separator: " ").map(\.count).max() ?? 1)
            let size = min(max(120 / (Double(longest) * 0.66), 12), 21)
            VStack(alignment: .leading, spacing: 3) {
                Text(mix.tag)
                    .font(mixEyebrow)
                    .tracking(1.26)
                    .foregroundStyle(ink)
                    .lineLimit(1)
                Text(mix.title)
                    .font(.rm(.text, size: size, weight: .extraBold, relativeTo: .title3))
                    .tracking(-0.03 * size)
                    .foregroundStyle(.white)
                    .lineLimit(mix.title.trimmingCharacters(in: .whitespaces).contains(" ") ? 2 : 1)
                    .minimumScaleFactor(12 / size)
                    .multilineTextAlignment(.leading)
            }
            .padding(.leading, 14)
            .padding(.trailing, 60)
            .padding(.bottom, 13)
        }
    }
}

/// Mix en bandeau (« Au hasard ») : petite mosaïque, texte, lecture.
struct MixBanner: View {
    var mix: Mix
    var draw: MixDraw?
    var onPlay: () -> Void
    var onMenu: () -> Void
    var onOpen: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        let preview = draw?.preview
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        HStack(spacing: 0) {
            Button(action: onOpen) {
                HStack(spacing: 14) {
                    MixArt(mix: mix, covers: preview?.covers ?? mix.covers, iconSize: 30)
                        .frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(mix.tag)
                            .font(mixEyebrow)
                            .tracking(1.26)
                            .foregroundStyle(mixInk(mix.hue))
                            .lineLimit(1)
                        Text(mix.title)
                            .font(.rm(.text, size: 19, weight: .extraBold, relativeTo: .title3))
                            .tracking(-0.57)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(preview.map { "\(mix.subtitle) · \($0.meta)" } ?? mix.subtitle)
                            .rmStyle(.bodySmall)
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle(scale: 0.98))
            .accessibilityLabel(Text(verbatim: "\(mix.title), \(mix.subtitle)"))
            MoreDisc(action: onMenu)
            PlayDisc(size: 44, action: onPlay)
                .padding(.leading, 2)
        }
        .padding(12)
        .background(
            LinearGradient(colors: [.hsv(mix.hue, 0.55, 0.24).opacity(0.85), .hsv(mix.hue, 0.5, 0.12).opacity(0.6)], startPoint: .leading, endPoint: .trailing),
            in: shape
        )
        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.18), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
        .clipShape(shape)
        .environment(\.colorScheme, .dark)
    }
}
