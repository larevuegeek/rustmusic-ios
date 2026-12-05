import SwiftUI

/// La pochette floutée derrière l'en-tête d'un album ou d'une playlist, fondue dans le fond de page.
struct BlurredBackdrop: View {
    var cover: String?
    var seed: String
    @Environment(\.palette) private var rm

    init(_ cover: String?, seed: String) {
        self.cover = cover
        self.seed = seed
    }

    var body: some View {
        let bg = rm.background
        ZStack {
            BlurredArtwork(cover, seed: seed, radius: 70).opacity(0.5)
            LinearGradient(
                stops: [
                    .init(color: bg.opacity(0.35), location: 0),
                    .init(color: bg.opacity(0.7), location: 0.55),
                    .init(color: bg, location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
        }
    }
}

/// Le fond d'un en-tête sans pochette : une lueur de `color` qui se fond dans le fond de page.
struct TintBackdrop: View {
    var color: Color
    @Environment(\.palette) private var rm

    var body: some View {
        LinearGradient(colors: [color.opacity(0.38), rm.background], startPoint: .top, endPoint: .bottom)
    }
}
