import Foundation
import Testing
@testable import RustMusic

/// La logique des mix : l'éditeur d'ingrédients, l'aperçu d'un tirage et le catalogue (portage de
/// MixLogicTest.kt).
struct MixLogicTests {
    private let vocab = SmartVocabulary(
        fields: [SmartField(key: "genre", kind: "text", label: "Genre"), SmartField(key: "year", kind: "number", label: "Année"),
                 SmartField(key: "favorite", kind: "bool", label: "Aimé")],
        operators: [
            "text": [SmartOperator(key: "is", label: "est"), SmartOperator(key: "contains", label: "contient")],
            "number": [SmartOperator(key: "is", label: "est"), SmartOperator(key: "between", label: "entre", arity: 2)],
            "bool": [SmartOperator(key: "true", label: "oui", arity: 0)],
        ]
    )

    private func track(_ id: String, artist: String? = nil, duration: Double? = nil, thumbnail: String? = nil) -> Track {
        Track(id: id, path: "/music/\(id).flac", title: "Titre \(id)", artist: artist, duration: duration, thumbnailPath: thumbnail)
    }

    private func album(_ id: String, _ year: Int?, genre: String? = nil, participation: Bool = false) throws -> Album {
        var json: [String: Any] = ["id": id, "library_id": 1, "title": "Album \(id)", "participation": participation, "cover_url": "cover-\(id).jpg"]
        json["year"] = year
        json["genre"] = genre
        return try JSONDecoder().decode(Album.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func genre(_ name: String, tracks: Int, artists: Int) throws -> GenreMix {
        let json: [String: Any] = ["nom": name, "titres": tracks, "artistes": artists]
        return try JSONDecoder().decode(GenreMix.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func `les ingrédients deviennent des règles, les incomplets sont ignorés`() {
        let rules = rulesOf(
            [
                Ingredient("genre", "is", " Jazz "),
                Ingredient("genre", "contains", ""),          // vide : ignoré
                Ingredient("year", "between", "1950", "1969"),
                Ingredient("year", "between", "1950", ""),    // borne manquante : ignoré
                Ingredient("favorite", "true"),               // sans valeur
            ],
            vocab: vocab, match: "all", size: 50
        )
        #expect(rules.match == "all")
        #expect(rules.limit == SmartLimit(count: 50, sort: "random", desc: false))
        #expect(rules.rules == [
            SmartRule(field: "genre", op: "is", value: .string("Jazz")),
            SmartRule(field: "year", op: "between", value: .array([.string("1950"), .string("1969")])),
            SmartRule(field: "favorite", op: "true"),
        ])
    }

    @Test func `un groupe venu du bureau passe tel quel`() {
        let group = SmartRule(match: "any", rules: [SmartRule(field: "genre", op: "is", value: .string("Rock"))])
        let ing = group.toIngredient()
        #expect(ing.raw == group)
        #expect(rulesOf([ing], vocab: vocab, match: "any", size: 30).rules == [group])
    }

    @Test func `une règle se relit en ingrédient, aller et retour`() {
        let list = [
            SmartRule(field: "genre", op: "is", value: .string("Jazz")),
            SmartRule(field: "year", op: "between", value: .array([.string("1950"), .string("1969")])),
            SmartRule(field: "favorite", op: "true"),
        ]
        let ings = list.map { $0.toIngredient() }
        #expect(ings[1] == Ingredient("year", "between", "1950", "1969"))
        #expect(rulesOf(ings, vocab: vocab, match: "all", size: 100).rules == list)
    }

    @Test func `le vocabulaire donne les opérateurs du type du champ`() {
        #expect(vocab.operators("year").map(\.key) == ["is", "between"])
        #expect(vocab.smartOperator("year", "between")?.arity == 2)
        // Champ inconnu : traité comme du texte
        #expect(vocab.operators("inconnu").map(\.key) == ["is", "contains"])
    }

    @Test func `l'aperçu d'un tirage`() {
        let tracks = [
            track("1", artist: "Miles Davis", duration: 600, thumbnail: "a"),
            track("2", artist: "Miles Davis", duration: 600, thumbnail: "a"),
            track("3", artist: "Bill Evans", duration: 600, thumbnail: "b"),
            track("4", artist: "Coltrane", duration: 600, thumbnail: "c"),
            track("5", artist: "Abbey Lincoln", duration: 600, thumbnail: "d"),
            track("6", artist: " ", duration: 600, thumbnail: "e"),
        ]
        let p = mixPreview(tracks)
        #expect(p.covers == ["a", "b", "c", "d"])
        // Le plus présent d'abord, puis par ordre alphabétique
        #expect(p.artists == "Miles Davis, Abbey Lincoln, Bill Evans et d'autres")
        #expect(p.meta == "6 titres · 1 h 0 min")
        #expect(mixPreview([track("1", artist: "Coltrane")]).artists == "Coltrane")
    }

    @Test func `un mix par décennie assez fournie, la plus récente d'abord`() throws {
        let albums = try (1...5).map { try album("s\($0)", 1960 + $0) }
            + (1...6).map { try album("n\($0)", 2010 + $0 % 10) }
            + (1...4).map { try album("e\($0)", 1985) }                          // trop peu
            + (1...5).map { try album("p\($0)", 1975, participation: true) }     // participations : ignorées
            + [album("x", nil), album("y", 3000)]
        let mixes = decadeMixes(albums: albums)
        #expect(mixes.map(\.title) == ["Années 2010", "Années 60"])
        #expect(mixes[0].decade == 2010)
        #expect(mixes[0].subtitle == "6 albums de 2010 à 2019")
        #expect(mixes[0].covers.count == 4)
    }

    @Test func `un mix par genre seulement à partir de 10 titres`() throws {
        let albums = try [album("1", 2000, genre: "Jazz"), album("2", 2001, genre: "jazz"), album("3", 2002, genre: "Rock")]
        let mixes = genreMixes(genres: [try genre("Jazz", tracks: 40, artists: 6), try genre("Polka", tracks: 3, artists: 1)], albums: albums)
        #expect(mixes.map(\.title) == ["Jazz"])
        #expect(mixes[0].subtitle == "40 titres · 6 artistes")
        #expect(Set(mixes[0].covers) == ["cover-1.jpg", "cover-2.jpg"])
    }

    @Test func `deux mix de genre par jour, pris parmi les huit premiers`() {
        let all = (1...12).map { Mix(kind: "genre", title: "G\($0)", subtitle: "\($0) titres · 2 artistes", tag: "GENRE", genre: "G\($0)", hue: 0, artists: 2) }
        let daily = dailyGenreMixes(all)
        #expect(daily.count == 2)
        #expect(daily.allSatisfy { m in all.prefix(8).contains { $0.genre == m.genre } })
        #expect(daily.allSatisfy { $0.subtitle == "Mix du jour · 2 artistes" })
        #expect(dailyGenreMixes([]).isEmpty)
    }

    // MARK: - L'éditeur (propre à iOS : la logique de l'écran, sortie de la vue)

    @Test func `un nouveau mix part d'un ingrédient genre, 50 titres au hasard`() {
        let draft = MixDraft(name: "", rules: nil)
        #expect(draft.ingredients == [Ingredient("genre", "contains")])
        #expect(draft.size == 50)
        #expect(draft.sizes == [30, 50, 100])
        #expect(draft.rules(vocab).limit == SmartLimit(count: 50, sort: "random", desc: false))
        // L'ingrédient est vide : rien à envoyer, et le nom manque d'abord
        #expect(draft.rules(vocab).rules.isEmpty)
        #expect(draft.problem(draft.rules(vocab)) == "Donnez un nom au mix")
    }

    @Test func `la taille et le tirage d'origine restent tant qu'on ne change pas la taille`() {
        let original = SmartRules(match: "any", rules: [SmartRule(field: "genre", op: "is", value: .string("Jazz"))],
                                  limit: SmartLimit(count: 25, sort: "play_count", desc: true))
        var draft = MixDraft(name: "Jazz", rules: original)
        #expect(draft.match == "any")
        #expect(draft.size == 25)
        #expect(draft.sizes == [25, 30, 50, 100])
        #expect(draft.rules(vocab) == original)
        #expect(draft.problem(draft.rules(vocab)) == nil)
        draft.size = 100
        #expect(draft.rules(vocab).limit == SmartLimit(count: 100, sort: "random", desc: false))
    }

    @Test func `un mix d'origine sans nombre de titres se propose en « Tous »`() {
        let original = SmartRules(rules: [SmartRule(field: "favorite", op: "true")], limit: nil)
        let draft = MixDraft(name: "Aimés", rules: original)
        #expect(draft.size == mixAllTracks)
        #expect(draft.sizes.first == mixAllTracks)
        #expect(draft.rules(vocab).limit == nil)
        #expect(mixDrawLine(size: mixAllTracks, count: 420) == "420 tirés au hasard chaque jour")
        #expect(mixDrawLine(size: 50, count: 12) == "12 tirés au hasard chaque jour")
    }

    @Test func `changer de champ garde l'opérateur s'il existe, changer d'opérateur vide la seconde borne`() {
        var draft = MixDraft(name: "x", rules: SmartRules(rules: [SmartRule(field: "year", op: "between", value: .array([.string("1950"), .string("1969")]))]))
        let id = draft.ingredients[0].id
        draft.pick(op: SmartOperator(key: "is", label: "est"), for: id)
        #expect(draft.ingredients[0] == Ingredient("year", "is", "1950", ""))
        draft.pick(field: "genre", for: id, vocab: vocab)
        #expect(draft.ingredients[0].op == "is")
        draft.pick(field: "favorite", for: id, vocab: vocab)
        #expect(draft.ingredients[0].op == "true")
    }

    @Test func `le titre de l'aperçu`() {
        #expect(mixPreviewHeadline(hasRules: false, count: 3) == "Complétez un ingrédient")
        #expect(mixPreviewHeadline(hasRules: true, count: nil) == "…")
        #expect(mixPreviewHeadline(hasRules: true, count: 0) == "Aucun titre ne suit ces ingrédients pour l'instant.")
        #expect(mixPreviewHeadline(hasRules: true, count: 1) == "1 titre suit ces ingrédients")
        #expect(mixPreviewHeadline(hasRules: true, count: 42) == "42 titres suivent ces ingrédients")
    }
}
