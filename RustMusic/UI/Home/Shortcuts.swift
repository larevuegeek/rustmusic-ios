import SwiftUI

/// Ce qu'ouvre un raccourci.
nonisolated enum ShortcutTarget: Hashable, Sendable {
    case liked
    case album(library: Int64, id: String)
    case artist(library: Int64, id: String)
    case playlist(Int64)
    /// La `index`-ième écoute récente (lue avec la suite des écoutes).
    case recent(Int)
}

/// Un raccourci de la grille du haut.
nonisolated struct Shortcut: Hashable, Sendable, Identifiable {
    /// Identifiant stable, pour pouvoir le masquer.
    var key: String
    var title: String
    var subtitle: String
    var cover: String?
    var covers: [String]?
    var liked = false
    /// Couleur de l'étiquette du vinyle quand il n'y a pas de pochette (« #rrggbb »).
    var color: String?
    /// Un titre écouté récemment : son chemin, pour le disque qui tourne quand il joue.
    var path: String?
    /// Une playlist : son nombre de titres, en pastille après le sous-titre.
    var count: Int?
    var target: ShortcutTarget
    var id: String { key }
}

/// La clé d'un raccourci masqué dans la session : propre au profil.
nonisolated func hiddenShortcutKey(profil: Int64, key: String) -> String { "\(profil)|\(key)" }

/// Les raccourcis de l'accueil : les titres aimés, les épinglés, les playlists épinglées puis les
/// écoutes récentes (sauf la première, déjà en reprise) ; sans les masqués du profil, six au plus.
nonisolated func homeShortcuts(_ data: HomeData, profil: Int64, hidden: Set<String>) -> [Shortcut] {
    var list = [Shortcut(key: "liked", title: String(localized: "Titres aimés"), subtitle: String(localized: "Vos favoris"), liked: true, target: .liked)]
    for p in data.pins {
        let album = p.kind == "album"
        list.append(Shortcut(
            key: "pin:\(p.kind):\(p.id)", title: p.title, subtitle: p.subtitle ?? (album ? String(localized: "Album") : String(localized: "Artiste")), cover: p.cover,
            target: album ? .album(library: data.libraryId, id: p.id) : .artist(library: data.libraryId, id: p.id)
        ))
    }
    // Seules les playlists épinglées à l'accueil y ont un raccourci
    for p in data.playlists where p.pinned {
        let covers = playlistCovers(p, in: data.covers)
        list.append(Shortcut(
            key: "playlist:\(p.id)", title: p.name, subtitle: String(localized: "Playlist"),
            cover: p.cover, covers: covers.isEmpty ? nil : covers, color: p.color, count: Int(p.trackCount), target: .playlist(p.id)
        ))
    }
    for (i, r) in data.recent.enumerated().dropFirst() {
        list.append(Shortcut(
            key: "recent:\(r.path)", title: r.title ?? r.path.components(separatedBy: "/").last ?? r.path,
            subtitle: r.artist ?? r.album ?? String(localized: "Écouté récemment"), cover: data.recentCovers[r.path],
            path: r.path, target: .recent(i)
        ))
    }
    var seen = Set<String>()
    return Array(
        list.filter { seen.insert($0.key).inserted && !hidden.contains(hiddenShortcutKey(profil: profil, key: $0.key)) }
            .prefix(6)
    )
}

/// Grille de 6 raccourcis sur deux colonnes : tuiles unies, pochette posée devant son vinyle,
/// titre et sous-titre.
/// Mode édition comme sur l'écran d'accueil de l'iPhone (appui long, puis « Modifier les
/// raccourcis ») : les tuiles tremblent et une pastille « − » au coin supérieur droit masque la tuile.
struct ShortcutGrid: View {
    var items: [Shortcut]
    @Binding var editing: Bool
    var hiddenCount: Int
    /// Nombre de colonnes imposé ; sinon selon la largeur.
    var columns: Int?
    var onOpen: (Shortcut) -> Void
    var onHide: (Shortcut) -> Void
    var onRestore: () -> Void

    @Environment(\.palette) private var rm
    @Environment(\.contentWidth) private var width

