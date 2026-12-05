import SwiftUI

// MARK: - Fil d'Ariane (logique pure)

/// Une étape du fil d'Ariane : son libellé et le chemin qu'elle ouvre (nil : la racine).
nonisolated struct FolderCrumb: Hashable, Sendable {
    var label: String
    var path: String?
}

nonisolated extension FolderView {
    /// Le fil d'Ariane d'un dossier : « Dossiers » s'il y a plusieurs dossiers importés, puis le
    /// dossier importé qui le contient, puis chaque sous-dossier jusqu'à lui.
    var crumbs: [FolderCrumb] {
        let many = roots.count > 1
        var out: [FolderCrumb] = []
        if many { out.append(FolderCrumb(label: String(localized: "Dossiers"), path: nil)) }
        guard let current = path else { return out.isEmpty ? [FolderCrumb(label: String(localized: "Dossiers"), path: nil)] : out }
        guard let base = roots.filter({ current.hasPrefix($0) }).max(by: { $0.count < $1.count }) else {
            return out + [FolderCrumb(label: folderLastSegment(current), path: current)]
        }
        out.append(FolderCrumb(label: folderLastSegment(base), path: many ? base : nil))
        let chars = Array(current)
        let separators: Set<Character> = ["/", "\\"]
        var i = Array(base).count
        while i < chars.count {
            while i < chars.count && separators.contains(chars[i]) { i += 1 }
            if i >= chars.count { break }
            var end = i
            while end < chars.count && !separators.contains(chars[end]) { end += 1 }
            out.append(FolderCrumb(label: String(chars[i..<end]), path: String(chars[0..<end])))
            i = end
        }
        return out
    }
}

/// Le dernier élément d'un chemin (« /musique/Jazz/ » → « Jazz ») ; le chemin entier s'il n'en a pas.
nonisolated func folderLastSegment(_ path: String) -> String {
    var trimmed = Substring(path)
    while let last = trimmed.last, last == "/" || last == "\\" { trimmed = trimmed.dropLast() }
    let afterSlash = trimmed.split(separator: "/", omittingEmptySubsequences: false).last ?? trimmed
    let segment = afterSlash.split(separator: "\\", omittingEmptySubsequences: false).last ?? afterSlash
    return segment.isEmpty ? path : String(segment)
}

// MARK: - Affichages et tris

/// Trois façons de montrer les sous-dossiers.
enum FolderMode: CaseIterable {
    case covers, plain, gallery

    var label: String {
        switch self {
        case .covers: String(localized: "Liste avec pochettes")
        case .plain: String(localized: "Liste simple")
        case .gallery: String(localized: "Galerie", comment: "Affichage des dossiers en grille de vignettes")
        }
    }

    var icon: String {
        switch self {
        case .covers: "list.bullet.rectangle"
        case .plain: "list.bullet"
        case .gallery: "square.grid.2x2"
        }
    }
}

nonisolated enum FolderSort: CaseIterable, Sendable {
    case name, tracks, albums, quality

    var label: String {
        switch self {
        case .name: String(localized: "Nom", comment: "Critère de tri")
        case .tracks: String(localized: "Nombre de titres", comment: "Critère de tri")
        case .albums: String(localized: "Nombre d'albums", comment: "Critère de tri")
        case .quality: String(localized: "Qualité", comment: "Critère de tri")
        }
    }
}

nonisolated extension Optional where Wrapped == FolderPreview {
    /// Rang de qualité d'un dossier : DSD, puis profondeur, puis fréquence ; le compressé (sans
    /// profondeur) en dernier.
    fileprivate var qualityRank: Int64 {
        guard let p = self else { return 0 }
        let dsd = Quality.of(p.bestFormat, bits: p.bestBits, rate: p.bestRate)?.label == "DSD"
        return (dsd ? 1_000_000_000 : 0) + Int64(p.bestBits ?? 0) * 1_000_000 + Int64(p.bestRate ?? 0)
    }
}

nonisolated extension Array where Element == DirEntry {
    func sortedFor(_ sort: FolderSort) -> [DirEntry] {
        switch sort {
        case .name: sortedByKey { $0.name.lowercased() }
        case .tracks: sortedByKey(by: libraryCountThenName) { ($0.preview?.trackCount ?? 0, $0.name.lowercased()) }
        case .albums: sortedByKey(by: libraryCountThenName) { ($0.preview?.albumCount ?? 0, $0.name.lowercased()) }
        case .quality: sortedByKey(by: libraryCountThenName) { ($0.preview.qualityRank, $0.name.lowercased()) }
        }
    }
}

// MARK: - Barre du dossier

