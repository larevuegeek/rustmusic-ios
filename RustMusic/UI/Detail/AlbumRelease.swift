import SwiftUI

/// Sortie, label et copyright d'un album, lus dans les tags de ses fichiers (le premier titre qui
/// les donne). Calculé une fois au chargement de la page : les tags sont du JSON en texte.
nonisolated struct AlbumRelease: Equatable, Sendable {
    /// Le jour de sortie, à minuit UTC (voir `releaseDay`).
    var date: Date?
    var label: String?
    var copyright: String?

    init(date: Date? = nil, label: String? = nil, copyright: String? = nil) {
        self.date = date
        self.label = label
        self.copyright = copyright
    }

    init(tracks: [Track]) {
        var date: Date?
        var label: String?
        var copyright: String?
        for t in tracks {
            guard let data = t.tags?.data(using: .utf8),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
            let custom = obj["custom_tags"] as? [String: Any]
            if label == nil { label = Self.string(obj, "publisher", "label") ?? Self.string(custom, "LABEL", "ORGANIZATION", "PUBLISHER") }
            if copyright == nil { copyright = Self.string(obj, "copyright") ?? Self.string(custom, "COPYRIGHT") }
            if date == nil, let raw = Self.string(custom, "RELEASEDATE", "DATE", "ORIGINALDATE") ?? Self.string(obj, "date", "release_date") {
                date = Self.releaseDay(raw)
            }
            if date != nil && label != nil && copyright != nil { break }
        }
        self.init(
            date: date, label: label,
            copyright: copyright.map { $0.hasPrefix("©") || $0.hasPrefix("℗") ? $0 : "© \($0)" }
        )
    }

    /// Les lignes du pied de page : « Sorti le 14 mai 2001 » (ou « Sorti en 2001 » sans jour
    /// connu), « Label : … », puis le copyright. La date suit `locale`.
    func lines(year: Int?, locale: Locale = .autoupdatingCurrent) -> [String] {
        let released = date.map { day in
            String(localized: "Sorti le \(day.formatted(Self.dayStyle(locale)))", comment: "Date de sortie d'un album (« 14 mai 2001 »)")
        } ?? year.map { String(localized: "Sorti en \(String($0))", comment: "Année de sortie d'un album") }
        return [
            released,
            label.map { String(localized: "Label : \($0)", comment: "Maison de disques d'un album") },
            copyright,
        ].compactMap { $0 }
    }

    /// « 14 mai 2001 » (« May 14, 2001 » en anglais), en UTC comme la lecture : à l'ouest de
    /// Greenwich (Antilles, Polynésie), le fuseau de l'appareil affichait la veille.
    static func dayStyle(_ locale: Locale) -> Date.FormatStyle {
        var calendar = locale.calendar
        calendar.timeZone = .gmt
        return Date.FormatStyle(locale: locale, calendar: calendar, timeZone: .gmt).day().month(.wide).year()
    }

    /// Le jour d'une date de tag (« 2001-05-14 », éventuellement suivie d'une heure), à minuit UTC ;
    /// nil si ce n'est pas un jour complet (« 2001 », « 2001-05 »).
    static func releaseDay(_ raw: String) -> Date? {
        let parts = raw.prefix(10).split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let day = DateComponents(year: y, month: m, day: d)
        guard day.isValidDate(in: utc) else { return nil }
        return utc.date(from: day)
    }

    /// La première valeur non vide parmi `keys` (sans tenir compte de la casse), texte ou nombre.
    private static func string(_ object: [String: Any]?, _ keys: String...) -> String? {
        guard let object else { return nil }
        for key in keys {
            guard let value = object.first(where: { $0.key.caseInsensitiveCompare(key) == .orderedSame })?.value else { continue }
            let text: String? = switch value {
            case let s as String: s
            case let n as NSNumber: n.stringValue
            default: nil
            }
            if let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty { return text }
        }
        return nil
    }
}

/// Sortie et label (lus dans les tags des fichiers), puis les notes de l'album.
struct AlbumFooter: View {
    var album: Album
    var release: AlbumRelease
    @Environment(\.palette) private var rm

    var body: some View {
        let lines = release.lines(year: album.year)
        let notes = album.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !lines.isEmpty || !notes.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(lines, id: \.self) { line in
                    Text(line).rmStyle(.bodySmall).foregroundStyle(rm.secondary).padding(.vertical, 1)
                }
                if !notes.isEmpty {
                    Overline(String(localized: "À propos", comment: "Titre des notes d'un album")).padding(.top, 22).padding(.bottom, 6)
                    Text(notes).rmStyle(.bodyMedium).foregroundStyle(rm.soft)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 18)
        }
    }
}
