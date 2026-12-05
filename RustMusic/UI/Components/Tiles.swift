import SwiftUI

// MARK: - Genres

/// La tuile de genre validée (accueil, bibliothèque, recherche) : fond sombre teinté, icône duotone
/// du bureau, et trois vraies pochettes du genre en éventail dans le coin, comme des disques posés
/// sur une table. Hauteur fixe (124 pt), largeur de sa case.
struct GenreTile: View {
    var name: String
    var subtitle: String
    var covers: [String]
    var action: () -> Void

    init(_ name: String, subtitle: String, covers: [String], action: @escaping () -> Void) {
        self.name = name
        self.subtitle = subtitle
        self.covers = covers
        self.action = action
    }

    /// Éventail : de gauche à droite, la dernière posée par-dessus (décalage depuis le coin bas droit, angle).
    private static let fan: [(x: CGFloat, y: CGFloat, angle: Double)] = [(-58, 36, -14), (6, 42, 16), (-24, 24, 2)]

    var body: some View {
        let hue = hueOf(name)
        let glow = Color.hsv(hue, 0.7, 0.62)
        let ink = Color.hsv(hue, 0.30, 0.95)
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        Button(action: action) {
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [.hsv(hue, 0.42, 0.24), .hsv(hue, 0.35, 0.09)], startPoint: .top, endPoint: .bottom)
                GeometryReader { geo in
                    let r = geo.size.width * 0.9
                    RadialGradient(colors: [glow.opacity(0.38), .clear], center: .bottomTrailing, startRadius: 0, endRadius: r)
                }
                // L'icône du genre comme sur le bureau : Phosphor duotone, pleine, couleur pastel du
                // genre, inclinée, dans le coin supérieur droit, avec une lueur teintée derrière
                ZStack {
                    GlowIcon(genreIconName(name), color: glow.opacity(0.55), radius: 14)
                    GenreIcon(name).foregroundStyle(Color.hsv(hue, 0.30, 0.96))
                }
                .frame(width: 74, height: 74)
                .rotationEffect(.degrees(-12))
                .offset(x: 12, y: -10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                ZStack(alignment: .bottomTrailing) {
                    ForEach(Array(covers.prefix(3).enumerated()), id: \.offset) { i, path in
                        let f = Self.fan[i]
                        Artwork(path, seed: name, shape: .rounded(9))
                            .frame(width: 80, height: 80)
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.5))
                            .shadow(color: .black.opacity(0.5), radius: 7, y: 3)
                            .rotationEffect(.degrees(f.angle))
                            .offset(x: f.x, y: f.y)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                VStack(alignment: .leading, spacing: 2) {
                    // Un mot seul reste sur une ligne et rétrécit au besoin, sans se couper
                    Text(name)
                        .font(.rm(.text, size: 17, weight: .extraBold, relativeTo: .headline))
                        .tracking(-0.34)
                        .foregroundStyle(.white)
                        .lineLimit(name.trimmingCharacters(in: .whitespaces).contains(" ") ? 2 : 1)
                        .minimumScaleFactor(12.0 / 17)
                    Text(subtitle)
                        .font(.rm(.text, size: 12, weight: .semibold, relativeTo: .footnote))
                        .foregroundStyle(ink.opacity(0.75))
                }
                .padding(.leading, 14)
                .padding(.top, 13)
                .padding(.trailing, 58)
            }
            .frame(height: 124)
            .frame(maxWidth: .infinity)
            .clipShape(shape)
            .overlay(shape.strokeBorder(LinearGradient(colors: [ink.opacity(0.20), ink.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(name), \(subtitle)")
    }
}

/// Les genres en tuiles, deux colonnes sur un téléphone, dans un scaffold (bibliothèque, recherche).
struct GenreGrid: View {
    var genres: [Genre]
    var onOpen: (Genre) -> Void
    @Environment(\.contentWidth) private var width

    init(_ genres: [Genre], onOpen: @escaping (Genre) -> Void) {
        self.genres = genres
        self.onOpen = onOpen
    }

    var body: some View {
        GridRows(genres, columns: gridColumns(2, minCell: 260, width: width), spacing: 12,
                 insets: EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20)) { g in
            GenreTile(g.name, subtitle: String(localized: "\(g.totalAlbums) albums"), covers: g.covers) { onOpen(g) }
        }
    }
}

// MARK: - Playlists

/// La pochette de playlist validée (accueil, bibliothèque) : la pochette (mosaïque ou couleur de la
/// playlist) et le vinyle qui dépasse sur la droite, étiquette à la couleur de la playlist ; le
/// disque sort un peu plus quand on appuie. `sleeve` : côté de la pochette ; la carte fait ~1,45
/// fois cette largeur avec le disque.
struct PlaylistSleeve: View {
    var name: String
    var subtitle: String?
    /// Le nombre de titres, en pastille après le nom.
    var count: Int?
    var color: Color
    var covers: [String]
    var sleeve: CGFloat = 132
    var icon: String = "music.note.list"
    var action: () -> Void

    init(
        _ name: String, subtitle: String?, count: Int? = nil, color: Color, covers: [String], sleeve: CGFloat = 132,
        icon: String = "music.note.list", action: @escaping () -> Void
    ) {
        self.name = name
        self.subtitle = subtitle
        self.count = count
        self.color = color
        self.covers = covers
        self.sleeve = sleeve
        self.icon = icon
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            SleeveBody(name: name, subtitle: subtitle, count: count, color: color, covers: covers, sleeve: sleeve, icon: icon)
        }
        .buttonStyle(SleevePressStyle())
        .accessibilityLabel([name, subtitle, count.map { String(localized: "\($0) titres") }].compactMap { $0 }.joined(separator: ", "))
    }
}

/// Transmet l'appui au contenu : le disque sort de sa pochette.
private struct SleevePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.environment(\.sleevePressed, configuration.isPressed)
    }
}