/// Fil d'Ariane avec Lire / Aléatoire du dossier entier à droite ; dessous, le tri, le compte et
/// les trois affichages (pochettes, liste simple, galerie).
struct FolderBar: View {
    var view: FolderView
    @Binding var mode: FolderMode
    @Binding var sort: FolderSort
    var onOpen: (String?) -> Void
    var onPlay: (_ shuffle: Bool) -> Void

    @Environment(\.palette) private var rm

    var body: some View {
        let crumbs = view.crumbs
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if crumbs.count > 1 {
                    Button { onOpen(crumbs[crumbs.count - 2].path) } label: {
                        Image(systemName: "chevron.backward")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(rm.label)
                            .frame(width: 34, height: 34)
                            .contentShape(Circle())
                    }
                    .buttonStyle(PressableStyle(scale: 0.9))
                    .accessibilityLabel("Dossier parent")
                    .padding(.trailing, 2)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        // Chaque étape a son propre chemin : identité stable d'un dossier à l'autre
                        ForEach(Array(crumbs.enumerated()), id: \.element) { i, crumb in
                            let last = i == crumbs.count - 1
                            if i > 0 {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(rm.secondary.opacity(0.6))
                                    .padding(.horizontal, 2)
                            }
                            Button { onOpen(crumb.path) } label: {
                                Text(crumb.label)
                                    .font(.rm(.text, size: 13.5, weight: last ? .semibold : .medium, relativeTo: .footnote))
                                    .foregroundStyle(last ? rm.label : rm.secondary)
                                    .lineLimit(1)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 6)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(last)
                        }
                    }
                }
                // Le dossier ouvert reste visible au bout du fil
                .defaultScrollAnchor(.trailing)
                .frame(maxWidth: .infinity)
                if view.path != nil {
                    LibraryPlayShuffle(playLabel: String(localized: "Lire le dossier"), shuffleLabel: String(localized: "Lecture aléatoire du dossier")) {
                        onPlay(false)
                    } onShuffle: {
                        onPlay(true)
                    }
                    .padding(.leading, 8)
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 12)
            .frame(minHeight: 44)

