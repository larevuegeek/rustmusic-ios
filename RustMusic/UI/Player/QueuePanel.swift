import SwiftUI

/// Un morceau à suivre tel qu'affiché : l'élément du lecteur (avec son index) et sa clé stable.
private struct QueueRow: Identifiable {
    var entry: QueueEntry
    /// Clé stable par morceau (un même titre peut revenir : voir `occurrenceKeys`).
    var id: String
}

private func queueRows(_ list: [QueueEntry]) -> [QueueRow] {
    zip(list, occurrenceKeys(list.map(\.track.id))).map { QueueRow(entry: $0, id: $1) }
}

/// La file : « Ensuite », le prochain morceau en vedette (grande carte aux couleurs de sa pochette,
/// heure de début), les suivants numérotés. Tous se déplacent d'un appui long (poignée à droite ;
/// le premier venu en tête passe en vedette) et se retirent d'un balayage vers la gauche.
/// L'horloge à côté d'« Ensuite » bascule sur l'historique : les morceaux déjà écoutés de cette
/// file (un tap y revient), puis l'historique d'écoute du serveur. Le morceau en cours n'y est
/// pas : l'en-tête du panneau (ou la colonne du lecteur sur tablette) le montre déjà.
struct QueuePanel: View {
    @Environment(Player.self) private var player
    @Environment(Repository.self) private var repository
    @Environment(\.palette) private var rm
    /// L'ordre réarrangé juste après un déplacement ou un retrait, en attendant que le lecteur
    /// publie la nouvelle file ; nil : celui du lecteur.
    @State private var pending: [QueueRow]?
    /// Compte les déplacements et retraits : le retour haptique suit ce compteur (pas toute la file).
    @State private var edits = 0
    /// L'historique est affiché à la place de la file.
    @State private var showHistory = false
    /// Historique du serveur (tous appareils), chargé à la première ouverture de l'historique.
    @State private var history: [Track]?

