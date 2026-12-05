import SwiftUI
import UIKit

// MARK: - Place des barres

/// La place des barres avant la première mesure : la marge haute de la fenêtre (barre d'état) et
/// la barre du haut d'iOS 26 (54 pt sur iPhone).
@MainActor
private func estimatedDetailBarHeight() -> CGFloat {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    // La scène au premier plan (l'iPad peut en avoir plusieurs)
    let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    let status = scene?.keyWindow?.safeAreaInsets.top ?? 62
    let bar: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 50 : 54
    return status + bar
}

/// La place des barres à laisser au-dessus d'un en-tête : mesurée, sinon estimée.
@MainActor
private func barSpace(_ measured: CGFloat?) -> CGFloat { measured ?? estimatedDetailBarHeight() }

/// Le fond d'un en-tête s'étire vers le haut quand on tire la page vers le bas : jamais de vide
/// au-dessus de la pochette floutée.
private struct StretchUp: ViewModifier {
    func body(content: Content) -> some View {
        content.visualEffect { c, proxy in
            let minY = proxy.frame(in: .scrollView(axis: .vertical)).minY
            let h = max(proxy.size.height, 1)
            return c.scaleEffect(x: 1, y: minY > 0 ? (h + minY) / h : 1, anchor: .bottom)
        }
    }
}

/// L'en-tête des grands écrans, en affiche : sur le fond `backdrop`, le titre en très grand à
/// gauche avec `details` dessous, et l'image `art` à droite. `artTrail` : la place laissée à
/// droite de l'image (le disque qui sort de la pochette).
struct PosterHeader<Backdrop: View, Art: View, Details: View>: View {
    var kicker: String?
    var title: String
    var artTrail: CGFloat = 0
    @ViewBuilder var backdrop: Backdrop
    @ViewBuilder var art: Art
    @ViewBuilder var details: Details
    @Environment(\.palette) private var rm
    @Environment(\.detailBarHeight) private var barHeight

    init(
        kicker: String?, title: String, artTrail: CGFloat = 0,
        @ViewBuilder backdrop: () -> Backdrop, @ViewBuilder art: () -> Art, @ViewBuilder details: () -> Details
    ) {
        self.kicker = kicker
        self.title = title
        self.artTrail = artTrail
        self.backdrop = backdrop()
        self.art = art()
        self.details = details()
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                if let kicker, !kicker.isEmpty {
                    Text(kicker.uppercased())
                        .font(.rm(.text, size: 13, weight: .semibold, relativeTo: .footnote))
                        .tracking(13 * 0.16)
                        .foregroundStyle(rm.accentText)
                        .padding(.bottom, 8)
                }
                let long = title.count > 36
                Text(title)
                    .font(.rm(.text, size: long ? 38 : 52, weight: .extraBold, relativeTo: .largeTitle))
                    .tracking((long ? 38 : 52) * -0.035)
                    .foregroundStyle(rm.label)
                    .lineLimit(3)
                    .accessibilityAddTraits(.isHeader)
                details
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 36)
            art
            if artTrail > 0 { Spacer().frame(width: artTrail) }
        }
        .padding(.top, barSpace(barHeight) + 20)
        .padding(.horizontal, 36)
        .padding(.bottom, 30)
        .frame(maxWidth: .infinity)
        .background { backdrop.modifier(StretchUp()) }
    }
}

/// L'en-tête des téléphones, contrepartie étroite de `PosterHeader` : sur le fond `backdrop`,
/// l'image `art` centrée, le surtitre `kicker` (précédé de `kickerIcon`), le titre en grand et
/// `details`. Le titre passe de `titleSize` à `longTitleSize` au-delà de `longAfter` caractères.
struct DetailHero<Backdrop: View, Art: View, KickerIcon: View, Details: View>: View {
    var kicker: String?
    var title: String
    var titleSize: CGFloat
    var longTitleSize: CGFloat
    var longAfter: Int
    var titleLines: Int
    var artGap: CGFloat = 26
    @ViewBuilder var backdrop: Backdrop
    @ViewBuilder var art: Art
    @ViewBuilder var kickerIcon: KickerIcon
    @ViewBuilder var details: Details
    @Environment(\.palette) private var rm
    @Environment(\.detailBarHeight) private var barHeight

    init(
        kicker: String?, title: String, titleSize: CGFloat, longTitleSize: CGFloat, longAfter: Int, titleLines: Int,
        artGap: CGFloat = 26, @ViewBuilder backdrop: () -> Backdrop, @ViewBuilder art: () -> Art,
        @ViewBuilder kickerIcon: () -> KickerIcon, @ViewBuilder details: () -> Details
    ) {
        self.kicker = kicker
        self.title = title
        self.titleSize = titleSize
        self.longTitleSize = longTitleSize
        self.longAfter = longAfter
        self.titleLines = titleLines
        self.artGap = artGap
        self.backdrop = backdrop()
        self.art = art()
        self.kickerIcon = kickerIcon()
        self.details = details()
    }

