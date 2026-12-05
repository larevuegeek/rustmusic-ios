import SwiftUI
import UIKit

// Les deux gabarits d'écran de l'app, posés dans la pile de navigation de leur onglet (la
// coquille fournit le NavigationStack, la barre d'onglets et le mini-lecteur). Le contenu est
// une pile paresseuse (`LazyVStack`, sans écart) dans une `ScrollView` : on y pose des lignes,
// des `GridRows`, des `LoadView`… Les boutons de la barre du haut s'ajoutent avec `.toolbar`
// sur le scaffold ; l'alphabet du bord avec `.overlay` ; le défilement programmé avec un
// `ScrollViewReader` autour.

/// Les polices de l'app dans la barre de navigation : grand titre en Sora gras (displaySmall),
/// titre compact en Sora demi-gras. À appeler une fois au lancement ; les scaffolds l'appellent
/// aussi au besoin (sans effet la seconde fois).
enum NavigationBarFonts {
    static func install() { _ = installed }

    private static let installed: Void = {
        let large = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: UIFont.rm(.text, size: 30, weight: .bold))
        let inline = UIFontMetrics(forTextStyle: .headline).scaledFont(for: UIFont.rm(.text, size: 16, weight: .semibold))
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: large, .kern: -0.6]
        bar.titleTextAttributes = [.font: inline]
    }()
}

/// Écran racine d'un onglet : grand titre natif qui se replie en titre compact au défilement
/// (comme les apps iOS), contenu en pile paresseuse, fond de l'app et décor fixe `backdrop`
/// derrière la liste (la lueur d'ambiance, par exemple). `onRefresh` : « tirer pour actualiser ».
///
/// ```swift
/// RootScaffold("Bibliothèque", onRefresh: { await albums.refresh() }) {
///     LibrarySwitcher()
///     LoadView(albums) { AlbumGrid($0) { nav.open(.album(library: $0.libraryId, id: $0.id)) } }
/// } backdrop: {
///     AmbientGlow()
/// }
/// .toolbar { ToolbarItem(placement: .topBarTrailing) { … } }
/// ```
struct RootScaffold<Content: View, Backdrop: View>: View {
    var title: String
    var onRefresh: (() async -> Void)?
    @ViewBuilder var content: Content
    @ViewBuilder var backdrop: Backdrop
    @Environment(\.palette) private var rm

    init(
        _ title: String, onRefresh: (() async -> Void)? = nil,
        @ViewBuilder content: () -> Content, @ViewBuilder backdrop: () -> Backdrop
    ) {
        NavigationBarFonts.install()
        self.title = title
        self.onRefresh = onRefresh
        self.content = content()
        self.backdrop = backdrop()
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) { content }
        }
        .contentMargins(.bottom, 24, for: .scrollContent)
        .modifier(Refreshable(action: onRefresh))
        .measuresContentWidth()
        .background { ZStack { rm.background; backdrop }.ignoresSafeArea() }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
    }
}

extension RootScaffold where Backdrop == EmptyView {
    init(_ title: String, onRefresh: (() async -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.init(title, onRefresh: onRefresh, content: content, backdrop: { EmptyView() })
    }
}

/// Écran de détail (album, artiste, playlist) : bouton de retour natif, titre compact qui
/// apparaît en haut une fois l'en-tête passé (`collapseAfter` points de défilement).
/// `overImage` : l'en-tête est une grande image qui passe sous la barre du haut (le contenu
/// commence tout en haut de l'écran, l'en-tête gère la barre d'état). `maxContentWidth` : sur
/// grand écran, le contenu est centré à cette largeur (formulaires).
///
/// ```swift
/// DetailScaffold(album.title, collapseAfter: 280) {
///     AlbumHeader(…)
///     ForEach(tracks) { TrackRow($0) { … } }
/// }
/// .toolbar { ToolbarItem { Button("Plus", systemImage: "ellipsis") { menu = true } } }
/// ```
struct DetailScaffold<Content: View>: View {
    var title: String
    var overImage = false
    var collapseAfter: CGFloat = 150
    /// Le même seuil en large (iPad), pour un en-tête en affiche ; sinon `collapseAfter`.
    var wideCollapseAfter: CGFloat?
    var maxContentWidth: CGFloat?
    @ViewBuilder var content: Content

