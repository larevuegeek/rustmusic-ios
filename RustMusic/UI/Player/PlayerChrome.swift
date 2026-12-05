import SwiftUI

// Ce que partagent les écrans du lecteur plein écran : le texte clair, le verre, le fondu des panneaux.

/// Texte clair sur le fond sombre du lecteur.
let onPlayer = Color.softWhite

/// Bouton rond en verre fumé (fermer, menu, j'aime) : le verre clair d'iOS 26, assombri pour rester
/// discret sur les couleurs de la pochette.
struct GlassCircle: View {
    var icon: String
    var label: String
    var size: CGFloat = 40
    var iconSize: CGFloat = 19
    var tint: Color = onPlayer
    var action: () -> Void

    init(_ icon: String, label: String, size: CGFloat = 40, iconSize: CGFloat = 19, tint: Color = onPlayer, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.size = size
        self.iconSize = iconSize
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.clear.tint(.black.opacity(0.24)).interactive(), in: .circle)
        .accessibilityLabel(label)
    }
}

extension View {
    /// Fondu progressif en haut et en bas : le texte s'efface au lieu d'être coupé net.
    func fadeEdges(top: CGFloat = 28, bottom: CGFloat = 56) -> some View {
        mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: top)
                Rectangle().fill(.black)
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: bottom)
            }
        }
    }
}

/// Un texte d'une ligne qui défile lentement quand il dépasse (titre, artiste du lecteur), après
/// une pause de 2,5 s à chaque tour ; tient en place sinon.
struct PlayerMarquee: View {
    var text: String
    var font: Font
    var tracking: CGFloat = 0
    var color: Color

    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var start = Date.now

    private let gap: CGFloat = 48
    /// Vitesse du défilement (pt/s) et pause avant chaque tour (s).
    private let speed: CGFloat = 30
    private let pause: Double = 2.5

    var body: some View {
        let overflow = textWidth > boxWidth + 1 && boxWidth > 0
        Text(text)
            .font(font)
            .tracking(tracking)
            .foregroundStyle(color)
            .lineLimit(1)
            .hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { boxWidth = $0 }
            .overlay(alignment: .leading) {
                TimelineView(.animation(minimumInterval: 1 / 60, paused: !overflow)) { timeline in
                    let loop = Double((textWidth + gap) / speed)
                    let t = timeline.date.timeIntervalSince(start).truncatingRemainder(dividingBy: loop + pause)
                    let x = overflow ? -CGFloat(max(0, t - pause)) * speed : 0
                    HStack(spacing: gap) {
                        line
                        if overflow { line }
                    }
                    .offset(x: x)
                }
                .frame(width: boxWidth, alignment: .leading)
                .clipped()
                .mask {
                    HStack(spacing: 0) {
                        LinearGradient(colors: [overflow ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing).frame(width: 10)
                        Rectangle()
                        LinearGradient(colors: [.black, overflow ? .clear : .black], startPoint: .leading, endPoint: .trailing).frame(width: 14)
                    }
                }
            }
            .onChange(of: text) { start = .now }
            .accessibilityElement()
            .accessibilityLabel(text)
    }

    private var line: some View {
        Text(text)
            .font(font)
            .tracking(tracking)
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
    }
}

/// Panneau vide : l'icône duotone du bureau, un titre et une phrase.
struct PlayerEmptyPanel: View {
    var image: String
    var title: String
    var text: String

    var body: some View {
        VStack(spacing: 0) {
            Image(image)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 54, height: 54)
                .foregroundStyle(onPlayer.opacity(0.55))
            Text(title)
                .font(.rm(.text, size: 18, weight: .bold))
                .foregroundStyle(onPlayer)
                .padding(.top, 14)
            Text(text)
                .font(.rm(.text, size: 14))
                .foregroundStyle(onPlayer.opacity(0.55))
                .multilineTextAlignment(.center)
                .padding(.top, 4)
        }
        .padding(.horizontal, 24)
    }
}
