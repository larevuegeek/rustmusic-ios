import Foundation

// MARK: - Vos mix (playlists auto tirées chaque jour)

/// Une règle (« ingrédient ») : un champ, un opérateur, une valeur (texte, nombre, paire pour
/// « entre », rien pour « est vide »). Une règle peut aussi être un groupe (`match` + `rules`),
/// créé sur le bureau : l'éditeur du téléphone le garde tel quel.
nonisolated struct SmartRule: Codable, Sendable, Hashable {
    var field: String?
    var op: String?
    var value: JSONValue?
    var match: String?
    var rules: [SmartRule]?

    var isGroup: Bool { rules != nil }

    enum CodingKeys: String, CodingKey { case field, op, value, match, rules }

    init(field: String? = nil, op: String? = nil, value: JSONValue? = nil, match: String? = nil, rules: [SmartRule]? = nil) {
        self.field = field; self.op = op; self.value = value; self.match = match; self.rules = rules
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        field = c.o(.field); op = c.o(.op); value = c.o(.value); match = c.o(.match); rules = c.o(.rules)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(field, forKey: .field)
        try c.encodeIfPresent(op, forKey: .op)
        try c.encodeIfPresent(value, forKey: .value)
        try c.encodeIfPresent(match, forKey: .match)
        try c.encodeIfPresent(rules, forKey: .rules)
    }
}

/// Le tirage : combien de titres, dans quel ordre (« random » pour un mix).
nonisolated struct SmartLimit: Codable, Sendable, Hashable {
    var count: Int?
    var sort: String?
    var desc: Bool = false

    enum CodingKeys: String, CodingKey { case count, sort, desc }

    init(count: Int? = nil, sort: String? = nil, desc: Bool = false) { self.count = count; self.sort = sort; self.desc = desc }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        count = c.int(.count); sort = c.o(.sort); desc = c.v(.desc, false)
    }

    /// Comme `@EncodeDefault` côté Android : les champs nuls partent en `null`.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(count, forKey: .count)
        try c.encode(sort, forKey: .sort)
        try c.encode(desc, forKey: .desc)
    }
}

/// Les règles d'un mix : toutes (« all ») ou au moins une (« any »).
nonisolated struct SmartRules: Codable, Sendable, Hashable {
    var match: String = "all"
    var rules: [SmartRule] = []
    var limit: SmartLimit?

    enum CodingKeys: String, CodingKey { case match, rules, limit }

    init(match: String = "all", rules: [SmartRule] = [], limit: SmartLimit? = nil) {
        self.match = match; self.rules = rules; self.limit = limit
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        match = c.v(.match, "all"); rules = c.v(.rules, []); limit = c.o(.limit)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(match, forKey: .match)
        try c.encode(rules, forKey: .rules)
        try c.encodeIfPresent(limit, forKey: .limit)
    }
}

nonisolated struct SmartField: Decodable, Sendable, Hashable {
    var key: String
    var kind: String
    var label: String
    enum CodingKeys: String, CodingKey { case key, kind, label }
    init(key: String, kind: String, label: String) { self.key = key; self.kind = kind; self.label = label }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = c.v(.key, ""); kind = c.v(.kind, ""); label = c.v(.label, "")
    }
}

nonisolated struct SmartOperator: Decodable, Sendable, Hashable {
    var key: String
    var label: String
    var arity: Int
    enum CodingKeys: String, CodingKey { case key, label, arity }
    init(key: String, label: String, arity: Int = 1) { self.key = key; self.label = label; self.arity = arity }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = c.v(.key, ""); label = c.v(.label, ""); arity = c.int(.arity) ?? 1
    }
}

/// Les champs et opérateurs que comprend le serveur, avec leurs libellés.
nonisolated struct SmartVocabulary: Decodable, Sendable, Hashable {
    var fields: [SmartField] = []
    var operators: [String: [SmartOperator]] = [:]
    enum CodingKeys: String, CodingKey { case fields, operators }
    init(fields: [SmartField] = [], operators: [String: [SmartOperator]] = [:]) { self.fields = fields; self.operators = operators }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fields = c.v(.fields, []); operators = c.v(.operators, [:])
    }
}

nonisolated struct SmartRulesBody: Encodable, Sendable { var rules: SmartRules }

/// Une ligne de l'aperçu d'un mix : le serveur n'en donne qu'un résumé, le chemin suffit.
nonisolated struct SmartPreviewRow: Decodable, Sendable {
    var path: String
    enum CodingKeys: String, CodingKey { case path }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        path = c.v(.path, "")
    }
}

nonisolated struct SmartPlaylistRequest: Encodable, Sendable {
    var name: String
    var color: String
    var icon: String
    var rules: SmartRules
    var isMix: Bool = true
    enum CodingKeys: String, CodingKey { case name, color, icon, rules, isMix = "is_mix" }
}