    @Environment(\.palette) private var rm
    @State private var collapsed = false
    /// Largeur de l'écran : en large (iPad), l'en-tête est une affiche, bien moins haute.
    @State private var width: CGFloat = 0

    init(
        _ title: String, overImage: Bool = false, collapseAfter: CGFloat = 150, wideCollapseAfter: CGFloat? = nil,
        maxContentWidth: CGFloat? = nil,
        @ViewBuilder content: () -> Content
    ) {
        NavigationBarFonts.install()
        self.title = title
        self.overImage = overImage
        self.collapseAfter = collapseAfter
        self.wideCollapseAfter = wideCollapseAfter
        self.maxContentWidth = maxContentWidth
        self.content = content()
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: maxContentWidth)
                .frame(maxWidth: .infinity)
        }
        .contentMargins(.bottom, 24, for: .scrollContent)
        .modifier(OverImage(enabled: overImage, collapsed: collapsed))
        // La barre se pose dès que l'en-tête est presque sorti, sans attendre qu'il ait disparu.
        // En large, l'affiche est moins haute que l'en-tête du téléphone : son grand titre passe
        // sous la barre bien plus tôt
        .onScrollGeometryChange(for: Bool.self) { [threshold = width >= wideMinWidth ? wideCollapseAfter ?? collapseAfter : collapseAfter] geo in
            geo.contentOffset.y + geo.contentInsets.top > threshold
        } action: { _, now in
            withAnimation(.easeOut(duration: 0.2)) { collapsed = now }
        }
        .measuresContentWidth()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(rm.background.ignoresSafeArea())
        .modifier(DetailBarMeasure(enabled: overImage))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(title)
                    .rmStyle(.titleMedium)
                    .lineLimit(1)
                    .opacity(collapsed ? 1 : 0)
                    .accessibilityHidden(!collapsed)
            }
        }
    }
}

extension EnvironmentValues {
    /// La hauteur des barres (barre d'état et barre du haut) au-dessus d'un
    /// `DetailScaffold(overImage: true)`, dont l'en-tête passe dessous ; nil tant qu'elle n'est pas
    /// mesurée.
    @Entry var detailBarHeight: CGFloat?
}

/// Mesure la place des barres au-dessus d'un scaffold en image et la donne à son contenu
/// (`\.detailBarHeight`). Le scaffold est posé sous les barres et seul son contenu remonte jusqu'en
/// haut de l'écran : le haut du scaffold dans la fenêtre est la hauteur des barres. Elle suit la
/// rotation, le multitâche et la taille réelle des barres.
private struct DetailBarMeasure: ViewModifier {
    var enabled: Bool
    @State private var height: CGFloat?

    func body(content: Content) -> some View {
        if enabled {
            content
                .environment(\.detailBarHeight, height)
                .onGeometryChange(for: CGFloat.self) { max(0, $0.frame(in: .global).minY) } action: { height = $0 }
        } else {
            content
        }
    }
}

/// L'en-tête en image passe sous la barre du haut ; l'effet de bord du défilement (flou sous la
/// barre) n'apparaît qu'une fois l'en-tête passé.
private struct OverImage: ViewModifier {
    var enabled: Bool
    var collapsed: Bool

    func body(content: Content) -> some View {
        if enabled {
            content
                .ignoresSafeArea(edges: .top)
                .scrollEdgeEffectHidden(!collapsed, for: .top)
        } else {
            content
        }
    }
}

private struct Refreshable: ViewModifier {
    var action: (() async -> Void)?

    func body(content: Content) -> some View {
        if let action { content.refreshable { await action() } } else { content }
    }
}
