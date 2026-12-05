import Foundation

// La logique de l'éditeur de mix (testée dans MixLogicTests) : les ingrédients, leur traduction
// en règles pour le serveur, le brouillon en cours et les textes de l'aperçu.

/// Tailles de tirage proposées.
nonisolated let mixSizes = [30, 50, 100]

/// « Tous » : un tirage d'origine sans nombre de titres.
nonisolated let mixAllTracks = 0

/// Les champs, rangés comme on y pense : la musique, vos écoutes, le son, le fichier. Les titres
/// sont affichés (traduits) ; les clés sont celles du serveur.
nonisolated let mixFieldGroups: [(title: String, keys: [String])] = [
    (String(localized: "Musique", comment: "Thème du menu des champs de l'éditeur de mix"), ["genre", "artist", "album_artist", "album", "title", "year"]),
    (String(localized: "Vos écoutes", comment: "Thème du menu des champs de l'éditeur de mix"), ["favorite", "rating", "play_count", "last_played_at", "created_at"]),
    (String(localized: "Son", comment: "Thème du menu des champs de l'éditeur de mix : format, résolution, débit (le son, pas un titre)"), ["audio_format", "bits_per_sample", "sample_rate", "bitrate", "channels", "extension"]),
    (String(localized: "Fichier", comment: "Thème du menu des champs de l'éditeur de mix"), ["duration", "track_number", "disc_number", "file_size", "filename", "path", "is_available"]),
]

/// Un ingrédient en cours d'édition ; un groupe venu du bureau reste tel quel (`raw`).
/// `id` ne sert qu'à l'écran (lignes stables quand on en retire une) : deux ingrédients sont
/// égaux quand leur contenu l'est.
nonisolated struct Ingredient: Hashable, Sendable, Identifiable {
    var id = UUID()
    var field: String
    var op: String
    var a: String = ""
    var b: String = ""
    var raw: SmartRule?

    init(_ field: String, _ op: String, _ a: String = "", _ b: String = "", raw: SmartRule? = nil) {
        self.field = field
        self.op = op
        self.a = a
        self.b = b
        self.raw = raw
    }

    static func == (l: Ingredient, r: Ingredient) -> Bool {
        l.field == r.field && l.op == r.op && l.a == r.a && l.b == r.b && l.raw == r.raw
    }

    func hash(into h: inout Hasher) {
        h.combine(field); h.combine(op); h.combine(a); h.combine(b); h.combine(raw)
    }
}

nonisolated extension SmartRule {
    func toIngredient() -> Ingredient {
        guard !isGroup, let field, let op else { return Ingredient("", "", raw: self) }
        switch value {
        case .array(let list):
            return Ingredient(field, op, list.first?.stringValue ?? "", list.dropFirst().first?.stringValue ?? "")
        case .some(let v):
            return Ingredient(field, op, v.stringValue ?? "")
        case nil:
            return Ingredient(field, op)
        }
    }
}

nonisolated extension SmartVocabulary {
    func field(_ key: String) -> SmartField? { fields.first { $0.key == key } }

    /// Les opérateurs du type du champ ; un champ inconnu est traité comme du texte.
    func operators(_ field: String) -> [SmartOperator] { operators[self.field(field)?.kind ?? "text"] ?? [] }

    func smartOperator(_ field: String, _ op: String) -> SmartOperator? { operators(field).first { $0.key == op } }
}

/// Un thème du menu des champs (« Musique », « Son »…) et ses champs.
nonisolated struct MixFieldGroup: Hashable, Sendable {
    var title: String
    var fields: [SmartField]
}

nonisolated extension SmartVocabulary {
    /// Les champs du serveur rangés par thème (`mixFieldGroups`), ceux qu'on ne connaît pas dans
    /// « Autres » ; sans les thèmes vides. À calculer une fois par vocabulaire.
    var fieldGroups: [MixFieldGroup] {
        let known = Set(mixFieldGroups.flatMap(\.keys))
        let groups = mixFieldGroups.map { MixFieldGroup(title: $0.title, fields: $0.keys.compactMap { field($0) }) }
            + [MixFieldGroup(title: String(localized: "Autres", comment: "Thème du menu des champs de l'éditeur de mix : les champs non classés"), fields: fields.filter { !known.contains($0.key) })]
        return groups.filter { !$0.fields.isEmpty }
    }
}

