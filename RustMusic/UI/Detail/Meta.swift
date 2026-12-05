import Foundation

// Les lignes de chiffres sous le titre des pages.

/// « 24 titres · 1 h 32 min · 680 Mo »
nonisolated func tracksMeta(_ tracks: [Track]) -> String {
    let size = tracks.reduce(Int64(0)) { $0 + ($1.fileSize ?? 0) }
    return [
        String(localized: "\(tracks.count) titres"),
        formatLongDuration(tracks.reduce(0) { $0 + ($1.duration ?? 0) }),
        size > 0 ? formatBytes(size, .file) : nil,
    ].compactMap { $0 }.joined(separator: " · ")
}

/// « 1991 – 2016 », ou l'année seule ; nil sans année.
nonisolated func yearRange(_ years: [Int]) -> String? {
    guard let lo = years.min(), let hi = years.max() else { return nil }
    return lo == hi ? "\(lo)" : "\(lo) – \(hi)"
}
