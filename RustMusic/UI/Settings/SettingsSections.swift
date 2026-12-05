import SwiftUI

// Les pièces partagées des rubriques chargées (dates du serveur, lignes d'attente et d'échec),
// puis la rubrique « Ma bibliothèque ». Le suivi d'écoute et la sécurité ont leur fichier.

// MARK: - Dates du serveur

/// « 2026-12-03T15:02:24Z » : l'ISO 8601 du serveur.
nonisolated private let isoStrategy = Date.ISO8601FormatStyle()
/// La même, avec les fractions de seconde.
nonisolated private let isoFractionalStrategy = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
/// « 2026-12-03 19:19:25 », en UTC, sans fuseau : le format de SQLite.
nonisolated private let sqliteStrategy = Date.ISO8601FormatStyle(dateTimeSeparator: .space, timeZone: .gmt)
    .year().month().day().time(includingFractionalSeconds: false)

/// Un instant donné par le serveur, en ISO 8601 ou au format de SQLite (UTC) ; nil s'il est
/// absent ou illisible.
nonisolated func parseServerTime(_ s: String?) -> Date? {
    guard let s, !s.isEmpty else { return nil }
    if let d = try? isoStrategy.parse(s) { return d }
    if let d = try? isoFractionalStrategy.parse(s) { return d }
    // Les 19 premiers caractères (« T » ou espace entre la date et l'heure) : sans fractions ni fuseau
    return try? sqliteStrategy.parse(String(s.replacingOccurrences(of: "T", with: " ").prefix(19)))
}

/// « à l'instant », « il y a 12 min », « il y a 3 h », « il y a 4 j », « il y a 2 mois ».
nonisolated func relativeServerTime(_ s: String?, now: Date = .now) -> String? {
    guard let t = parseServerTime(s) else { return nil }
    let minutes = Int(now.timeIntervalSince(t) / 60)
    let hours = minutes / 60
    let days = hours / 24
    if minutes < 1 { return String(localized: "à l'instant", comment: "Il y a moins d'une minute (dernier scan, appareil actif)") }
    if minutes < 60 { return String(localized: "il y a \(minutes) min", comment: "Temps écoulé, en minutes abrégées") }
    if hours < 24 { return String(localized: "il y a \(hours) h", comment: "Temps écoulé, en heures abrégées") }
    if days < 30 { return String(localized: "il y a \(days) j", comment: "Temps écoulé, en jours abrégés") }
    return String(localized: "il y a \(days / 30) mois", comment: "Temps écoulé, en mois")
}

// MARK: - Lignes d'attente et d'échec

/// Une ligne « indisponible » : le message de l'échec et de quoi relancer.
struct SettingsFailedRow<Value>: View {
    var title: String
    var icon: String?
    var loader: Loader<Value>

    var body: some View {
        SettingRow(title, subtitle: loader.error, icon: icon) {
            TextAction(String(localized: "Réessayer")) { loader.reload() }
        }
    }
}

/// L'attente d'une rubrique, sur une ligne.
struct SettingsLoadingRow: View {
    @Environment(\.palette) private var rm

    var body: some View {
        ProgressView()
            .tint(rm.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
    }
}

// MARK: - Ma bibliothèque

/// La bibliothèque active (au choix s'il y en a plusieurs), ses chiffres, la place des formats et
/// le dernier scan.
struct LibraryStatsSection: View {
    var title: String?
    var data: SettingsData
    @Environment(SessionStore.self) private var store
    @Environment(\.palette) private var rm

