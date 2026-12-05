import SwiftUI

/// Anneau de progression : le cercle entier en `trackColor`, puis l'arc en `color` depuis midi,
/// bouts arrondis. `inset` : retrait de l'anneau depuis le bord. Se pose en fond d'un bouton
/// rond (minuterie, téléchargement) : `.background(ProgressRing(fraction: f, color: …, trackColor: …))`.
struct ProgressRing: View {
    var fraction: Double
    var color: Color
    var trackColor: Color
    var lineWidth: CGFloat = 2.5
    var inset: CGFloat = 0

    init(fraction: Double, color: Color, trackColor: Color, lineWidth: CGFloat = 2.5, inset: CGFloat = 0) {
        self.fraction = fraction
        self.color = color
        self.trackColor = trackColor
        self.lineWidth = lineWidth
        self.inset = inset
    }

    var body: some View {
        ZStack {
            Circle().stroke(trackColor, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2 + inset)
        .accessibilityHidden(true)
    }
}
