import SwiftUI

/// « Musique · 4 812 titres ▾ » : la bibliothèque active, et le choix d'une autre s'il y en a
/// plusieurs (rien du tout tant que la liste n'est pas chargée).
struct LibrarySwitcher: View {
    @Environment(Repository.self) private var repository
    @Environment(SessionStore.self) private var store
    @Environment(\.palette) private var rm
    @State private var libraries = Loader<[Library]>()

    var body: some View {
        let libs = libraries.value ?? []
        // Une pile toujours présente (même vide) : le chargement doit partir
        HStack(spacing: 0) {
            if !libs.isEmpty {
                let active = libs.active(store.scope.libraryId) ?? libs[0]
                let text = Text(verbatim: "\(active.name) · \(String(localized: "\(active.totalTracks) titres"))")
                    .rmStyle(.labelMedium)
                    .foregroundStyle(rm.secondary)
                if libs.count > 1 {
                    ChoiceMenu(
                        String(localized: "Bibliothèque"), options: libs.map(\.name), selected: libs.firstIndex(of: active) ?? 0,
                        subtitles: libs.map { "\(String(localized: "\($0.totalTracks) titres")) · \(String(localized: "\($0.totalAlbums) albums"))" },
                        onSelect: { i in store.update { $0.libraryId = libs[i].id } }
                    ) {
                        HStack(spacing: 2) {
                            text
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(rm.secondary)
                        }
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                        .accessibilityHint("Changer de bibliothèque")
                    }
                } else {
                    text.frame(minHeight: 32)
                }
            }
        }
        .load(libraries, library: false) { try await repository.libraries(force: true) }
    }
}

nonisolated extension Array where Element == Library {
    /// La bibliothèque active : celle de la session, sinon celle par défaut du serveur, sinon la
    /// première ; nil pour une liste vide.
    func active(_ chosen: Int64?) -> Library? {
        first { $0.id == chosen } ?? first { $0.isDefault } ?? first
    }
}
