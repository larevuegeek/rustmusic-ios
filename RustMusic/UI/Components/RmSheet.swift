import SwiftUI

/// Contenu d'une feuille du bas de l'app (menus d'un morceau, d'un album…) : la feuille native
/// d'iOS, à la hauteur de son contenu (au plus plein écran, où il défile), poignée visible.
/// Les actions referment la feuille avec `@Environment(\.dismiss)`, puis enchaînent (toast,
/// navigation) sans attendre la fin de l'animation.
///
/// ```swift
/// .sheet(isPresented: $menu) {
///     RmSheet {
///         Grouped { MenuRow("Renommer", icon: "pencil") { dismiss(); renaming = true } }
///     }
/// }
/// ```
struct RmSheet<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var height: CGFloat = 320

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        ScrollView {
            content
                .padding(.top, 8)
                .padding(.bottom, 12)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        // iPad : la feuille devient une fenêtre centrée, qui ignore les crans de hauteur ; elle
        // prend alors la hauteur de son contenu (la largeur d'un formulaire)
        .frame(idealHeight: height + 24)
        .presentationSizing(.form.fitted(horizontal: false, vertical: true))
        .presentationDetents([.height(height + 24)])
        .presentationDragIndicator(.visible)
        .presentationContentInteraction(.scrolls)
    }
}

/// L'en-tête d'une feuille de menu : l'image `art` (56 pt), le titre et son sous-titre.
struct SheetHeader<Art: View>: View {
    var title: String
    var subtitle: String
    var oneLineSubtitle = true
    @ViewBuilder var art: Art
    @Environment(\.palette) private var rm

    init(title: String, subtitle: String, oneLineSubtitle: Bool = true, @ViewBuilder art: () -> Art) {
        self.title = title
        self.subtitle = subtitle
        self.oneLineSubtitle = oneLineSubtitle
        self.art = art()
    }

    var body: some View {
        HStack(spacing: 12) {
            art.frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).rmStyle(.titleMedium).lineLimit(1)
                Text(subtitle)
                    .rmStyle(.bodySmall)
                    .foregroundStyle(rm.secondary)
                    .lineLimit(oneLineSubtitle ? 1 : nil)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
    }
}
