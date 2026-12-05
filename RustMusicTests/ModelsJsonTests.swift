import Foundation
import Testing
@testable import RustMusic

struct ModelsJsonTests {
    private let trackJson = """
        {"id":"t1","path":"/music/Miles/Kind of Blue/01.flac","title":"So What","artist":"Miles Davis",
         "album":"Kind of Blue","track_number":1,"disc_number":null,"duration":562.3,"bits_per_sample":24,
         "sample_rate":96000,"audio_format":"flac","play_count":12,"favorite":true,
         "champ_inconnu":{"le":"serveur peut en ajouter"}}
        """

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try AppJSON.decode(type, from: Data(json.utf8))
    }

    @Test func `un morceau du serveur se lit, champs inconnus et nuls compris`() throws {
        let t = try decode(Track.self, trackJson)
        #expect(t.title == "So What")
        #expect(t.trackNumber == 1)
        // null sur un champ non optionnel : la valeur par défaut
        #expect(t.discNumber == 1)
        #expect(t.bitsPerSample == 24)
        #expect(t.favorite)
        #expect(t.isAvailable)
        #expect(t.albumArtist == nil)
    }

    @Test func `une enveloppe valide se déballe`() throws {
        let env = try decode(Envelope<[Track]>.self, #"{"valid":true,"data":[\#(trackJson)]}"#)
        #expect(try env.unwrap().map(\.id) == ["t1"])
    }

    @Test func `une enveloppe refusée donne le message du serveur`() throws {
        let env = try decode(Envelope<Track>.self, #"{"valid":false,"errors":{"login":"Identifiants invalides"}}"#)
        #expect(throws: ApiError.self) { try env.unwrap() }
        do { _ = try env.unwrap() } catch { #expect(error.readable == "Identifiants invalides") }
        do { try env.requireValid() } catch { #expect(error.readable == "Identifiants invalides") }
    }

    @Test func `une enveloppe valide mais vide`() throws {
        let env = try decode(Envelope<Track>.self, #"{"valid":true,"data":null}"#)
        do { _ = try env.unwrap(); Issue.record("aurait dû échouer") } catch { #expect(error.readable == "Réponse vide") }
        try env.requireValid() // une écriture n'attend rien : pas d'erreur
    }

    @Test func `les erreurs se disent en français`() {
        #expect(ApiError.http(401).readable == "Session expirée, reconnectez-vous")
        #expect(ApiError.http(404).readable == "Introuvable")
        #expect(ApiError.http(500).readable == "Erreur du serveur (500)")
        #expect(URLError(.timedOut).readable == "Serveur injoignable. Vérifiez votre connexion.")
        #expect(ApiError.server("Refusé").readable == "Refusé")
    }

    @Test func `les règles d'un mix s'envoient au format du serveur`() throws {
        let rules = SmartRules(match: "any", rules: [
            SmartRule(field: "genre", op: "is", value: .string("Jazz")),
            SmartRule(field: "year", op: "between", value: .array([.string("1950"), .string("1969")])),
        ], limit: SmartLimit(count: 50, sort: "random"))
        let data = try AppJSON.encode(SmartRulesBody(rules: rules))
        let json = try decode(JSONValue.self, String(decoding: data, as: UTF8.self))["rules"]
        #expect(json?["match"]?.stringValue == "any")
        if case .object(let first)? = json?["rules"]?.arrayValue?.first {
            #expect(Set(first.keys) == ["field", "op", "value"]) // pas de « match » ni « rules » nuls
        } else {
            Issue.record("règle absente")
        }
        #expect(json?["limit"] == .object(["count": .number(50), "sort": .string("random"), "desc": .bool(false)]))
        // Et ça se relit à l'identique
        let back = try decode(SmartRules.self, String(decoding: try AppJSON.encode(rules), as: UTF8.self))
        #expect(back == rules)
    }

    @Test func `un groupe de règles venu du bureau est reconnu`() throws {
        let r = try decode(SmartRule.self, #"{"match":"all","rules":[{"field":"genre","op":"is","value":"Rock"}]}"#)
        #expect(r.isGroup)
        #expect(!SmartRule(field: "genre", op: "is", value: .string("Rock")).isGroup)
    }

    @Test func `une adresse sans schéma essaie https puis http`() {
        #expect(ApiClient.normalizeCandidates("musique.local") == ["https://musique.local", "http://musique.local:3000", "http://musique.local"])
        #expect(ApiClient.normalizeCandidates("192.168.1.2:8080/") == ["http://192.168.1.2:8080", "https://192.168.1.2:8080"])
        #expect(ApiClient.normalizeCandidates(" https://a.b/ ") == ["https://a.b"])
    }
}
