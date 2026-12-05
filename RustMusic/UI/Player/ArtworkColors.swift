import SwiftUI

/// Les couleurs déjà tirées, par pochette (les plus récentes), et l'ordre d'arrivée pour oublier
/// les plus anciennes.
@MainActor
private var artColorsCache: [String: CoverColors] = [:]
@MainActor
private var artColorsOrder: [String] = []
/// Au-delà, les couleurs les plus anciennes sont oubliées.
private let artColorsLimit = 200

/// Les couleurs connues d'une pochette (cache), sinon celles de repli.
@MainActor
func knownArtColors(_ path: String?, seed: String) -> CoverColors {
    path.flatMap { artColorsCache[$0] } ?? .fallback(seed: seed)
}

/// Deux couleurs tirées de la pochette, pour le fond du lecteur (assez sombres pour du texte blanc).
/// Pochette absente ou illisible : les couleurs de repli, pas celles du morceau précédent.
@MainActor
func loadArtColors(_ path: String?, seed: String, client: ApiClient) async -> CoverColors {
    guard let path else { return .fallback(seed: seed) }
    if let known = artColorsCache[path] { return known }
    guard let url = client.coverURL(path),
          let colors = await ImagePipeline.shared.colors(url, client: client) else { return .fallback(seed: seed) }
    // Deux lectures de la même pochette en même temps : une seule place dans l'ordre
    if artColorsCache.updateValue(colors, forKey: path) == nil {
        artColorsOrder.append(path)
        if artColorsOrder.count > artColorsLimit { artColorsCache[artColorsOrder.removeFirst()] = nil }
    }
    return colors
}

extension View {
    /// Tient `colors` à jour avec la pochette `path` (fondu de 0,7 s d'un morceau à l'autre).
    func artColors(_ path: String?, seed: String, into colors: Binding<CoverColors>) -> some View {
        modifier(ArtColorsTracker(path: path, seed: seed, colors: colors))
    }
}

private struct ArtColorsTracker: ViewModifier {
    var path: String?
    var seed: String
    @Binding var colors: CoverColors
    @Environment(AppContainer.self) private var app

    func body(content: Content) -> some View {
        content.task(id: Key(path: path, seed: seed)) {
            let next = await loadArtColors(path, seed: seed, client: app.client)
            guard !Task.isCancelled, next != colors else { return }
            withAnimation(.easeInOut(duration: 0.7)) { colors = next }
        }
    }

    private struct Key: Hashable { var path: String?; var seed: String }
}
