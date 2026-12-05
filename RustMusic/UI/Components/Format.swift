import Foundation

// Les textes chiffrés de l'app, dans les formats de la langue et de la région de l'iPhone (en
// français : virgule décimale, espace fine insécable entre les milliers, unités abrégées « min »,
// « Mo », « kHz »). Les unités maison viennent du catalogue de traductions. Fonctions pures,
// utilisables hors du fil principal (tris, préparation de listes). `locale` : celle de l'iPhone,
// sauf dans les tests.

/// « 3:51 », « 1:02:03 » : une position ou une durée de morceau ; absente ou négative, « 0:00 ».
nonisolated func formatTime(_ seconds: Double?, locale: Locale = .current) -> String {
    let raw = seconds ?? 0
    // Secondes entières, tronquées : 9,9 s reste « 0:09 »
    let total = raw.isFinite ? max(0, Int64(raw)) : 0
    let pattern: Duration.TimeFormatStyle.Pattern = total >= 3600 ? .hourMinuteSecond : .minuteSecond
    return Duration.seconds(total).formatted(.time(pattern: pattern).locale(locale))
}

/// Une longue durée : « 42 min », « 2 h 15 min ».
/// `compact` : « 2 h 05 », sans « min » (listes serrées). `days` : « 3 j 4 h » dès 48 heures.
nonisolated func formatLongDuration(_ seconds: Double, compact: Bool = false, days: Bool = false, locale: Locale = .current) -> String {
    let minutes = seconds.isFinite ? Int64(seconds / 60) : 0
    let hours = minutes / 60
    let text: LocalizedStringResource
    if days && hours >= 48 {
        text = LocalizedStringResource("\(hours / 24) j \(hours % 24) h", locale: locale,
                                       comment: "Durée abrégée en jours et heures (j = jours, h = heures)")
    } else if hours == 0 {
        text = LocalizedStringResource("\(minutes) min", locale: locale, comment: "Durée abrégée en minutes")
    } else if compact {
        let paddedMinutes = String(format: "%02lld", minutes % 60)
        text = LocalizedStringResource("\(hours) h \(paddedMinutes)", locale: locale,
                                       comment: "Durée compacte : heures (h = heures) puis minutes sur deux chiffres sans unité, « 2 h 05 »")
    } else {
        text = LocalizedStringResource("\(hours) h \(minutes % 60) min", locale: locale,
                                       comment: "Durée abrégée en heures et minutes")
    }
    return String(localized: text)
}

/// « 10 638 » : un nombre groupé par milliers (en français, espace fine insécable).
nonisolated func formatCount<N: BinaryInteger>(_ n: N, locale: Locale = .current) -> String {
    n.formatted(IntegerFormatStyle<N>(locale: locale))
}

/// Un nombre à une décimale au plus : « 44,1 », « 48 ».
nonisolated func decimal(_ value: Double, locale: Locale = .current) -> String {
    // Arrondi au dixième le plus proche, la moitié vers le haut (11,025 → « 11 »)
    let tenths = (value * 10 + 0.5).rounded(.down)
    return (tenths / 10).formatted(.number.precision(.fractionLength(0...1)).grouping(.never).locale(locale))
}

/// Une fréquence d'échantillonnage en kHz : « 44,1 », « 96 » ; nil si elle est inconnue.
nonisolated func formatKhz(_ rate: Int?, locale: Locale = .current) -> String? {
    guard let rate, rate > 0 else { return nil }
    return decimal(Double(rate) / 1000, locale: locale)
}

/// Le débit en kbit/s, que le serveur le donne en bit/s ou déjà en kbit/s ; nil s'il est inconnu.
nonisolated func kbps(_ bitrate: Int?) -> Int? {
    guard let bitrate, bitrate > 0 else { return nil }
    return bitrate > 10_000 ? bitrate / 1000 : bitrate
}

/// Les façons de dire une taille, selon ce qu'on mesure.
nonisolated enum SizeStyle: Sendable {
    /// Un fichier, un album : unités décimales, une décimale sous 100 (« 4,2 Mo », « 312 Mo »).
    case file
    /// Toujours en Mo (binaires), une décimale (« 33,6 Mo ») : la fiche technique d'un morceau.
    case megabytes
    /// Un cache : Mo entiers puis Go à une décimale (« 312 Mo », « 1,5 Go »), « < 1 Mo », « Vide ».
    case cache
    /// Une bibliothèque : Mo puis Go entiers, To à une décimale (« 950 Go », « 1,2 To »).
    case library
}

private nonisolated let mib = 1024.0 * 1024
private nonisolated let gib = mib * 1024
private nonisolated let tib = gib * 1024