    var body: some View {
        List {
            if showHistory { historySections } else { queueSection }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .environment(\.defaultMinListRowHeight, 0)
        .contentMargins(.top, 10, for: .scrollContent)
        .contentMargins(.bottom, 24, for: .scrollContent)
        .fadeEdges(top: 18, bottom: 28)
        .padding(.top, 6)
        // Les lignes ont 6 pt de marge pour le voile du toucher : les pochettes s'alignent ainsi
        // sur celle de l'en-tête
        .padding(.horizontal, -6)
        .sensoryFeedback(.impact(weight: .light), trigger: edits)
        .sensoryFeedback(.selection, trigger: showHistory)
        .animation(.easeInOut(duration: 0.2), value: showHistory)
        // La file du lecteur a changé (déplacement appliqué, morceau fini) : on la suit à nouveau
        .onChange(of: player.upNext) { pending = nil }
        .onChange(of: player.output?.id) { pending = nil }
        .task(id: showHistory) { if showHistory { await loadHistory() } }
    }

    /// L'horloge des titres de section : bascule entre la file et l'historique (en accent ouvert).
    private var historyButton: some View {
        Button { showHistory.toggle() } label: {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(showHistory ? rm.accentText : onPlayer.opacity(0.7))
                .frame(width: 34, height: 34)
                .background(showHistory ? rm.accent.opacity(0.18) : onPlayer.opacity(0.08), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .accessibilityLabel(String(localized: "Historique d'écoute"))
        .accessibilityAddTraits(showHistory ? .isSelected : [])
    }

    // MARK: File

    @ViewBuilder
    private var queueSection: some View {
        let upNext = player.upNext
        let order = pending ?? queueRows(upNext)
        let remaining = upNext.reduce(0) { $0 + ($1.track.duration ?? 0) }
        // Sur un appareil du réseau, la file ne se réordonne pas et rien ne s'en retire
        let editable = player.output == nil

        QueueSectionHead(
            title: String(localized: "Ensuite", comment: "File d'attente : le morceau qui suit, puis les autres"),
            detail: upNext.isEmpty ? nil : String(localized: "\(upNext.count) titres") + " · " + formatLongDuration(remaining)
        ) { historyButton }
        .queueListRow()
        if upNext.isEmpty {
            Text("Rien après ce morceau.")
                .font(.rm(.text, size: 14))
                .foregroundStyle(onPlayer.opacity(0.5))
                .padding(.vertical, 8)
                .padding(.horizontal, 6)
                .queueListRow()
        }

        // Une seule liste, pour que tout se déplace : sa première ligne est la vedette
        ForEach(Array(order.enumerated()), id: \.element.id) { i, row in
            Group {
                if i == 0 {
                    Button { player.skip(to: row.entry.index) } label: {
                        FeaturedNext(track: row.entry.track, handle: editable)
                    }
                    .buttonStyle(PressableStyle(scale: 0.98))
                    .padding(.horizontal, 6)
                    .padding(.bottom, order.count > 1 ? 10 : 0)
                    .queueListRow()
                } else {
                    Button { player.skip(to: row.entry.index) } label: {
                        QueueTrackLine(track: row.entry.track, number: i + 1) {
                            if editable { DragHandle() }
                        }
                    }
                    .buttonStyle(QueueRowStyle())
                    .queueListRow(separator: true)
                }
            }
            .accessibilityHint(editable ? Text("Maintenez pour déplacer · glissez à gauche pour retirer") : Text(""))
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                // Rôle destructif (la ligne s'efface d'elle-même) seulement si le retrait est possible
                Button(role: editable ? .destructive : nil) { remove(row, from: order) } label: {
                    Label("Retirer", systemImage: "trash")
                }
                .tint(rm.danger)
            }
        }
        .onMove { source, destination in move(source, destination, in: order) }
        .moveDisabled(!editable)
    }

    // MARK: Historique

    /// Les morceaux déjà écoutés de cette file (le plus récent d'abord ; un tap y revient), puis
    /// l'historique d'écoute du serveur (un tap le joue tout de suite).
    @ViewBuilder
    private var historySections: some View {
        let played = player.played
        if !played.isEmpty {
            QueueSectionHead(title: String(localized: "Déjà écoutés"), detail: String(localized: "\(played.count) titres")) { historyButton }
                .queueListRow()
            ForEach(played.reversed()) { e in
                Button { player.skip(to: e.index) } label: {
                    // Estompé : déjà écouté
                    QueueTrackLine(track: e.track).opacity(0.55)
                }
                .buttonStyle(QueueRowStyle())
                .queueListRow(separator: true)
            }
        }
        QueueSectionHead(title: String(localized: "Historique d'écoute")) {
            if played.isEmpty { historyButton }
        }
        .padding(.top, played.isEmpty ? 0 : 18)
        .queueListRow()
        historyRows
    }

    private func move(_ source: IndexSet, _ destination: Int, in order: [QueueRow]) {
        guard player.output == nil, let from = source.first else { return }
        var next = order
        next.move(fromOffsets: source, toOffset: destination)
        guard let to = next.firstIndex(where: { $0.id == order[from].id }), to != from else { return }
        pending = next
        edits += 1
        // Le lecteur déplace l'élément à la place de celui qu'il remplace (indices dans sa file)
        player.move(from: order[from].entry.index, to: order[to].entry.index)
    }

    private func remove(_ row: QueueRow, from order: [QueueRow]) {
        // Sur un appareil du réseau, le lecteur refuse (et le dit) : la ligne reste, comme sur
        // Android, au lieu de disparaître sans que la file ait changé
        if player.output == nil {
            pending = order.filter { $0.id != row.id }
            edits += 1
        }
        player.remove(at: row.entry.index)
    }

    private func loadHistory() async {
        do {
            var seen = Set<String>()
            let recent = try await repository.recent().filter { seen.insert($0.path).inserted }
            let byPath = Dictionary(try await repository.tracksByPaths(recent.map(\.path)).map { ($0.path, $0) }) { a, _ in a }
            history = recent.compactMap { byPath[$0.path] }
        } catch {
            if error.isCancellation { return }
            if history == nil { history = [] }
        }
    }

    @ViewBuilder
    private var historyRows: some View {
        if let list = history {
            if list.isEmpty {
                Text("Aucun morceau écouté pour l'instant.")
                    .font(.rm(.text, size: 13))
                    .foregroundStyle(onPlayer.opacity(0.5))
                    .padding(4)
                    .queueListRow()
            } else {
                ForEach(list, id: \.path) { track in
                    // Un tap le joue tout de suite, inséré juste après le morceau en cours
                    Button { player.playNow(track) } label: {
                        QueueTrackLine(track: track).opacity(0.55)
                    }
                    .buttonStyle(QueueRowStyle())
                    .queueListRow(separator: true)
                }
            }
        } else {
            ProgressView()
                .tint(onPlayer)
                .frame(maxWidth: .infinity)
                .padding(16)
                .queueListRow()
        }
    }
}

extension View {
    /// Une ligne de la liste de la file, sans fond ; `separator` : un filet fin dessous, aligné
    /// sur le titre (les morceaux), sinon aucun (titres de section).
    fileprivate func queueListRow(separator: Bool = false) -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden, edges: .top)
            .listRowSeparator(separator ? .visible : .hidden, edges: .bottom)
            .listRowSeparatorTint(onPlayer.opacity(0.09))
            .listRowInsets(EdgeInsets())
    }
}