extension EnvironmentValues {
    @Entry fileprivate var sleevePressed = false
}

private struct SleeveBody: View {
    var name: String
    var subtitle: String?
    var count: Int?
    var color: Color
    var covers: [String]
    var sleeve: CGFloat
    var icon: String
    @Environment(\.sleevePressed) private var pressed
    @Environment(\.palette) private var rm

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        let disc = sleeve - 6
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .leading) {
                ZStack {
                    VinylGrooves()
                    Circle().fill(vinylLabel(color)).frame(width: disc * 0.36, height: disc * 0.36)
                    Circle().fill(vinylHole).frame(width: 5, height: 5)
                }
                .frame(width: disc, height: disc)
                .offset(x: sleeve * (pressed ? 0.53 : 0.41))
                .animation(.spring(duration: 0.3), value: pressed)
                ZStack {
                    if covers.isEmpty {
                        LinearGradient(colors: [color.lerp(.black, 0.15), color.lerp(.black, 0.65)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        Image(systemName: icon)
                            .resizable()
                            .scaledToFit()
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(width: sleeve / 3, height: sleeve / 3)
                    } else {
                        Mosaic(covers, seed: name, shape: .square)
                    }
                    // Reflet de carton glacé
                    LinearGradient(colors: [.white.opacity(0.10), .clear, .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                .frame(width: sleeve, height: sleeve)
                .clipShape(shape)
                .overlay(shape.strokeBorder(.white.opacity(0.08), lineWidth: 1))
                .coverShadow(radius: 14)
            }
            .frame(width: sleeve * 1.45, height: sleeve, alignment: .leading)
            HStack(spacing: 6) {
                Text(name)
                    .rmStyle(.titleSmall)
                    .foregroundStyle(rm.label)
                    .lineLimit(1)
                if let count { CountBadge(count: count) }
            }
            .frame(width: sleeve, alignment: .leading)
            .padding(.top, 10)
            if let subtitle {
                Text(subtitle)
                    .rmStyle(.bodySmall)
                    .foregroundStyle(rm.secondary)
                    .lineLimit(1)
            }
        }
        .frame(width: sleeve * 1.45, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Le nombre de titres en petite pastille grise, discrète, après un nom ou un sous-titre.
struct CountBadge: View {
    var count: Int
    @Environment(\.palette) private var rm

    var body: some View {
        Text(count, format: .number)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(rm.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(rm.label.opacity(0.07), in: .capsule)
            .overlay(Capsule().strokeBorder(rm.label.opacity(0.1), lineWidth: 1))
            .fixedSize()
            .accessibilityHidden(true)
    }
}
