import Foundation
import Testing
@testable import RustMusic

/// Les textes chiffrés, à la française (portage de FormatTest.kt), et dans d'autres langues.
struct FormatTests {
    private let mb: Int64 = 1024 * 1024
    private let fr = Locale(identifier: "fr_FR")
    private let en = Locale(identifier: "en_US")
    private let de = Locale(identifier: "de_DE")

    @Test func leTempsSAfficheEnMinutesEtSecondes() {
        #expect(formatTime(0, locale: fr) == "0:00")
        #expect(formatTime(9.9, locale: fr) == "0:09")
        #expect(formatTime(231, locale: fr) == "3:51")
        #expect(formatTime(3599, locale: fr) == "59:59")
    }

    @Test func auDelaDUneHeureLesHeuresApparaissent() {
        #expect(formatTime(3600, locale: fr) == "1:00:00")
        #expect(formatTime(7384, locale: fr) == "2:03:04")
    }

    @Test func unTempsAbsentOuNegatifVautZero() {
        #expect(formatTime(nil, locale: fr) == "0:00")
        #expect(formatTime(-12, locale: fr) == "0:00")
    }

    @Test func uneLongueDureeSeDitEnMinutesPuisEnHeures() {
        #expect(formatLongDuration(30, locale: fr) == "0 min")
        #expect(formatLongDuration(42 * 60 + 59, locale: fr) == "42 min")
        #expect(formatLongDuration(3600, locale: fr) == "1 h 0 min")
        #expect(formatLongDuration(2 * 3600 + 15 * 60, locale: fr) == "2 h 15 min")
    }

    @Test func lInitialeGardeUnEmojiEntier() {
        #expect(firstGrapheme("🎧 Rock") == "🎧")
        #expect(firstGrapheme("  élise")?.uppercased() == "É")
        #expect(firstGrapheme("   ") == nil)
        #expect(firstGrapheme(nil) == nil)
    }

    @Test func unCompteurTraduitGroupeLesMilliers() {
        // Les textes au pluriel (« %lld titres ») groupent leur nombre comme `formatCount`
        #expect(String(localized: LocalizedStringResource("\(10_638) titres", locale: fr)) == "10\u{202F}638 titres")
        #expect(String(localized: LocalizedStringResource("\(Int64(1_234_567)) albums", locale: fr)) == "1\u{202F}234\u{202F}567 albums")
    }

    @Test func laDureeCompacteEtLaDureeEnJours() {
        #expect(formatLongDuration(42 * 60, compact: true, locale: fr) == "42 min")
        #expect(formatLongDuration(2 * 3600 + 5 * 60, compact: true, locale: fr) == "2 h 05")
        #expect(formatLongDuration(47 * 3600 + 59 * 60, days: true, locale: fr) == "47 h 59 min")
        #expect(formatLongDuration(76 * 3600 + 30 * 60, days: true, locale: fr) == "3 j 4 h")
    }

    @Test func lesMilliersSontSeparesParUneEspaceFine() {
        #expect(formatCount(999, locale: fr) == "999")
        #expect(formatCount(4_812, locale: fr) == "4\u{202F}812")
        #expect(formatCount(1_234_567, locale: fr) == "1\u{202F}234\u{202F}567")
        #expect(formatCount(Int64(0), locale: fr) == "0")
    }

    @Test func uneDecimaleAuPlusALaFrancaise() {
        #expect(decimal(44.1, locale: fr) == "44,1")
        #expect(decimal(48, locale: fr) == "48")
        #expect(decimal(11.025, locale: fr) == "11")
        #expect(decimal(2.8224, locale: fr) == "2,8")
    }

    @Test func laFrequenceEnKHzAbsenteSiInconnue() {
        #expect(formatKhz(44_100, locale: fr) == "44,1")
        #expect(formatKhz(96_000, locale: fr) == "96")
        #expect(formatKhz(0, locale: fr) == nil)
        #expect(formatKhz(nil, locale: fr) == nil)
    }

    @Test func leDebitEnKbitParSeconde() {
        #expect(kbps(320) == 320)
        #expect(kbps(1_411_200) == 1411)
        #expect(kbps(0) == nil)
        #expect(kbps(nil) == nil)
    }