/// Une ligne de morceau touchable : un voile arrondi sous le doigt, rien au repos.
private struct QueueRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
            .background(onPlayer.opacity(configuration.isPressed ? 0.08 : 0), in: .rect(cornerRadius: 12, style: .continuous))
            .contentShape(.rect)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// Titre de section du panneau : surtitre espacé en accent, le détail (« 5 titres · 9 min »)
/// discret à droite, puis `trailing` (l'horloge de l'historique).
private struct QueueSectionHead<Trailing: View>: View {
    var title: String
    var detail: String? = nil
    @ViewBuilder var trailing: Trailing
    @Environment(\.palette) private var rm

    var body: some View {
        HStack(spacing: 10) {
            Text(title.uppercased())
                .font(.rm(.text, size: 11, weight: .bold, relativeTo: .caption))
                .tracking(1.4)
                .foregroundStyle(rm.accentText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail)
                    .font(.rm(.text, size: 12, relativeTo: .caption))
                    .foregroundStyle(onPlayer.opacity(0.5))
            }
            trailing
        }
        .frame(minHeight: 34)
        .padding(.horizontal, 6)
        .padding(.top, 4)
        .padding(.bottom, 6)
    }
}

/// Numéro (s'il y en a un), pochette, titre et artiste, puis le format (« FLAC », « 24/96 ») et
/// la durée : le contenu commun aux lignes du panneau.
private struct QueueTrackLine<Trailing: View>: View {
    var track: Track
    var number: Int? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            if let number {
                Text("\(number)")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(onPlayer.opacity(0.35))
                    .frame(minWidth: 18)
            }
            Artwork(track.thumbnailPath, seed: track.album ?? track.title, shape: .rounded(7))
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(track.title)
                    .font(.rm(.text, size: 15, weight: .semibold, relativeTo: .subheadline))
                    .foregroundStyle(onPlayer)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(track.artist ?? "")
                        .font(.rm(.text, size: 13, relativeTo: .footnote))
                        .foregroundStyle(onPlayer.opacity(0.55))
                        .lineLimit(1)
                    QueueFormat(track: track)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let d = track.duration {
                Text(formatTime(d))
                    .font(.rm(.mono, size: 12, relativeTo: .caption))
                    .monospacedDigit()
                    .foregroundStyle(onPlayer.opacity(0.5))
            }
            trailing
        }
    }
}

