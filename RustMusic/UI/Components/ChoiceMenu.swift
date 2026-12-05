import SwiftUI

/// Menu de choix de l'app (tri, bibliothèque…) : le menu natif d'iOS, titré, une coche devant le
/// choix actif, un sous-titre éventuel sous chaque choix. S'ouvre depuis son déclencheur `label`.
///
/// ```swift
/// ChoiceMenu("Trier par", options: AlbumSort.allCases.map(\.label), selected: sort.index) { i in
///     sort = AlbumSort.allCases[i]
/// } label: {
///     Label(sort.label, systemImage: Glyphs.sort)
/// }
/// ```
struct ChoiceMenu<MenuLabel: View>: View {
    var title: String
    var options: [String]
    var selected: Int
    var subtitles: [String]?
    var onSelect: (Int) -> Void
    @ViewBuilder var label: MenuLabel

    init(
        _ title: String, options: [String], selected: Int, subtitles: [String]? = nil,
        onSelect: @escaping (Int) -> Void, @ViewBuilder label: () -> MenuLabel
    ) {
        self.title = title
        self.options = options
        self.selected = selected
        self.subtitles = subtitles
        self.onSelect = onSelect
        self.label = label()
    }

    var body: some View {
        Menu {
            Section(title) {
                ForEach(options.indices, id: \.self) { i in
                    // Un interrupteur de menu : la coche native devant le choix actif
                    Toggle(isOn: Binding(get: { i == selected }, set: { _ in onSelect(i) })) {
                        Text(options[i])
                        if let subtitles, subtitles.indices.contains(i) { Text(subtitles[i]) }
                    }
                }
            }
        } label: {
            label
        }
        .menuOrder(.fixed)
    }
}
