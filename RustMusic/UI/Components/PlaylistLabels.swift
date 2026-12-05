import Foundation

nonisolated extension Playlist {
    /// La nature d'une playlist : « Mix », « Playlist intelligente » ou « Playlist ».
    var kind: String {
        if isMix { return String(localized: "mix.one", defaultValue: "Mix", comment: "Nature d'une playlist, au singulier : un mix (sélection automatique de titres)") }
        if isSmart { return String(localized: "Playlist intelligente") }
        return String(localized: "Playlist", comment: "Nature d'une playlist : une playlist ordinaire")
    }

    /// Sous le nom d'une playlist : sa nature si elle se remplit seule, sinon son nombre de titres
    /// (« Vide » sans titre, ou « 0 titre » si `sayEmpty` est faux, comme à l'accueil).
    func subtitle(sayEmpty: Bool = true) -> String {
        if isMix || isSmart { return kind }
        if sayEmpty && trackCount == 0 { return String(localized: "Vide", comment: "Une playlist sans aucun titre") }
        return String(localized: "\(trackCount) titres")
    }

    /// Le symbole d'une playlist sans pochette : des étincelles pour une intelligente, une liste sinon.
    var fallbackIcon: String { isSmart ? "sparkles" : "music.note.list" }
}