    var body: some View {
        SettingsSection(title) {
            if let libs = data.libraries.value, libs.count > 1 {
                let active = libs.first { $0.id == store.session.libraryId } ?? libs.first { $0.isDefault } ?? libs[0]
                ChoiceMenu(
                    String(localized: "Bibliothèque"), options: libs.map(\.name), selected: libs.firstIndex(of: active) ?? 0,
                    subtitles: libs.map { String(localized: "\($0.totalTracks) titres") + " · " + String(localized: "\($0.totalAlbums) albums") },
                    onSelect: { i in store.update { $0.libraryId = libs[i].id } }
                ) {
                    SettingRow(String(localized: "Bibliothèque"), subtitle: active.name, icon: "music.note.house") { SettingsMenuChevron() }
                }
                .tint(rm.label)
            }
            switch data.stats.state {
            case .loading:
                SettingsLoadingRow()
            case .failed:
                // Sans quoi la rubrique resterait vide, sans moyen de relancer
                SettingsFailedRow(title: String(localized: "Statistiques indisponibles"), icon: nil, loader: data.stats)
            case .loaded(let value, _):
                StatsCard(stats: value.0, scan: value.1)
            }
        }
    }
}

private struct StatsCard: View {
    var stats: LibraryStats
    var scan: String?
    @Environment(\.palette) private var rm

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 14) {
                GridRow {
                    StatCell(value: stats.totalTracks, label: String(localized: "titres", comment: "Sous le nombre de titres de la bibliothèque (le nombre est affiché au-dessus, en grand)"))
                    StatCell(value: stats.totalAlbums, label: String(localized: "albums", comment: "Sous le nombre d'albums de la bibliothèque (le nombre est affiché au-dessus, en grand)"))
                }
                GridRow {
                    StatCell(value: stats.totalArtists, label: String(localized: "artistes", comment: "Sous le nombre d'artistes de la bibliothèque (le nombre est affiché au-dessus, en grand)"))
                    StatCell(value: stats.totalGenres, label: String(localized: "genres", comment: "Sous le nombre de genres de la bibliothèque (le nombre est affiché au-dessus, en grand)"))
                }
            }
            FormatsBar(stats: stats)
                .padding(.top, 18)
            Text(
                [
                    String(localized: "\(formatLongDuration(stats.totalDurationSec, days: true)) d'écoute", comment: "Durée totale de la bibliothèque, ex. « 3 j 4 h d'écoute »"),
                    formatBytes(stats.totalSizeBytes, .library),
                    relativeServerTime(scan).map { String(localized: "scan \($0)", comment: "Dernier scan de la bibliothèque ; %@ : temps écoulé, ex. « il y a 3 h »") },
                ].compactMap { $0 }.joined(separator: " · ")
            )
            .rmStyle(.bodySmall)
            .foregroundStyle(rm.secondary)
            .padding(.top, 14)
        }
        .padding(.vertical, 10)
    }
}

private struct StatCell: View {
    var value: Int64
    var label: String
    @Environment(\.palette) private var rm

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(formatCount(value))
                .font(.rm(.text, size: 24, weight: .extraBold, relativeTo: .title2))
                .tracking(-0.72)
                .foregroundStyle(rm.label)
            Text(label)
                .rmStyle(.bodySmall)
                .foregroundStyle(rm.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Couleur d'un format : or pour le DSD, vert pour le sans perte, gris pour le compressé.
private func formatColor(_ name: String, _ rm: Palette) -> Color {
    switch name.uppercased() {
    case "DSF", "DFF", "DSD", "ISO": rm.gold
    case "FLAC", "ALAC", "WAV", "AIFF", "APE", "WV": rm.lossless
    // Le compressé : voile de l'encre du thème (un voile blanc disparaîtrait en clair)
    default: (rm.isDark ? Color.white : rm.label).opacity(0.35)
    }
}

/// La part de chaque format, en une barre, et les principaux en légende.
private struct FormatsBar: View {
    var stats: LibraryStats
    @Environment(\.palette) private var rm

    var body: some View {
        let total = stats.formats.reduce(Int64(0)) { $0 + $1.count }
        if total > 0 {
            // Les formats proches gardent leur famille de couleur, mais restent distincts par l'opacité
            let shown = stats.formats.sorted { $0.count > $1.count }
            // Sous 0,4 % un format ne serait qu'un trait : il n'a pas de part dans la barre
            let parts = shown.enumerated().filter { Double($0.element.count) / Double(total) >= 0.004 }
            VStack(alignment: .leading, spacing: 10) {
                GeometryReader { geo in
                    let gaps = CGFloat(max(0, parts.count - 1)) * 2
                    let kept = parts.reduce(Int64(0)) { $0 + $1.element.count }
                    HStack(spacing: 2) {
                        ForEach(parts, id: \.element.name) { i, f in
                            Rectangle()
                                .fill(formatColor(f.name, rm).opacity(1 - 0.12 * Double(i % 3)))
                                .frame(width: max(0, (geo.size.width - gaps) * CGFloat(f.count) / CGFloat(max(kept, 1))))
                        }
                    }
                }
                .frame(height: 8)
                .clipShape(.capsule)

                HStack(spacing: 12) {
                    ForEach(shown.prefix(4), id: \.name) { f in
                        HStack(spacing: 5) {
                            Circle().fill(formatColor(f.name, rm)).frame(width: 7, height: 7)
                            Text("\(f.name) \(max(1, f.count * 100 / total)) %", comment: "Part d'un format audio dans la bibliothèque ; %@ : le format (FLAC, MP3…), %lld : le pourcentage")
                                .font(.rm(.text, size: 12, weight: .medium, relativeTo: .caption))
                                .foregroundStyle(rm.soft)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }
}