            HStack(spacing: 0) {
                if view.folders.count > 1 {
                    let sorts = FolderSort.allCases
                    ChoiceMenu(String(localized: "Trier par"), options: sorts.map(\.label), selected: sorts.firstIndex(of: sort) ?? 0) { i in
                        sort = sorts[i]
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: Glyphs.sort)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(rm.accentText)
                            Text(sort.label)
                                .font(.rm(.text, size: 13.5, weight: .semibold, relativeTo: .footnote))
                                .foregroundStyle(rm.soft)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(rm.secondary)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                        .accessibilityLabel("Trier par \(sort.label)")
                    }
                } else {
                    Spacer().frame(width: 6)
                }
                Spacer(minLength: 8)
                Text(count).rmStyle(.bodySmall).foregroundStyle(rm.secondary)
                if !view.folders.isEmpty {
                    Spacer().frame(width: 4)
                    ForEach(FolderMode.allCases, id: \.self) { m in
                        ViewToggle(icon: m.icon, label: m.label, active: mode == m) { mode = m }
                    }
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 8)
            .frame(minHeight: 48)
        }
        .padding(.top, 6)
    }

    private var count: String {
        [
            view.folders.isEmpty ? nil : String(localized: "\(view.folders.count) dossiers"),
            view.tracks.isEmpty ? nil : String(localized: "\(view.tracks.count) morceaux"),
        ].compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: - Contenu du dossier

/// Ce que montre un dossier, prêt à afficher : les sous-dossiers triés, les morceaux numérotés.
/// À calculer une fois par dossier et par tri, pas à chaque `body`.
nonisolated struct FolderContent {
    var folders: [DirEntry]
    var tracks: [LibraryIndexedTrack]

    init(_ view: FolderView, sort: FolderSort) {
        folders = view.folders.sortedFor(sort)
        tracks = LibraryIndexedTrack.of(view.tracks, prefix: "ft")
    }
}

/// Les sous-dossiers (déjà triés), dans l'affichage choisi, puis les morceaux du dossier dans
/// leur ordre.
struct FolderItems: View {
    var content: FolderContent
    var mode: FolderMode
    var onOpen: (String) -> Void
    var onPlayTrack: (Int) -> Void

    @Environment(\.contentWidth) private var width

    var body: some View {
        let folders = content.folders
        switch mode {
        case .gallery:
            GridRows(folders, columns: gridColumns(2, minCell: 170, width: width), spacing: 14,
                     insets: EdgeInsets(top: 9, leading: 20, bottom: 9, trailing: 20)) { e in
                FolderCard(entry: e) { onOpen(e.path) }
            }
        case .covers, .plain:
            ForEach(folders) { e in
                FolderRow(entry: e, covers: mode == .covers) { onOpen(e.path) }
            }
        }
        if !content.tracks.isEmpty && !folders.isEmpty {
            Color.clear.frame(height: 8)
        }
        ForEach(content.tracks) { t in
            TrackRow(t.track, divider: false, details: true) { onPlayTrack(t.index) }
        }
        if folders.isEmpty && content.tracks.isEmpty {
            EmptyState(String(localized: "Dossier vide"), message: String(localized: "Aucun morceau de la bibliothèque ici."), icon: "music.note")
        }
    }
}

nonisolated private extension Optional where Wrapped == FolderPreview {
    var counts: String {
        [
            self.flatMap { $0.trackCount > 0 ? String(localized: "\($0.trackCount) titres") : nil },
            self.flatMap { $0.albumCount > 0 ? String(localized: "\($0.albumCount) albums") : nil },
        ].compactMap { $0 }.joined(separator: " · ")
    }
}

/// L'étiquette de qualité du meilleur fichier d'un dossier.
private struct FolderQuality: View {
    var preview: FolderPreview?

    var body: some View {
        if let p = preview, let format = p.bestFormat {
            FormatTag(Track(id: "", path: "", title: "", bitsPerSample: p.bestBits, sampleRate: p.bestRate, audioFormat: format))
                .fixedSize()
        }
    }
}

/// Ligne de dossier : mosaïque de pochettes, ou simple icône de dossier (liste sans pochette).
private struct FolderRow: View {
    var entry: DirEntry
    var covers: Bool
    var action: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        let p = entry.preview
        Button(action: action) {
            HStack(spacing: 0) {
                if covers {
                    FolderArt(preview: p, seed: entry.name, radius: 10).frame(width: 56, height: 56)
                } else {
                    Image("ph_folder_duotone")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(rm.accentText)
                        .frame(width: 28, height: 28)
                        .frame(width: 40, height: 40)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.name)
                        .font(.rm(.text, size: 15, weight: .semibold, relativeTo: .body))
                        .foregroundStyle(rm.label)
                        .lineLimit(1)
                    let sub = p.counts
                    if !sub.isEmpty {
                        Text(sub)
                            .font(.rm(.text, size: 12.5, relativeTo: .footnote))
                            .foregroundStyle(rm.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 14)
                FolderQuality(preview: p).padding(.leading, 8)
                DisclosureChevron(color: rm.secondary.opacity(0.7))
                    .padding(.leading, 8)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, covers ? 8 : 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }
}

/// Vignette de galerie : grande mosaïque carrée, le nom dessous, puis compte et qualité.
private struct FolderCard: View {
    var entry: DirEntry
    var action: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        let p = entry.preview
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                FolderArt(preview: p, seed: entry.name, radius: 14, iconSize: 54)
                    .aspectRatio(1, contentMode: .fit)
                Text(entry.name)
                    .font(.rm(.text, size: 14.5, weight: .semibold, relativeTo: .subheadline))
                    .foregroundStyle(rm.label)
                    .lineLimit(1)
                    .padding(.top, 8)
                HStack(spacing: 0) {
                    Text(p.counts)
                        .font(.rm(.text, size: 12, relativeTo: .caption))
                        .foregroundStyle(rm.secondary)
                        .lineLimit(1)
                    FolderQuality(preview: p).padding(.leading, 6)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(PressableStyle())
    }
}

/// Quatre pochettes en mosaïque, une seule s'il y en a moins, sinon l'icône de dossier. Remplit
/// son cadre.
private struct FolderArt: View {
    var preview: FolderPreview?
    var seed: String
    var radius: CGFloat
    var iconSize: CGFloat = 26
    @Environment(\.palette) private var rm

    var body: some View {
        let covers = preview?.covers ?? []
        ZStack {
            Color.white.opacity(0.06)
            if covers.count >= 4 {
                VStack(spacing: 0) {
                    ForEach(0..<2, id: \.self) { r in
                        HStack(spacing: 0) {
                            ForEach(0..<2, id: \.self) { c in
                                Artwork(covers[r * 2 + c], seed: seed, shape: .square)
                            }
                        }
                    }
                }
            } else if let first = covers.first {
                Artwork(first, seed: seed, shape: .square)
            } else {
                Image("ph_folder_duotone")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(rm.label.opacity(0.75))
                    .frame(width: iconSize, height: iconSize)
            }
        }
        .clipShape(.rect(cornerRadius: radius, style: .continuous))
    }
}
