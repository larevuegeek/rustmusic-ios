import SwiftUI

/// Colonnes d'une grille : `phone` sur un téléphone ; sur grand écran (`width` ≥ 600), autant que
/// la largeur en laisse avec des cases d'au moins `minCell` (marges de 20 pt de chaque côté comprises).
nonisolated func gridColumns(_ phone: Int, minCell: CGFloat, width: CGFloat) -> Int {
    guard width >= 600 else { return phone }
    return max(phone, Int((width - 40) / minCell))
}

/// Une rangée de grille : `columns` cases de même largeur ; une rangée incomplète garde des cases
/// vides pour que ses éléments ne s'étirent pas.
struct GridRowView<Item, Cell: View>: View {
    var items: [Item]
    var columns: Int
    var spacing: CGFloat
    @ViewBuilder var cell: (Item) -> Cell

    init(_ items: [Item], columns: Int, spacing: CGFloat, @ViewBuilder cell: @escaping (Item) -> Cell) {
        self.items = items
        self.columns = columns
        self.spacing = spacing
        self.cell = cell
    }

    var body: some View {
        HStack(alignment: .top, spacing: spacing) {
            ForEach(items.indices, id: \.self) { i in
                cell(items[i]).frame(maxWidth: .infinity, alignment: .topLeading)
            }
            ForEach(0..<max(0, columns - items.count), id: \.self) { _ in
                Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
            }
        }
    }
}

/// Une grille en rangées, à poser dans la pile paresseuse d'un scaffold : chaque rangée en est
/// un élément (créé à l'approche de l'écran). `insets` : les marges de chaque rangée (l'écart
/// entre deux rangées est la somme de leurs marges haute et basse) ; `spacing` : l'écart entre
/// les cases.
///
/// ```swift
/// GridRows(albums, columns: gridColumns(2, minCell: 170, width: width), spacing: 14,
///          insets: EdgeInsets(top: 9, leading: 20, bottom: 9, trailing: 20)) { album in
///     AlbumCard(album) { open(album) }
/// }
/// ```
struct GridRows<Item: Identifiable, Cell: View>: View {
    var items: [Item]
    var columns: Int
    var spacing: CGFloat
    var insets: EdgeInsets
    @ViewBuilder var cell: (Item) -> Cell

    init(
        _ items: [Item], columns: Int, spacing: CGFloat = 0,
        insets: EdgeInsets = EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20),
        @ViewBuilder cell: @escaping (Item) -> Cell
    ) {
        self.items = items
        self.columns = max(1, columns)
        self.spacing = spacing
        self.insets = insets
        self.cell = cell
    }

    var body: some View {
        ForEach(rows, id: \.ids) { row in
            GridRowView(row.items, columns: columns, spacing: spacing, cell: cell)
                .padding(insets)
        }
    }

    private struct Row { var ids: [Item.ID]; var items: [Item] }

    private var rows: [Row] {
        stride(from: 0, to: items.count, by: columns).map { start in
            let slice = Array(items[start..<min(start + columns, items.count)])
            return Row(ids: slice.map(\.id), items: slice)
        }
    }
}
