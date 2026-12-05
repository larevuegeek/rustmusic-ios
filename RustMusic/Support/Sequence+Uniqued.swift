import Foundation

nonisolated extension Sequence where Element: Hashable {
    /// Les éléments sans doublons, dans l'ordre de leur première apparition (pochettes d'une
    /// mosaïque, par exemple : `tracks.compactMap(\.thumbnailPath).uniqued().prefix(4)`).
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
