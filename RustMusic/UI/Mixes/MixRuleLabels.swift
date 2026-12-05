import Foundation

/// Les intitulés des champs et des opérateurs des mix, dans la langue de l'app.
///
/// RustMusic Server les donne toujours en français : comme son interface web, on les traduit par
/// leur clé, et l'on garde le sien pour une clé inconnue (un serveur plus récent que l'app).
nonisolated extension SmartField {
    var displayLabel: String { MixRuleLabels.field(key) ?? label }
}

nonisolated extension SmartOperator {
    var displayLabel: String { MixRuleLabels.op(key) ?? label }
}

private nonisolated enum MixRuleLabels {
    static func field(_ key: String) -> String? {
        switch key {
        case "title": String(localized: "rule.field.title", defaultValue: "Titre", comment: "Mix : champ d'un ingrédient")
        case "artist": String(localized: "rule.field.artist", defaultValue: "Artiste", comment: "Mix : champ d'un ingrédient")
        case "album": String(localized: "rule.field.album", defaultValue: "Album", comment: "Mix : champ d'un ingrédient")
        case "album_artist": String(localized: "rule.field.album_artist", defaultValue: "Artiste d'album", comment: "Mix : champ d'un ingrédient")
        case "genre": String(localized: "rule.field.genre", defaultValue: "Genre", comment: "Mix : champ d'un ingrédient")
        case "year": String(localized: "rule.field.year", defaultValue: "Année", comment: "Mix : champ d'un ingrédient")
        case "audio_format": String(localized: "rule.field.audio_format", defaultValue: "Format", comment: "Mix : champ d'un ingrédient")
        case "extension": String(localized: "rule.field.extension", defaultValue: "Extension", comment: "Mix : champ d'un ingrédient")
        case "filename": String(localized: "rule.field.filename", defaultValue: "Nom de fichier", comment: "Mix : champ d'un ingrédient")
        case "path": String(localized: "rule.field.path", defaultValue: "Chemin", comment: "Mix : champ d'un ingrédient")
        case "duration": String(localized: "rule.field.duration", defaultValue: "Durée (s)", comment: "Mix : champ d'un ingrédient")
        case "rating": String(localized: "rule.field.rating", defaultValue: "Notation", comment: "Mix : champ d'un ingrédient")
        case "play_count": String(localized: "rule.field.play_count", defaultValue: "Écoutes", comment: "Mix : champ d'un ingrédient")
        case "track_number": String(localized: "rule.field.track_number", defaultValue: "N° de piste", comment: "Mix : champ d'un ingrédient")
        case "disc_number": String(localized: "rule.field.disc_number", defaultValue: "N° de disque", comment: "Mix : champ d'un ingrédient")
        case "bitrate": String(localized: "rule.field.bitrate", defaultValue: "Débit", comment: "Mix : champ d'un ingrédient")
        case "sample_rate": String(localized: "rule.field.sample_rate", defaultValue: "Fréquence", comment: "Mix : champ d'un ingrédient")
        case "bits_per_sample": String(localized: "rule.field.bits_per_sample", defaultValue: "Bits", comment: "Mix : champ d'un ingrédient")
        case "channels": String(localized: "rule.field.channels", defaultValue: "Canaux", comment: "Mix : champ d'un ingrédient")
        case "file_size": String(localized: "rule.field.file_size", defaultValue: "Taille", comment: "Mix : champ d'un ingrédient")
        case "created_at": String(localized: "rule.field.created_at", defaultValue: "Date d'ajout", comment: "Mix : champ d'un ingrédient")
        case "last_played_at": String(localized: "rule.field.last_played_at", defaultValue: "Dernière écoute", comment: "Mix : champ d'un ingrédient")
        case "favorite": String(localized: "rule.field.favorite", defaultValue: "Favori", comment: "Mix : champ d'un ingrédient")
        case "is_available": String(localized: "rule.field.is_available", defaultValue: "Fichier présent", comment: "Mix : champ d'un ingrédient")
        default: nil
        }
    }

    static func op(_ key: String) -> String? {
        switch key {
        case "contains": String(localized: "rule.op.contains", defaultValue: "contient", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "not_contains": String(localized: "rule.op.not_contains", defaultValue: "ne contient pas", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "is": String(localized: "rule.op.is", defaultValue: "est", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "is_not": String(localized: "rule.op.is_not", defaultValue: "n'est pas", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "starts_with": String(localized: "rule.op.starts_with", defaultValue: "commence par", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "ends_with": String(localized: "rule.op.ends_with", defaultValue: "finit par", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "is_empty": String(localized: "rule.op.is_empty", defaultValue: "est vide", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "is_not_empty": String(localized: "rule.op.is_not_empty", defaultValue: "n'est pas vide", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "eq": String(localized: "rule.op.eq", defaultValue: "égal à", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "neq": String(localized: "rule.op.neq", defaultValue: "différent de", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "gt": String(localized: "rule.op.gt", defaultValue: "supérieur à", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "gte": String(localized: "rule.op.gte", defaultValue: "au moins", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "lt": String(localized: "rule.op.lt", defaultValue: "inférieur à", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "lte": String(localized: "rule.op.lte", defaultValue: "au plus", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "between": String(localized: "rule.op.between", defaultValue: "entre", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "before": String(localized: "rule.op.before", defaultValue: "avant le", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "after": String(localized: "rule.op.after", defaultValue: "après le", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "in_last": String(localized: "rule.op.in_last", defaultValue: "dans les N derniers jours", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "not_in_last": String(localized: "rule.op.not_in_last", defaultValue: "pas depuis N jours", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "is_true": String(localized: "rule.op.is_true", defaultValue: "est vrai", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "is_false": String(localized: "rule.op.is_false", defaultValue: "est faux", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        case "in_top_played": String(localized: "rule.op.in_top_played", defaultValue: "parmi les N plus écoutés", comment: "Mix : condition d'un ingrédient (« Titre » contient…)")
        default: nil
        }
    }
}
