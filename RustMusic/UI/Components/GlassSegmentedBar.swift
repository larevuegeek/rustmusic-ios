import SwiftUI

/// Le ressort de la pastille de verre qui glisse d'un segment à l'autre (panneaux du lecteur).
extension Animation {
    static let pillSpring = Animation.spring(response: 0.38, dampingFraction: 0.72)
}

/// Capsule à segments de même largeur : une pastille de verre glisse sous le segment `selected`
/// (-1 : aucun). L'appelant pose la capsule elle-même autour (taille, verre, marge intérieure) :
/// `.padding(4).liquidGlass(.capsule)`. `fadePill` : sans segment choisi, la pastille s'efface en
/// fondu au lieu de disparaître d'un coup. `segment` dessine chaque segment (gestes compris) ;
/// il reçoit toute la place de sa case.
struct GlassSegmentedBar<Segment: View>: View {
    var count: Int
    var selected: Int
    var fadePill = false
    @ViewBuilder var segment: (Int) -> Segment

    init(count: Int, selected: Int, fadePill: Bool = false, @ViewBuilder segment: @escaping (Int) -> Segment) {
        self.count = count
        self.selected = selected
        self.fadePill = fadePill
        self.segment = segment
    }

    @State private var lastSelected = 0

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width / CGFloat(max(count, 1))
            let shown = selected >= 0 ? selected : lastSelected
            ZStack(alignment: .leading) {
                if selected >= 0 || fadePill {
                    GlassPill(Capsule())
                        .frame(width: w, height: geo.size.height)
                        .offset(x: w * CGFloat(shown))
                        .opacity(selected >= 0 ? 1 : 0)
                }
                HStack(spacing: 0) {
                    ForEach(0..<count, id: \.self) { i in
                        segment(i).frame(width: w, height: geo.size.height)
                    }
                }
            }
        }
        .animation(.pillSpring, value: selected)
        .onChange(of: selected) { if selected >= 0 { lastSelected = selected } }
    }
}
