import Foundation

// Le catalogue des mix, partagé par l'accueil et l'onglet Mix.

nonisolated struct Mix: Hashable, Sendable, Identifiable {
    var kind: String
    var title: String
    var subtitle: String
    var tag: String
    var genre: String? = nil
    var decade: Int? = nil
    var hue: Double
    /// Pochettes à montrer sur la carte (4 pour une mosaïque).
    var covers: [String] = []
    /// Un de vos mix (« perso ») : sa playlist auto.
    var playlist: Int64? = nil
    /// Mix de genre : le nombre d'artistes du genre (le sous-titre, traduit, ne se relit pas).
    var artists: Int64? = nil

    /// Clé d'un mix : sa recette (type, genre, décennie).
    var key: String { "\(kind):\(genre ?? ""):\(decade.map(String.init) ?? ""):\(playlist.map(String.init) ?? "")" }
    var id: String { key }

    /// L'écran du mix.
    var route: MixRoute {
        MixRoute(kind: kind, title: title, subtitle: subtitle, genre: genre, hue: hue, decade: decade, playlist: playlist, artists: artists)
    }
}

nonisolated private func today() -> Int { Int(Date().timeIntervalSince1970 / 86_400) }

/// Les trois mix fixes : redécouvrir, Hi-Res, au hasard. L'onglet Mix étiquette le Hi-Res
/// « QUALITÉ STUDIO » ; l'accueil, « 24 BIT + ».
nonisolated let fixedMixes: [Mix] = [
    Mix(kind: "oublies", title: String(localized: "Redécouvrir", comment: "Nom d'un mix : des titres pas écoutés depuis longtemps"),
        subtitle: String(localized: "Des titres que vous n'avez pas écoutés depuis longtemps"),
        tag: String(localized: "OUBLIÉS", comment: "Étiquette en capitales du mix « Redécouvrir »"), hue: 195),
    Mix(kind: "hires", title: "Hi-Res", subtitle: String(localized: "Qualité studio, 24 bits et plus"), tag: "24 BIT +", hue: 40),
    Mix(kind: "hasard", title: String(localized: "Au hasard", comment: "Nom d'un mix : toute la bibliothèque mélangée"),
        subtitle: String(localized: "Toute votre bibliothèque, mélangée"),
        tag: String(localized: "ALÉATOIRE", comment: "Étiquette en capitales du mix « Au hasard »"), hue: 280),
]

extension Repository {
    /// Les trois mix fixes, avec les pochettes de leur tirage (gardé en cache pour la lecture).
    func featuredMixes() async -> [Mix] {
        async let a = (try? await mix(kind: fixedMixes[0].kind)) ?? []
        async let b = (try? await mix(kind: fixedMixes[1].kind)) ?? []
        async let c = (try? await mix(kind: fixedMixes[2].kind)) ?? []
        let draws = await [a, b, c]
        return zip(fixedMixes, draws).map { m, tracks in
            var seen = Set<String>()
            var copy = m
            copy.covers = Array(tracks.filter { seen.insert($0.albumId ?? $0.album ?? "").inserted }.compactMap(\.thumbnailPath).prefix(4))
            return copy
        }
    }
}

/// Pochettes des albums d'un genre, tirées au sort chaque jour.
nonisolated func genreCovers(albums: [Album], genre: String, count: Int = 4) -> [String] {
    dailyCovers(albums.filter { !$0.participation && $0.genre.map(genreKey) == genreKey(genre) }, genre: genre, count: count)
}

/// Un mix par genre assez fourni, pochettes comprises. Les albums sont rangés par genre une seule
/// fois (et non relus pour chaque genre : des milliers d'albums, des dizaines de genres).
nonisolated func genreMixes(genres: [GenreMix], albums: [Album]) -> [Mix] {
    let byGenre = Dictionary(grouping: albums.filter { !$0.participation && $0.genre != nil }) { genreKey($0.genre!) }
    return genres.filter { $0.tracks >= 10 }.map { g in
        Mix(kind: "genre", title: g.name, subtitle: [String(localized: "\(g.tracks) titres"), String(localized: "\(g.artists) artistes")].joined(separator: " · "),
            tag: String(localized: "GENRE", comment: "Étiquette en capitales d'un mix de genre musical"),
            genre: g.name, hue: hueOf(g.name), covers: dailyCovers(byGenre[genreKey(g.name)] ?? [], genre: g.name, count: 4), artists: g.artists)
    }
}

/// Un genre sans distinction de casse (« Jazz » = « jazz »), comme `caseInsensitiveCompare`.
nonisolated private func genreKey(_ genre: String) -> String {
    genre.folding(options: .caseInsensitive, locale: nil)
}

/// `count` pochettes distinctes des albums d'un genre, tirées au sort chaque jour.
nonisolated private func dailyCovers(_ albums: [Album], genre: String, count: Int) -> [String] {
    let covers = albums.compactMap(\.cover).uniqued()
    var rng = SeededRandom(seed: UInt64(bitPattern: Int64(today() &+ Int(javaHashCode(genre.lowercased())))))
    return Array(covers.shuffled(using: &rng).prefix(count))
}

/// Les deux mix de genre du jour (ils tournent chaque jour).
nonisolated func dailyGenreMixes(_ all: [Mix]) -> [Mix] {
    let usable = Array(all.prefix(8))
    if usable.isEmpty { return [] }
    return (0..<min(2, usable.count)).map { i in
        var m = usable[(today() + i) % usable.count]
        // « Mix du jour · 14 artistes » : le nombre de titres laisse la place
        m.subtitle = [String(localized: "Mix du jour"), m.artists.map { String(localized: "\($0) artistes") } ?? m.subtitle]
            .joined(separator: " · ")
        return m
    }
}

/// Un mix par décennie qui compte au moins quelques albums.
nonisolated func decadeMixes(albums: [Album]) -> [Mix] {
    let dated = albums.filter { !$0.participation && (1900...2100).contains($0.year ?? 0) }
    let groups = Dictionary(grouping: dated) { ($0.year ?? 0) / 10 * 10 }.filter { $0.value.count >= 5 }
    return groups.sorted { $0.key > $1.key }.map { decade, list in
        // « Années 60 », mais « Années 1900 » (pas « Années 0 ») et « Années 2000 ». Les années en
        // texte : un entier se grouperait (« 2 010 »)
        let label = String(localized: "Années \(String((1910...1999).contains(decade) ? decade % 100 : decade))",
                           comment: "Une décennie : « Années 60 », « Années 2010 »")
        var rng = SeededRandom(seed: UInt64(today() + decade))
        let covers = list.compactMap(\.cover).uniqued().shuffled(using: &rng)
        return Mix(kind: "decennie", title: label, subtitle: String(localized: "\(list.count) albums de \(String(decade)) à \(String(decade + 9))", comment: "Des années : « 6 albums de 2010 à 2019 »"), tag: "\(decade)",
                   decade: decade, hue: Double(decade * 7 % 360), covers: Array(covers.prefix(4)))
    }
}