    var body: some View {
        // Chaque case garde 7 pt en haut et à droite pour la pastille « − »
        VStack(alignment: .leading, spacing: 0) {
            if editing {
                HStack(spacing: 6) {
                    Text("Touchez − pour masquer")
                        .rmStyle(.bodySmall)
                        .foregroundStyle(rm.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if hiddenCount > 0 {
                        TextAction(String(localized: "Réafficher (\(hiddenCount))", comment: "Réafficher les raccourcis masqués ; %lld : leur nombre"), cornerRadius: 20, padding: EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10), action: onRestore)
                    }
                    Button {
                        withAnimation(.snappy) { editing = false }
                    } label: {
                        Text("OK")
                            .rmStyle(.labelLarge)
                            .foregroundStyle(rm.onAccent)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 6)
                            .background(rm.accent, in: .capsule)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("Terminer")
                }
                .padding(.trailing, 7)
                .padding(.bottom, 5)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            let cols = columns ?? gridColumns(2, minCell: 320, width: width)
            let rows = stride(from: 0, to: items.count, by: cols).map { Array(items.indices[$0..<min($0 + cols, items.count)]) }
            VStack(spacing: 3) {
                ForEach(rows, id: \.self) { row in
                    GridRowView(row, columns: cols, spacing: 3) { i in
                        ShortcutTile(shortcut: items[i], index: i, editing: $editing, onOpen: onOpen, onHide: onHide)
                    }
                }
            }
        }
        .padding(.trailing, 13)
        .padding(.bottom, 4)
        .sensoryFeedback(.impact(weight: .medium), trigger: editing) { _, now in now }
        .sensoryFeedback(.selection, trigger: hiddenCount)
    }
}

private struct ShortcutTile: View {
    var shortcut: Shortcut
    var index: Int
    @Binding var editing: Bool
    var onOpen: (Shortcut) -> Void
    var onHide: (Shortcut) -> Void

    @Environment(Player.self) private var player
    @Environment(\.palette) private var rm

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        ZStack(alignment: .topTrailing) {
            Button {
                if editing { withAnimation(.snappy) { editing = false } } else { onOpen(shortcut) }
            } label: {
                let current = shortcut.path != nil && player.currentPath == shortcut.path
                HStack(spacing: 0) {
                    ShortcutArt(shortcut: shortcut, current: current, playing: current && player.isPlaying)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(shortcut.title)
                            .font(.rm(.text, size: 13.5, weight: .bold, relativeTo: .subheadline))
                            .foregroundStyle(rm.label)
                            .lineLimit(2)
                        HStack(spacing: 5) {
                            Text(shortcut.subtitle)
                                .font(.rm(.text, size: 12, weight: .medium, relativeTo: .footnote))
                                .foregroundStyle(rm.secondary)
                                .lineLimit(1)
                            if let count = shortcut.count { CountBadge(count: count) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 8)
                }
                .padding(.leading, 8)
                .padding(.trailing, 10)
                .frame(minHeight: 64)
                // La carte « En cours » du bureau : fond uni à peine éclairci, liseré fin
                .background(rm.isDark ? Color.white.opacity(0.045) : Color.white, in: shape)
                .overlay(shape.strokeBorder(rm.isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.05), lineWidth: 1))
                .contentShape(.contextMenuPreview, shape)
                .contentShape(shape)
            }
            .buttonStyle(PressableStyle(scale: 0.97))
            .contextMenu {
                if !editing {
                    Button("Modifier les raccourcis", systemImage: "square.grid.2x2") {
                        withAnimation(.snappy) { editing = true }
                    }
                    Button("Masquer", systemImage: "eye.slash", role: .destructive) { onHide(shortcut) }
                }
            }
            .accessibilityLabel(Text(verbatim: [shortcut.title, shortcut.subtitle, shortcut.count.map { String(localized: "\($0) titres") }].compactMap { $0 }.joined(separator: ", ")))
            .accessibilityAction(named: "Modifier les raccourcis") { withAnimation(.snappy) { editing = true } }
            .padding(.top, 7)
            .padding(.trailing, 7)

            // Pastille « − », à cheval sur le coin supérieur droit
            if editing {
                HideBadge(label: String(localized: "Masquer \(shortcut.title)", comment: "VoiceOver : masquer le raccourci %@ de l'accueil")) { onHide(shortcut) }
                    .transition(.scale(scale: 0.2).combined(with: .opacity))
            }
        }
        .modifier(Wobble(active: editing, index: index))
        .animation(.spring(response: 0.3, dampingFraction: 0.55), value: editing)
    }
}

