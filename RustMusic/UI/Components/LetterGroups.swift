import SwiftUI

// MARK: - Liste groupée par lettre (logique pure)

/// Un élément d'une liste groupée : la lettre d'un groupe, une rangée de grille ou une ligne.
/// `key` est aussi son identité dans la liste (et la cible de `ScrollViewProxy.scrollTo`).
nonisolated enum GroupEntry<T>: Identifiable {
    case header(Character, key: AnyHashable)
    case cells([T], key: AnyHashable)
    case single(T, key: AnyHashable)

    var key: AnyHashable {
        switch self {
        case .header(_, let key), .cells(_, let key), .single(_, let key): key
        }
    }

    var id: AnyHashable { key }
}

/// Une liste groupée calculée une fois (à garder hors de `body`, ou dans un `@State` / une valeur
/// dérivée mise en cache) : la pile paresseuse n'a plus qu'à émettre ses éléments.
nonisolated struct LetterLayout<T> {
    /// Le nombre d'éléments rangés.
    var size: Int
    var entries: [GroupEntry<T>]
    /// Colonnes en grille, nil en lignes.
    var columns: Int?
    /// Lettre → indice de son titre dans `entries`.
    var start: [Character: Int]
    /// Clé d'un élément → son indice dans `entries`.
    var localOf: [AnyHashable: Int]
    /// Les lettres présentes, « # » en premier (vide sans groupes).
    var letters: [Character]

    /// La clé du titre d'une lettre, pour `ScrollViewProxy.scrollTo(_:anchor:)`.
    func anchor(for letter: Character) -> AnyHashable? {
        start[letter].map { entries[$0].key }
    }
}

/// Range `list` (déjà triée) : avec `letter`, en groupes sous des lettres d'accent (clé
/// `headerKey`, « # » en premier) ; en rangées de `columns` (clé `rowKey`) ou en lignes (clé
/// `itemKey`). Note où commence chaque lettre, pour l'alphabet du bord.
nonisolated func letterLayout<T>(
    _ list: [T],
    letter: ((T) -> Character)?,
    columns: Int?,
    headerKey: (Character) -> AnyHashable,
    rowKey: ([T]) -> AnyHashable,
    itemKey: (T) -> AnyHashable
) -> LetterLayout<T> {
    var groups: [(Character?, [T])] = []
    if let letter {
        // Groupes dans l'ordre de leur première apparition, puis triés par lettre (« # » d'abord)
        var order: [Character] = []
        var members: [Character: [T]] = [:]
        for item in list {
            let l = letter(item)
            if members[l] == nil { order.append(l) }
            members[l, default: []].append(item)
        }
        let sorted = order.sortedByKey { $0 == "#" ? Character(" ") : $0 }
        groups = sorted.map { ($0, members[$0]!) }
    } else {
        groups = [(nil, list)]
    }
    var entries: [GroupEntry<T>] = []
    var start: [Character: Int] = [:]
    var localOf: [AnyHashable: Int] = [:]
    for (l, members) in groups {
        if let l {
            let key = headerKey(l)
            start[l] = entries.count
            localOf[key] = entries.count
            entries.append(.header(l, key: key))
        }
        if let columns, columns > 0 {
            for from in stride(from: 0, to: members.count, by: columns) {
                let row = Array(members[from..<min(from + columns, members.count)])
                let key = rowKey(row)
                localOf[key] = entries.count
                entries.append(.cells(row, key: key))
            }
        } else {
            for m in members {
                let key = itemKey(m)
                localOf[key] = entries.count
                entries.append(.single(m, key: key))
            }
        }
    }
    return LetterLayout(
        size: list.count, entries: entries, columns: columns, start: start, localOf: localOf,
        letters: letter != nil ? groups.compactMap(\.0) : []
    )
}

/// Les albums groupés (voir `AlbumItems`) : à calculer une fois, pas à chaque `body`.
nonisolated func albumLayout(_ list: [Album], letter: ((Album) -> Character)?, columns: Int?) -> LetterLayout<Album> {
    letterLayout(
        list, letter: letter, columns: columns,
        headerKey: { "alh-\($0)" },
        rowKey: { row in "alr-" + row.map(\.id).joined(separator: ", ") },
        itemKey: { "al-" + $0.id }
    )
}

// MARK: - Affichage

/// Les éléments d'une liste groupée (`layout`), à poser dans la pile paresseuse d'un scaffold :
/// lettres d'accent, rangées de grille (`cell`, marges `insets`, écart `spacing`) ou lignes
/// (`row`). Pour l'alphabet du bord, voir `AlphabetBar`.
struct LetterGroupedItems<T, Cell: View, Row: View>: View {
    var layout: LetterLayout<T>
    var spacing: CGFloat
    var insets: EdgeInsets
    @ViewBuilder var cell: (T) -> Cell
    @ViewBuilder var row: (T) -> Row

    init(
        _ layout: LetterLayout<T>, spacing: CGFloat = 0,
        insets: EdgeInsets = EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20),
        @ViewBuilder cell: @escaping (T) -> Cell, @ViewBuilder row: @escaping (T) -> Row
    ) {
        self.layout = layout
        self.spacing = spacing
        self.insets = insets
        self.cell = cell
        self.row = row
    }

    var body: some View {
        ForEach(layout.entries) { entry in
            switch entry {
            case .header(let letter, _): LetterHeader(letter: letter)
            case .cells(let items, _):
                GridRowView(items, columns: layout.columns ?? items.count, spacing: spacing, cell: cell).padding(insets)
            case .single(let item, _): row(item)
            }
        }
    }
}

/// La lettre d'accent au-dessus d'un groupe (albums ou artistes triés par nom).
struct LetterHeader: View {
    var letter: Character

    var body: some View {
        Overline(String(letter))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 20)
            .padding(.top, 18)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Les albums en grille (deux colonnes sur un téléphone) ou en liste, selon `layout` ; avec des
/// lettres, groupés sous des lettres d'accent, comme les artistes.
struct AlbumItems: View {
    var layout: LetterLayout<Album>
    /// Marge droite (plus large quand l'alphabet est affiché au bord).
    var endPadding: CGFloat = 20
    var onOpen: (Album) -> Void

    init(_ layout: LetterLayout<Album>, endPadding: CGFloat = 20, onOpen: @escaping (Album) -> Void) {
        self.layout = layout
        self.endPadding = endPadding
        self.onOpen = onOpen
    }

    var body: some View {
        LetterGroupedItems(layout, spacing: 14, insets: EdgeInsets(top: 9, leading: 20, bottom: 9, trailing: endPadding)) { a in
            AlbumCard(a) { onOpen(a) }
        } row: { a in
            AlbumListRow(a, endPadding: endPadding) { onOpen(a) }
        }
    }
}
