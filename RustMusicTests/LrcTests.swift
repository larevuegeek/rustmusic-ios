import Testing
@testable import RustMusic

struct LrcTests {
    @Test func `un horodatage donne l'instant en millisecondes`() {
        #expect(parseLrc("[01:23.45]Bonjour") == [LyricLine(timeMs: 83_450, text: "Bonjour")])
    }

    @Test func `les fractions d'un, deux ou trois chiffres et le séparateur deux-points`() {
        let lines = parseLrc("[00:01.5]a\n[00:02.25]b\n[00:03.125]c\n[00:04:50]d\n[00:05]e")
        #expect(lines.map(\.timeMs) == [1_500, 2_250, 3_125, 4_500, 5_000])
    }

    @Test func `plusieurs horodatages sur une ligne la répètent, le tout trié`() {
        let lines = parseLrc("[00:30.00][00:10.00]Refrain\n[00:20.00]Couplet")
        #expect(lines == [
            LyricLine(timeMs: 10_000, text: "Refrain"),
            LyricLine(timeMs: 20_000, text: "Couplet"),
            LyricLine(timeMs: 30_000, text: "Refrain"),
        ])
    }

    @Test func `les balises de mot sont retirées et le texte rogné`() {
        #expect(parseLrc("[00:01.00]  <00:01.00>Un <00:01.50>deux  ").map(\.text) == ["Un deux"])
    }

    @Test func `les métadonnées et le décalage ne sont pas des lignes`() {
        let lines = parseLrc("[ar:Artiste]\n[ti:Titre]\n[offset:+500]\n[00:01.00]Texte")
        #expect(lines == [LyricLine(timeMs: 1_000, text: "Texte")])
    }

    @Test func `une ligne horodatée vide est gardée, une ligne blanche ignorée`() {
        let lines = parseLrc("[00:01.00]Texte\n\n   \n[00:05.00]\n[00:06.00]Fin")
        #expect(lines == [LyricLine(timeMs: 1_000, text: "Texte"), LyricLine(timeMs: 5_000, text: ""), LyricLine(timeMs: 6_000, text: "Fin")])
    }

    @Test func `un texte sans horodatage ne donne rien`() {
        #expect(parseLrc("Paroles sans repères\nsur deux lignes").isEmpty)
        #expect(parseLrc("").isEmpty)
    }

    @Test func `les minutes au-delà de 59 et les crochets dans le texte`() {
        let lines = parseLrc("[123:04.00]Dans [le] texte")
        #expect(lines.count == 1)
        #expect(lines.first?.timeMs == Int64(123 * 60_000 + 4_000))
        #expect(lines.first?.text == "Dans [le] texte")
    }
}