    var body: some View {
        let size = title.count > longAfter ? longTitleSize : titleSize
        VStack(spacing: 0) {
            art.padding(.bottom, artGap)
            if let kicker, !kicker.isEmpty {
                HStack(spacing: 7) {
                    kickerIcon
                    Overline(kicker, tracking: 0.16)
                }
                .padding(.bottom, 6)
            }
            Text(title)
                .font(.rm(.text, size: size, weight: .extraBold, relativeTo: .largeTitle))
                .tracking(size * -0.03)
                .foregroundStyle(rm.label)
                .multilineTextAlignment(.center)
                .lineLimit(titleLines)
                .accessibilityAddTraits(.isHeader)
            details
        }
        .padding(.top, barSpace(barHeight) + 16)
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
        .background { backdrop.modifier(StretchUp()) }
    }
}

extension DetailHero where KickerIcon == EmptyView {
    init(
        kicker: String?, title: String, titleSize: CGFloat, longTitleSize: CGFloat, longAfter: Int, titleLines: Int,
        artGap: CGFloat = 26, @ViewBuilder backdrop: () -> Backdrop, @ViewBuilder art: () -> Art,
        @ViewBuilder details: () -> Details
    ) {
        self.init(
            kicker: kicker, title: title, titleSize: titleSize, longTitleSize: longTitleSize, longAfter: longAfter,
            titleLines: titleLines, artGap: artGap, backdrop: backdrop, art: art, kickerIcon: { EmptyView() }, details: details
        )
    }
}

/// Des liens en ligne séparés par « · » sous le titre d'un en-tête (les genres d'un artiste, les
/// artistes phares d'un genre). `onOpen` reçoit la position du lien touché.
struct DotLinks: View {
    var labels: [String]
    var style: RMTextStyle
    var onOpen: (Int) -> Void
    @Environment(\.palette) private var rm

    init(_ labels: [String], style: RMTextStyle, onOpen: @escaping (Int) -> Void) {
        self.labels = labels
        self.style = style
        self.onOpen = onOpen
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(labels.indices, id: \.self) { i in
                if i > 0 { Text(verbatim: " · ").rmStyle(style).foregroundStyle(rm.tertiary) }
                Button { onOpen(i) } label: {
                    Text(labels[i])
                        .rmStyle(style)
                        .fontWeight(.medium)
                        .foregroundStyle(rm.soft)
                        .lineLimit(1)
                        .padding(2)
                        .contentShape(.rect(cornerRadius: 6))
                }
                .buttonStyle(PressableStyle())
            }
        }
    }
}

// MARK: - Livret

/// Au-delà, une liste sur deux colonnes obligerait à remonter tout en haut pour lire la seconde.
let bookletMax = 30

/// Deux colonnes de titres seulement quand chacune garde la place d'un titre entier (iPad à
/// l'horizontale) et que la liste reste courte.
func useBooklet(_ count: Int, width: CGFloat) -> Bool { width >= 1000 && count <= bookletMax }

/// `count` titres sur deux colonnes qui se lisent de haut en bas, comme dans un livret de CD :
/// la première moitié à gauche, la seconde à droite. `row` reçoit la position du titre et s'il
/// est le dernier de sa colonne (sans filet dessous). Chaque rangée est un élément de la pile
/// paresseuse.
struct Booklet<Row: View>: View {
    var count: Int
    var key: (Int) -> AnyHashable
    @ViewBuilder var row: (_ index: Int, _ last: Bool) -> Row

    init(count: Int, key: @escaping (Int) -> AnyHashable, @ViewBuilder row: @escaping (_ index: Int, _ last: Bool) -> Row) {
        self.count = count
        self.key = key
        self.row = row
    }

    private struct Pair: Identifiable {
        var id: AnyHashable
        var index: Int
    }

    var body: some View {
        let half = (count + 1) / 2
        ForEach((0..<half).map { Pair(id: key($0), index: $0) }) { pair in
            let r = pair.index
            HStack(alignment: .top, spacing: 24) {
                row(r, r == half - 1).frame(maxWidth: .infinity)
                if r + half < count {
                    row(r + half, r + half == count - 1).frame(maxWidth: .infinity)
                } else {
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

/// `LoadView` d'une page dont l'en-tête passe sous la barre du haut : l'attente et l'erreur
/// laissent la place de la barre au-dessus d'elles.
struct DetailLoadView<Value, Content: View>: View {
    let loader: Loader<Value>
    @ViewBuilder let content: (Value) -> Content
    @Environment(\.detailBarHeight) private var barHeight

    init(_ loader: Loader<Value>, @ViewBuilder content: @escaping (Value) -> Content) {
        self.loader = loader
        self.content = content
    }

    var body: some View {
        switch loader.state {
        case .loading: CenteredProgress().padding(.top, barSpace(barHeight))
        case .failed(let message): ErrorState(message) { loader.reload() }.padding(.top, barSpace(barHeight))
        case .loaded(let value, _): content(value)
        }
    }
}

/// Une rangée de pochettes qui défile de côté (autres albums, albums similaires, discographie).
struct AlbumCarousel: View {
    var albums: [Album]
    var showArtist: Bool
    var onOpen: (Album) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(albums) { a in
                    AlbumCard(
                        title: a.title, subtitle: showArtist && !a.artist.isEmpty ? a.artist : nil, cover: a.cover, width: 140,
                        badge: a.quality, year: a.year
                    ) { onOpen(a) }
                }
            }
            .padding(.vertical, 6)
        }
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .scrollClipDisabled()
    }
}