/// Une taille en octets, dans le style de ce qu'elle mesure (voir `SizeStyle`).
nonisolated func formatBytes(_ bytes: Int64, _ style: SizeStyle = .file, locale: Locale = .current) -> String {
    let b = Double(bytes)
    switch style {
    case .file:
        let units: [SizeUnit] = [.bytes, .kilo, .mega, .giga, .tera]
        var v = b
        var i = 0
        while v >= 1000 && i < units.count - 1 { v /= 1000; i += 1 }
        let number = v >= 100 || i == 0 ? whole(Int64(v), locale) : oneDecimal(v, locale)
        return sizeText(number, units[i], locale)
    case .megabytes:
        return sizeText(oneDecimal(b / mib, locale), .mega, locale)
    case .cache:
        if bytes >= Int64(gib) { return sizeText(oneDecimal(b / gib, locale), .giga, locale) }
        if bytes >= Int64(mib) { return sizeText(noDecimal(b / mib, locale), .mega, locale) }
        return bytes > 0
            ? String(localized: LocalizedStringResource("< 1 Mo", locale: locale, comment: "Taille d'un cache de moins d'un mégaoctet (Mo = mégaoctet)"))
            : String(localized: LocalizedStringResource("cache.empty", defaultValue: "Vide", locale: locale, comment: "Taille d'un cache qui ne contient rien (masculin : le cache)"))
    case .library:
        if bytes >= Int64(tib) { return sizeText(oneDecimal(b / tib, locale), .tera, locale) }
        if bytes >= Int64(gib) { return sizeText(noDecimal(b / gib, locale), .giga, locale) }
        return sizeText(noDecimal(b / mib, locale), .mega, locale)
    }
}

private nonisolated enum SizeUnit { case bytes, kilo, mega, giga, tera }

/// Le nombre déjà mis en forme suivi de son unité abrégée : « 4,2 Mo ».
private nonisolated func sizeText(_ number: String, _ unit: SizeUnit, _ locale: Locale) -> String {
    let text: LocalizedStringResource = switch unit {
    case .bytes: LocalizedStringResource("\(number) o", locale: locale, comment: "Taille en octets (o = octet)")
    case .kilo: LocalizedStringResource("\(number) Ko", locale: locale, comment: "Taille en kilooctets (Ko = kilooctet)")
    case .mega: LocalizedStringResource("\(number) Mo", locale: locale, comment: "Taille en mégaoctets (Mo = mégaoctet)")
    case .giga: LocalizedStringResource("\(number) Go", locale: locale, comment: "Taille en gigaoctets (Go = gigaoctet)")
    case .tera: LocalizedStringResource("\(number) To", locale: locale, comment: "Taille en téraoctets (To = téraoctet)")
    }
    return String(localized: text)
}

/// Arrondi à une décimale, gardée même nulle : « 4,0 ».
private nonisolated func oneDecimal(_ v: Double, _ locale: Locale) -> String {
    let rounded = (v * 10).rounded(.toNearestOrAwayFromZero) / 10
    return rounded.formatted(.number.precision(.fractionLength(1)).grouping(.never).locale(locale))
}

private nonisolated func noDecimal(_ v: Double, _ locale: Locale) -> String {
    whole(Int64(v.rounded(.toNearestOrAwayFromZero)), locale)
}

/// Un entier sans séparateur de milliers (« 1010 Mo », comme avant la traduction).
private nonisolated func whole(_ n: Int64, _ locale: Locale) -> String {
    n.formatted(.number.grouping(.never).locale(locale))
}

/// Premier caractère visible d'un texte (emoji, lettre accentuée), jamais un morceau de caractère.
nonisolated func firstGrapheme(_ text: String?) -> String? {
    let s = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return s.first.map(String.init)
}

// MARK: - Textes

nonisolated extension String {
    /// Le texte, s'il contient autre chose que des blancs ; nil sinon.
    var nonBlank: String? { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self }
}

nonisolated extension Optional where Wrapped == String {
    /// Le texte, s'il existe et contient autre chose que des blancs ; nil sinon.
    var nonBlank: String? { flatMap { $0.nonBlank } }
}

/// « Artiste · Album · 2019 » : les morceaux présents et non vides, séparés d'un point médian ;
/// nil s'il n'en reste aucun.
nonisolated func dotJoined(_ parts: [String?]) -> String? {
    let kept = parts.compactMap { $0.nonBlank }
    return kept.isEmpty ? nil : kept.joined(separator: " · ")
}

/// Voir `dotJoined(_:)`.
nonisolated func dotJoined(_ parts: String?...) -> String? { dotJoined(parts) }

/// L'année d'une date du serveur (« 2019-03-01 » → « 2019 ») ; nil si elle est absente ou vide.
nonisolated func yearText(_ raw: String?) -> String? {
    raw.map { String($0.prefix(4)) }.nonBlank
}

// MARK: - Progression

/// La part écoulée (0…1) d'une position dans une durée ; 0 si la durée est nulle, négative ou
/// inconnue (jamais de division par zéro ni de NaN dans une barre de progression).
nonisolated func progressFraction(_ position: Double, of duration: Double) -> Double {
    guard duration > 0, duration.isFinite, position.isFinite else { return 0 }
    return min(max(position / duration, 0), 1)
}