/// Les ingrédients complets, en règles pour le serveur (comme le bureau : les vides sont ignorés).
/// `limit` : le tirage, tel quel (celui d'origine, éventuellement sans nombre).
nonisolated func rulesOf(_ list: [Ingredient], vocab: SmartVocabulary, match: String, limit: SmartLimit?) -> SmartRules {
    let rules = list.compactMap { ing -> SmartRule? in
        if let raw = ing.raw { return raw }
        let a = ing.a.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = ing.b.trimmingCharacters(in: .whitespacesAndNewlines)
        switch vocab.smartOperator(ing.field, ing.op)?.arity ?? 1 {
        case 0: return SmartRule(field: ing.field, op: ing.op)
        case 2: return a.isEmpty || b.isEmpty ? nil : SmartRule(field: ing.field, op: ing.op, value: .array([.string(a), .string(b)]))
        default: return a.isEmpty ? nil : SmartRule(field: ing.field, op: ing.op, value: .string(a))
        }
    }
    return SmartRules(match: match, rules: rules, limit: limit)
}

/// Les mêmes, avec par défaut un tirage au hasard de `size` titres.
nonisolated func rulesOf(_ list: [Ingredient], vocab: SmartVocabulary, match: String, size: Int) -> SmartRules {
    rulesOf(list, vocab: vocab, match: match, limit: SmartLimit(count: size, sort: "random", desc: false))
}

/// Ce que l'éditeur de mix est en train de composer : un nom, des ingrédients, « tous » ou « au
/// moins un », la taille du tirage. `original` : les règles du mix modifié.
nonisolated struct MixDraft: Hashable, Sendable {
    var name = ""
    var match = "all"
    var size = 50
    var ingredients: [Ingredient] = [Ingredient("genre", "contains")]
    var original: SmartRules?

    init() {}

    /// Un mix existant (ou nouveau, `rules` nil) à modifier.
    init(name: String, rules: SmartRules?) {
        self.name = name
        original = rules
        match = rules?.match ?? "all"
        // La taille d'origine, même hors des choix proposés (un mix de 25 ou 200 titres du bureau)
        size = rules.map { $0.limit?.count ?? mixAllTracks } ?? 50
        let list = rules?.rules.map { $0.toIngredient() } ?? []
        ingredients = list.isEmpty ? [Ingredient("genre", "contains")] : list
    }

    var originalSize: Int? { original.map { $0.limit?.count ?? mixAllTracks } }

    /// Les tailles proposées : la taille d'origine reste dans la liste.
    var sizes: [Int] { Array(Set(mixSizes + [originalSize].compactMap { $0 })).sorted() }

    /// Les règles à envoyer. Tant que la taille d'origine est choisie, le tirage d'origine (nombre,
    /// tri et ordre) est renvoyé tel quel.
    func rules(_ vocab: SmartVocabulary) -> SmartRules {
        if let original, size == originalSize {
            return rulesOf(ingredients, vocab: vocab, match: match, limit: original.limit)
        }
        return rulesOf(ingredients, vocab: vocab, match: match, size: size)
    }

    /// Ce qui empêche d'enregistrer, s'il y a quelque chose.
    func problem(_ rules: SmartRules) -> String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return String(localized: "Donnez un nom au mix") }
        if rules.rules.isEmpty { return String(localized: "Ajoutez au moins un ingrédient complet") }
        return nil
    }

    /// Change le champ d'un ingrédient : son opérateur est gardé si le nouveau champ le connaît,
    /// sinon le premier du champ.
    mutating func pick(field key: String, for id: UUID, vocab: SmartVocabulary) {
        guard let i = ingredients.firstIndex(where: { $0.id == id }) else { return }
        let ops = vocab.operators(key)
        let current = ingredients[i]
        ingredients[i].field = key
        ingredients[i].op = ops.first { $0.key == current.op }?.key ?? ops.first?.key ?? "is"
    }

    /// Change l'opérateur : la seconde borne ne reste que pour un opérateur à deux valeurs.
    mutating func pick(op: SmartOperator, for id: UUID) {
        guard let i = ingredients.firstIndex(where: { $0.id == id }) else { return }
        ingredients[i].op = op.key
        if op.arity != 2 { ingredients[i].b = "" }
    }
}

/// Le titre de l'aperçu : combien de titres suivent les ingrédients.
nonisolated func mixPreviewHeadline(hasRules: Bool, count: Int64?) -> String {
    guard hasRules else { return String(localized: "Complétez un ingrédient") }
    guard let count else { return "…" }
    if count == 0 { return String(localized: "Aucun titre ne suit ces ingrédients pour l'instant.") }
    return String(localized: "\(count) titres suivent ces ingrédients", comment: "Aperçu de l'éditeur de mix : %lld titres correspondent aux règles")
}

/// « 50 tirés au hasard chaque jour » (au plus le nombre de titres qui suivent).
nonisolated func mixDrawLine(size: Int, count: Int64) -> String {
    let drawn = size == mixAllTracks ? count : min(Int64(size), count)
    return String(localized: "\(drawn) tirés au hasard chaque jour", comment: "Aperçu de l'éditeur de mix : %lld titres tirés chaque jour parmi ceux qui suivent les règles")
}
