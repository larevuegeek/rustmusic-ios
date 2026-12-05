import Foundation

/// Une ligne de paroles synchronisées : son instant (ms depuis le début du morceau) et son texte.
nonisolated struct LyricLine: Hashable, Sendable {
    var timeMs: Int64
    var text: String
}

nonisolated private let timeTag = /\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?]/
nonisolated private let wordTag = /<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>/

/// Paroles LRC : `[mm:ss.xx]texte`, plusieurs horodatages possibles par ligne. Les balises de mot
/// (`<mm:ss.xx>`) sont retirées ; les lignes sans horodatage (`[ar:…]`, `[offset:…]`) ignorées.
nonisolated func parseLrc(_ lrc: String) -> [LyricLine] {
    var lines: [LyricLine] = []
    for raw in lrc.split(separator: "\n", omittingEmptySubsequences: false) {
        let raw = String(raw).trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
        let tags = raw.matches(of: timeTag)
        guard let last = tags.last else { continue }
        let text = String(raw[last.range.upperBound...]).replacing(wordTag, with: "").trimmingCharacters(in: .whitespaces)
        for m in tags {
            let min = Int64(m.output.1) ?? 0
            let sec = Int64(m.output.2) ?? 0
            var frac: Int64 = 0
            if let f = m.output.3 {
                let padded = (String(f) + "000").prefix(3)
                frac = Int64(padded) ?? 0
            }
            lines.append(LyricLine(timeMs: min * 60_000 + sec * 1000 + frac, text: text))
        }
    }
    // Tri stable : deux lignes au même instant gardent leur ordre
    return lines.enumerated().sorted { ($0.element.timeMs, $0.offset) < ($1.element.timeMs, $1.offset) }.map(\.element)
}