/// Le tremblement du mode édition : chaque tuile a son propre rythme, pour qu'il paraisse naturel.
/// Au repos, aucune animation ne tourne.
private struct Wobble: ViewModifier {
    var active: Bool
    var index: Int

    func body(content: Content) -> some View {
        if active {
            TimelineView(.animation) { timeline in
                let period = 0.125 + Double(index % 3) * 0.012
                let t = timeline.date.timeIntervalSinceReferenceDate - Double(index) * 0.047
                // Aller-retour linéaire de −1,1° à 1,1° en `period` secondes
                let phase = (t / period).truncatingRemainder(dividingBy: 2)
                let angle = phase < 1 ? -1.1 + 2.2 * phase : 1.1 - 2.2 * (phase - 1)
                content.rotationEffect(.degrees(angle))
            }
        } else {
            content
        }
    }
}

/// La pochette posée devant son vinyle, qui dépasse à droite (l'étiquette reprend la pochette) ;
/// pour le titre en cours, le disque sort davantage et tourne pendant la lecture. Cœur sur
/// l'accent pour les titres aimés ; sans pochette, une pochette et une étiquette à la couleur.
private struct ShortcutArt: View {
    var shortcut: Shortcut
    var current: Bool
    var playing: Bool
    @Environment(\.palette) private var rm

    private var tint: Color {
        shortcut.liked ? rm.accent : Color(hexString: shortcut.color) ?? .hsv(hueOf(shortcut.title), 0.55, 0.62)
    }

    var body: some View {
        let art = RoundedRectangle(cornerRadius: 6, style: .continuous)
        ZStack(alignment: .leading) {
            SpinningDisc(spinning: playing, secondsPerTurn: 4) {
                VinylDisc(size: 44, labelFraction: 0.38, hole: 3) { label }
            }
            .offset(x: current ? 28 : 19)
            .animation(.spring(response: 0.9, dampingFraction: 0.8), value: current)
            .accessibilityHidden(true)
            sleeve
                .frame(width: 48, height: 48)
                .clipShape(art)
                .overlay(art.strokeBorder(.white.opacity(0.06), lineWidth: 1))
                .coverShadow(radius: 6)
        }
        .frame(width: 64, alignment: .leading)
    }

    @ViewBuilder private var sleeve: some View {
        if shortcut.liked {
            ZStack {
                LinearGradient(colors: [rm.accent.lerp(.white, 0.15), rm.accent.lerp(.black, 0.45)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: Glyphs.liked)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
            }
        } else if let covers = shortcut.covers {
            Mosaic(covers, seed: shortcut.title, shape: .square)
        } else if let cover = shortcut.cover {
            Artwork(cover, seed: shortcut.title, shape: .square)
        } else {
            ZStack {
                Rectangle().fill(vinylLabel(tint, darken: 0.5))
                Image(systemName: "music.note")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
    }

    @ViewBuilder private var label: some View {
        if let cover = shortcut.covers?.first ?? shortcut.cover, !shortcut.liked {
            Artwork(cover, seed: shortcut.title, shape: .square)
        } else {
            VinylColorLabel(color: tint)
        }
    }
}

/// La pastille « − » du mode édition ; sa zone de toucher (34 pt) déborde vers la tuile.
private struct HideBadge: View {
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Capsule()
                .fill(.white)
                .frame(width: 10, height: 2)
                .frame(width: 24, height: 24)
                .background(Color(hex: 0x3A3F3C), in: .circle)
                .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))
                .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                .frame(width: 34, height: 34, alignment: .topTrailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .accessibilityLabel(label)
    }
}
