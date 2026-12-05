import Foundation
import Testing
@testable import RustMusic

/// Le catalogue de textes (Localizable.xcstrings) : pluriels français, et chaque langue présente.
@MainActor
struct LocalizationTests {
    /// Le paquet d'une langue de l'app (en.lproj…), pour lire ses textes quelle que soit celle du test.
    private func bundle(_ language: String) throws -> Bundle {
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        return try #require(Bundle(path: path))
    }

    @Test func `le français accorde au singulier pour 0 et 1`() throws {
        let fr = try bundle("fr")
        #expect(String(localized: "\(0) titres", bundle: fr) == "0 titre")
        #expect(String(localized: "\(1) titres", bundle: fr) == "1 titre")
        #expect(String(localized: "\(2) titres", bundle: fr) == "2 titres")
        #expect(String(localized: "\(1) appareils", bundle: fr) == "1 appareil")
    }

    @Test func `un pluriel avec un second argument garde les deux`() throws {
        let fr = try bundle("fr")
        let name = "Soirée"
        #expect(String(localized: "\(1) titres gardés dans « \(name) »", bundle: fr) == "1 titre gardé dans « Soirée »")
        #expect(String(localized: "\(3) titres gardés dans « \(name) »", bundle: fr) == "3 titres gardés dans « Soirée »")
    }

    @Test(arguments: ["fr", "en", "es", "de", "it"])
    func `chaque langue est livrée avec l'app`(language: String) throws {
        let b = try bundle(language)
        // Un texte de l'app, traduit (en français : le texte lui-même)
        let text = String(localized: "Bibliothèque", bundle: b)
        #expect(!text.isEmpty)
        if language != "fr" { #expect(text != "Bibliothèque") }
    }

    /// Les intitulés des mix arrivent en français du serveur : l'app les traduit par leur clé.
    @Test func `les ingrédients des mix sont traduits par leur clé`() throws {
        let fr = try bundle("fr")
        let en = try bundle("en")
        #expect(String(localized: "rule.field.track_number", bundle: fr) == "N° de piste")
        #expect(String(localized: "rule.field.track_number", bundle: en) == "Track number")
        #expect(String(localized: "rule.op.in_top_played", bundle: en) == "among the N most played")
        #expect(SmartField(key: "inconnu", kind: "text", label: "Venu du serveur").displayLabel == "Venu du serveur")
    }
}
