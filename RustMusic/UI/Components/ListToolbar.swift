import SwiftUI

/// Barre au-dessus d'une liste (le `Toolbar` d'Android) : tri à gauche, nombre et bascule
/// grille/liste à droite (sans bascule si `grid` est nil) ; du texte et des icônes, sans cadre.
/// `actions` : des boutons de plus, à droite.
///
/// ```swift
/// ListToolbar(count: String(localized: "\(n) albums"), sortLabel: sort.label,
///             sorts: AlbumSort.allCases.map(\.label), onSort: { sort = AlbumSort.allCases[$0] },
///             grid: grid, onGrid: { grid = $0 })
/// ```
struct ListToolbar<Actions: View>: View {
    var count: String
    var sortLabel: String?
    var sorts: [String]
    var onSort: (Int) -> Void
    var grid: Bool?
    var onGrid: (Bool) -> Void
    @ViewBuilder var actions: Actions
    @Environment(\.palette) private var rm

    init(
        count: String, sortLabel: String?, sorts: [String], onSort: @escaping (Int) -> Void,
        grid: Bool? = nil, onGrid: @escaping (Bool) -> Void = { _ in }, @ViewBuilder actions: () -> Actions
    ) {
        self.count = count
        self.sortLabel = sortLabel
        self.sorts = sorts
        self.onSort = onSort
        self.grid = grid
        self.onGrid = onGrid
        self.actions = actions()
    }

    var body: some View {
        HStack(spacing: 0) {
            if let sortLabel {
                ChoiceMenu(String(localized: "Trier par"), options: sorts, selected: sorts.firstIndex(of: sortLabel) ?? -1, onSelect: onSort) {
                    HStack(spacing: 6) {
                        Image(systemName: Glyphs.sort)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(rm.accentText)
                        Text(sortLabel)
                            .font(.rm(.text, size: 13.5, weight: .semibold, relativeTo: .footnote))
                            .foregroundStyle(rm.soft)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(rm.secondary)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                    .accessibilityLabel("Trier par \(sortLabel)")
                }
            }
            Spacer(minLength: 8)
            Text(count).rmStyle(.bodySmall).foregroundStyle(rm.secondary)
            if let grid {
                ViewToggle(icon: Glyphs.grid, label: String(localized: "Affichage en grille"), active: grid) { onGrid(true) }
                    .padding(.leading, 6)
                ViewToggle(icon: Glyphs.list, label: String(localized: "Affichage en liste"), active: !grid) { onGrid(false) }
            }
            actions
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .frame(minHeight: 48)
    }
}

extension ListToolbar where Actions == EmptyView {
    init(count: String, sortLabel: String?, sorts: [String], onSort: @escaping (Int) -> Void, grid: Bool? = nil, onGrid: @escaping (Bool) -> Void = { _ in }) {
        self.init(count: count, sortLabel: sortLabel, sorts: sorts, onSort: onSort, grid: grid, onGrid: onGrid, actions: { EmptyView() })
    }
}
