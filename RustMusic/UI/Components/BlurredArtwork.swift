import SwiftUI

/// La pochette très floutée d'un fond (lecteur, en-têtes, carte « Reprendre »), au rendu d'un
/// flou de rayon `radius`. Le flou est calculé une fois, sur une petite image mise en cache
/// (`ImagePipeline.blurred`), puis simplement agrandi : rien n'est recalculé à chaque image
/// pendant un défilement ou une animation. Remplit son cadre.
struct BlurredArtwork: View {
    var path: String?
    var seed: String
    var radius: CGFloat

    @Environment(AppContainer.self) private var app
    @Environment(\.displayScale) private var scale
    @State private var image: UIImage?
    /// L'adresse dont le flou n'a pas pu être calculé (pochette absente) : le repli à sa place.
    @State private var failed: URL?
    /// Le palier de flou (voir `sigmaStep`) de la taille affichée ; nil avant la mise en page.
    @State private var step: Int?

    init(_ path: String?, seed: String, radius: CGFloat) {
        self.path = path
        self.seed = seed
        self.radius = radius
    }

    /// Les paliers de flou sont espacés de 5 % : l'œil ne distingue pas un flou 2,5 % plus ou
    /// moins large, et un en-tête qui s'étire au défilement ne recalcule le flou qu'au passage
    /// d'un palier, plus à chaque image.
    private nonisolated static let stepRatio = 1.05

    /// Écart-type du flou (sigma ≈ 0,577 × rayon + 0,5 px), rapporté au plus grand côté affiché
    /// (la pochette carrée est recadrée sur ce côté), puis ramené à son palier.
    nonisolated static func sigmaStep(radius: CGFloat, scale: CGFloat, longest: CGFloat) -> Int? {
        guard longest > 0, radius > 0, scale > 0 else { return nil }
        let relative = Double((0.57735 * radius + 0.5 / scale) / longest)
        return Int((log(relative) / log(stepRatio)).rounded())
    }

    /// L'écart-type relatif d'un palier.
    nonisolated static func relativeSigma(step: Int) -> Double { pow(stepRatio, Double(step)) }

    var body: some View {
        let url = app.client.coverURL(path)
        Group {
            if url == nil || failed == url {
                // Pas de pochette : le dégradé de repli, flouté (rare)
                PlaceholderArt(seed: seed).blur(radius: radius * 0.6, opaque: true)
            } else {
                Color.clear.overlay {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .transition(.opacity)
                    }
                }
            }
        }
        .clipped()
        .onGeometryChange(for: Int?.self) { [radius, scale] proxy in
            Self.sigmaStep(radius: radius, scale: scale, longest: max(proxy.size.width, proxy.size.height))
        } action: { step = $0 }
        .task(id: Key(url: url, step: step)) {
            guard let url, let step else { return }
            do {
                let blurred = try await ImagePipeline.shared.blurred(url, relativeSigma: Self.relativeSigma(step: step), client: app.client)
                guard !Task.isCancelled else { return }
                failed = nil
                withAnimation(.easeOut(duration: 0.35)) { image = blurred }
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                // Pas l'image floutée du morceau d'avant : le repli
                image = nil
                failed = url
            }
        }
        .accessibilityHidden(true)
    }

    private struct Key: Hashable { var url: URL?; var step: Int? }
}
