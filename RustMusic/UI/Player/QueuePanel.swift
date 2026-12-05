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

/// La file : déjà écoutés, le morceau en cours, à suivre (à déplacer d'un appui long, à retirer
/// d'un balayage vers la gauche), puis l'historique d'écoute du serveur.
struct QueuePanel: View {
    @Environment(Player.self) private var player
    @Environment(Repository.self) private var repository
    @Environment(\.palette) private var rm
    /// L'ordre réarrangé juste après un déplacement ou un retrait, en attendant que le lecteur
    /// publie la nouvelle file ; nil : celui du lecteur.
    @State private var pending: [QueueRow]?
    /// Compte les déplacements et retraits : le retour haptique suit ce compteur (pas toute la file).
    @State private var edits = 0
    /// Historique du serveur (tous appareils), chargé quand on le déplie.
    @State private var historyOpen = false
    @State private var history: [Track]?

    var body: some View {
        let played = player.played
        let upNext = player.upNext
        let order = pending ?? queueRows(upNext)
        let remaining = upNext.reduce(0) { $0 + ($1.track.duration ?? 0) }
        // Sur un appareil du réseau, la file ne se réordonne pas et rien ne s'en retire
        let editable = player.output == nil

        ScrollViewReader { proxy in
            List {
                // ─ Déjà écoutés : le début de cette file, estompé ; un tap y revient
                if !played.isEmpty {
                    QueueSectionHead(title: String(localized: "Déjà écoutés"), detail: String(localized: "\(played.count) titres"))
                        .queueListRow()
                    ForEach(played) { e in
                        Button { player.skip(to: e.index) } label: {
                            QueueTrackLine(track: e.track).queueVeil()
                        }
                        .buttonStyle(PressableStyle(scale: 0.98))
                        .opacity(0.55)
                        .queueListRow()
                        .id("p:\(e.index):\(e.track.id)")
                    }
                }
                // ─ Le morceau en cours
                if let current = player.current {
                    NowLine(track: current)
                        .padding(.vertical, 4)
                        .queueListRow()
                        .id("now")
                }
                // ─ À suivre
                VStack(alignment: .leading, spacing: 0) {
                    QueueSectionHead(
                        title: String(localized: "À suivre", comment: "Panneau du lecteur : la file d'attente"),
                        detail: upNext.isEmpty ? nil : String(localized: "\(upNext.count) titres") + " · " + formatLongDuration(remaining)
                    )
                    Text(upNext.isEmpty ? "Rien après ce morceau." : "Maintenez pour déplacer · glissez à gauche pour retirer")
                        .font(.rm(.text, size: 11.5, relativeTo: .caption))
                        .foregroundStyle(onPlayer.opacity(0.4))
                        .padding(.bottom, 4)
                }
                .queueListRow()

                ForEach(order) { row in
                    Button { player.skip(to: row.entry.index) } label: {
                        QueueTrackLine(track: row.entry.track).queueVeil()
                    }
                    .buttonStyle(PressableStyle(scale: 0.98))
                    .queueListRow()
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

                // ─ Historique d'écoute du serveur, replié par défaut
                historyToggle.queueListRow()
                if historyOpen { historyRows }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .environment(\.defaultMinListRowHeight, 0)
            .contentMargins(.top, 10, for: .scrollContent)
            .contentMargins(.bottom, 24, for: .scrollContent)
            .fadeEdges(top: 18, bottom: 28)
            .padding(.top, 6)
            .sensoryFeedback(.impact(weight: .light), trigger: edits)
            // Le panneau s'ouvre sur le morceau en cours, le dernier morceau passé juste au-dessus
            .task {
                if let last = played.last { proxy.scrollTo("p:\(last.index):\(last.track.id)", anchor: .top) }
            }
        }
        // La file du lecteur a changé (déplacement appliqué, morceau fini) : on la suit à nouveau
        .onChange(of: upNext) { pending = nil }
        .onChange(of: player.output?.id) { pending = nil }
        .task(id: historyOpen) { if historyOpen { await loadHistory() } }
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

    private var historyToggle: some View {
        Button {
            withAnimation(.snappy) { historyOpen.toggle() }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(onPlayer.opacity(0.7))
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Historique d'écoute")
                        .font(.rm(.text, size: 14, weight: .semibold))
                        .foregroundStyle(onPlayer)
                    Text("Les 50 derniers morceaux, sur tous vos appareils")
                        .font(.rm(.text, size: 12, relativeTo: .caption))
                        .foregroundStyle(onPlayer.opacity(0.45))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.down")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(onPlayer.opacity(0.6))
                    .rotationEffect(.degrees(historyOpen ? 180 : 0))
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 4)
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .padding(.top, 14)
        .accessibilityAddTraits(historyOpen ? .isSelected : [])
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
                        QueueTrackLine(track: track).queueVeil()
                    }
                    .buttonStyle(PressableStyle(scale: 0.98))
                    .queueListRow()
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
    /// Une ligne de la liste de la file : sans fond ni séparateur, rangées serrées (6 pt).
    fileprivate func queueListRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 3, leading: 0, bottom: 3, trailing: 0))
    }

    /// Le voile très léger d'une ligne de la file.
    fileprivate func queueVeil() -> some View {
        padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(.white.opacity(0.055), in: .rect(cornerRadius: 14, style: .continuous))
            .contentShape(.rect(cornerRadius: 14, style: .continuous))
    }
}

/// Titre de section du panneau : libellé d'accent espacé, détail discret à droite.
private struct QueueSectionHead: View {
    var title: String
    var detail: String?

    var body: some View {
        HStack {
            Overline(title).frame(maxWidth: .infinity, alignment: .leading)
            if let detail {
                Text(detail)
                    .font(.rm(.text, size: 12, relativeTo: .caption))
                    .foregroundStyle(onPlayer.opacity(0.55))
            }
        }
        .padding(.vertical, 4)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Pochette, titre, « artiste · durée » : le contenu commun à toutes les lignes du panneau.
private struct QueueTrackLine<Trailing: View>: View {
    var track: Track
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            Artwork(track.thumbnailPath, seed: track.album ?? track.title, shape: .rounded(9))
                .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 1) {
                Text(track.title)
                    .font(.rm(.text, size: 15, weight: .semibold, relativeTo: .subheadline))
                    .foregroundStyle(onPlayer)
                    .lineLimit(1)
                Text([track.artist, track.duration.map { formatTime($0) }].compactMap { $0 }.joined(separator: "  ·  "))
                    .font(.rm(.text, size: 13, relativeTo: .footnote))
                    .foregroundStyle(onPlayer.opacity(0.55))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
    }
}

extension QueueTrackLine where Trailing == EmptyView {
    init(track: Track) {
        self.init(track: track) { EmptyView() }
    }
}

/// Le morceau en cours, repère du panneau : voile teinté d'accent et égaliseur.
private struct NowLine: View {
    var track: Track
    @Environment(\.palette) private var rm

    var body: some View {
        QueueTrackLine(track: track) {
            VStack(spacing: 2) {
                Image("ph_equalizer_duotone")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 22, height: 22)
                    .foregroundStyle(rm.accentText)
                Overline(String(localized: "En cours", comment: "Le morceau en cours de lecture"), tracking: 0.1, size: 8.5)
            }
            .padding(.leading, 8)
            .padding(.trailing, 6)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background(
            LinearGradient(colors: [rm.accent.opacity(0.20), rm.accent.opacity(0.06)], startPoint: .leading, endPoint: .trailing),
            in: .rect(cornerRadius: 14, style: .continuous)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("En cours : \(track.title)")
    }
}