    @Test func laTailleDUnFichierEnUnitesDecimales() {
        #expect(formatBytes(999, locale: fr) == "999 o")
        #expect(formatBytes(1_234_567, locale: fr) == "1,2 Mo")
        #expect(formatBytes(150_000_000, locale: fr) == "150 Mo")
        #expect(formatBytes(4_200_000_000, .file, locale: fr) == "4,2 Go")
    }

    @Test func laTailleDUnMorceauToujoursEnMo() {
        #expect(formatBytes(35_232_153, .megabytes, locale: fr) == "33,6 Mo")
    }

    @Test func laTailleDUnCache() {
        #expect(formatBytes(0, .cache, locale: fr) == "Vide")
        #expect(formatBytes(500, .cache, locale: fr) == "< 1 Mo")
        #expect(formatBytes(312 * mb, .cache, locale: fr) == "312 Mo")
        #expect(formatBytes(1536 * mb, .cache, locale: fr) == "1,5 Go")
    }

    @Test func laTailleDUneBibliotheque() {
        #expect(formatBytes(512 * mb, .library, locale: fr) == "512 Mo")
        #expect(formatBytes(950 * 1024 * mb, .library, locale: fr) == "950 Go")
        #expect(formatBytes(1229 * 1024 * mb, .library, locale: fr) == "1,2 To")
    }

    @Test func lesTaillesNeGroupentPasLesMilliers() {
        // Entre 1000 Mio et 1 Gio, un cache reste en Mo, sans séparateur (comme avant la traduction)
        #expect(formatBytes(1010 * mb, .cache, locale: fr) == "1010 Mo")
        #expect(formatBytes(1023 * 1024 * mb, .library, locale: fr) == "1023 Go")
    }

    @Test func uneLongueDureeGardeSesEspaces() {
        #expect(formatLongDuration(76 * 3600, days: true, locale: fr) == "3 j 4 h")
        #expect(formatLongDuration(1234 * 3600, locale: fr) == "1\u{202F}234 h 0 min")
    }

    // Les nombres suivent la langue et la région de l'iPhone

    @Test func lesNombresSuiventLaLocale() {
        #expect(formatCount(1_234_567, locale: en) == "1,234,567")
        #expect(formatCount(4_812, locale: de) == "4.812")
        #expect(decimal(44.1, locale: en) == "44.1")
        #expect(decimal(48, locale: en) == "48")
        #expect(formatKhz(88_200, locale: de) == "88,2")
    }

    @Test func leTempsSuitLaLocale() {
        #expect(formatTime(231, locale: en) == "3:51")
        #expect(formatTime(7384, locale: en) == "2:03:04")
        #expect(formatTime(9.9, locale: de) == "0:09")
    }

    @Test func lesTaillesSuiventLaLocale() {
        // Le nombre suit la locale ; l'unité vient du catalogue de traductions
        #expect(formatBytes(1_234_567, locale: en).hasPrefix("1.2 "))
        #expect(formatBytes(35_232_153, .megabytes, locale: de).hasPrefix("33,6"))
    }

    // Propres à iOS : la teinte et les initiales des pochettes de repli

    @Test func laTeinteEstCelleDeLAppAndroid() {
        // String.hashCode() de Java, modulo 360
        #expect(hueOf("Rock") == 341)
        #expect(hueOf("jazz") == 207)
        #expect(hueOf("Neon Tides") == 91)
    }

    @Test func lesInitialesDUnArtiste() {
        #expect(initialsOf("Neon Tides") == "NT")
        #expect(initialsOf("Björk") == "B")
        #expect(initialsOf("The Beatles") == "B")
        #expect(initialsOf("AC/DC") == "AD")
        #expect(initialsOf("!!!") == "")
    }

    @Test func lIconeDUnGenre() {
        #expect(genreIconName("Hard Rock") == "ph_lightning_duotone")
        #expect(genreIconName("Électronique") == "ph_waveform_duotone")
        #expect(genreIconName("Jazz vocal") == "ph_martini_duotone")
        #expect(genreIconName("Variété française") == "ph_microphone_duotone")
        #expect(genreIconName("Inconnu") == "ph_music_notes_duotone")
    }

    @Test func lesAvatarsProposesParLeServeur() {
        #expect(profilePresetIcon("preset:headphones") == "headphones")
        #expect(profilePresetIcon("preset:ph:vinyl-record-duotone") == "opticaldisc.fill")
        #expect(profilePresetIcon("/avatars/1.png") == nil)
        #expect(profilePresetIcon("preset:inconnu") == nil)
    }
}