extension QueueTrackLine where Trailing == EmptyView {
    init(track: Track, number: Int? = nil) {
        self.init(track: track, number: number) { EmptyView() }
    }
}

/// Le format du morceau, en petit et sans fond (« WAV », « FLAC », « MP3 320 ») ; l'or seulement
/// pour le Hi-Res (« 24/96 »).
private struct QueueFormat: View {
    var track: Track
    @Environment(\.palette) private var rm

    var body: some View {
        if let text = track.formatTagText {
            Text(text)
                .font(.rm(.mono, size: 10, weight: .medium, relativeTo: .caption2))
                .tracking(0.4)
                .foregroundStyle(track.quality?.hiRes == true ? rm.gold.opacity(0.8) : onPlayer.opacity(0.4))
                .lineLimit(1)
                .fixedSize()
        }
    }
}

/// La poignée d'une ligne déplaçable (l'appui long déplace la ligne entière).
private struct DragHandle: View {
    var body: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(onPlayer.opacity(0.35))
            .frame(width: 28, height: 40)
            .accessibilityHidden(true)
    }
}

/// Le prochain morceau, en vedette : grande pochette, titre, « artiste · durée », format et heure
/// de début, sur une carte aux couleurs de sa pochette.
private struct FeaturedNext: View {
    var track: Track
    var handle: Bool
    @State private var colors: CoverColors
    @Environment(\.palette) private var rm

    init(track: Track, handle: Bool) {
        self.track = track
        self.handle = handle
        _colors = State(initialValue: knownArtColors(track.thumbnailPath, seed: track.album ?? track.title))
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        HStack(spacing: 14) {
            Artwork(track.thumbnailPath, seed: track.album ?? track.title, shape: .rounded(12))
                .frame(width: 72, height: 72)
                .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(.rm(.text, size: 18, weight: .bold, relativeTo: .headline))
                    .foregroundStyle(onPlayer)
                    .lineLimit(1)
                Text([track.artist, track.duration.map { formatTime($0) }].compactMap { $0 }.joined(separator: " · "))
                    .font(.rm(.text, size: 13, relativeTo: .footnote))
                    .foregroundStyle(onPlayer.opacity(0.65))
                    .lineLimit(1)
                HStack(spacing: 8) {
                    StartsAt()
                    QueueFormat(track: track)
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if handle { DragHandle() }
        }
        .padding(12)
        .background(
            // La couleur profonde de la pochette d'abord, la vive en fondu vers la droite
            LinearGradient(colors: [colors.bottom.opacity(0.95), colors.top.opacity(0.45)], startPoint: .leading, endPoint: .trailing),
            in: shape
        )
        .overlay(shape.strokeBorder(.white.opacity(0.1), lineWidth: 1))
        .contentShape(shape)
        .artColors(track.thumbnailPath, seed: track.album ?? track.title, into: $colors)
        .animation(.easeInOut(duration: 0.4), value: colors)
    }
}

/// « Commence à 18:07 » : la fin du morceau en cours, d'après l'heure et la position (seule cette
/// vue suit la position).
private struct StartsAt: View {
    @Environment(Player.self) private var player
    @Environment(\.palette) private var rm

    var body: some View {
        if player.duration > 0 {
            TimelineView(.periodic(from: .now, by: 10)) { context in
                let at = context.date.addingTimeInterval(max(0, player.duration - player.clock.position))
                Text("Commence à \(at.formatted(date: .omitted, time: .shortened))", comment: "File d'attente : l'heure à laquelle le prochain morceau commencera")
                    .font(.rm(.text, size: 12, weight: .semibold, relativeTo: .caption))
                    .foregroundStyle(rm.accentText)
                    .lineLimit(1)
            }
        }
    }
}
