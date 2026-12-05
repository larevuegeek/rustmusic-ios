import Foundation
import Testing
@testable import RustMusic

/// Logique des pages de détail et du lecteur : paroles synchronisées, minuterie, clés de listes,
/// disques et sortie d'un album, genres d'un artiste.
struct DetailScreensTests {
    private func track(_ id: String, disc: Int = 1, genre: String? = nil, tags: String? = nil) -> Track {
        Track(id: id, path: "/music/\(id).flac", title: id, genre: genre, discNumber: disc, tags: tags)
    }

    // MARK: Paroles

    /// La recherche dichotomique donne la même ligne que l'ancien parcours linéaire
    /// (`lastIndex { timeMs <= ms }`, 0 avant la première), égalités d'instant comprises.
    @Test func lyricIndexMatchesLinearScan() {
        var r = SeededRandom(seed: 42)
        for count in [0, 1, 2, 3, 10, 57] {
            var time: Int64 = Int64(r.next() % 5000)
            let lines = (0..<count).map { i -> LyricLine in
                // Des instants égaux de temps en temps (plusieurs horodatages pour une ligne)
                if r.next() % 4 != 0 { time += Int64(r.next() % 4000) }
                return LyricLine(timeMs: time, text: "l\(i)")
            }
            for ms in stride(from: Int64(-500), through: time + 2000, by: 137) {
                let linear = max(0, lines.lastIndex { $0.timeMs <= ms } ?? 0)
                #expect(lyricIndex(at: ms, in: lines) == linear, "count \(count), ms \(ms)")
            }
        }
    }

    @Test func lyricsTextPrefersSyncedAndSkipsBlank() throws {
        func lyrics(_ synced: String?, _ plain: String?) throws -> Lyrics {
            var json: [String: String] = [:]
            json["synced"] = synced
            json["plain"] = plain
            return try JSONDecoder().decode(Lyrics.self, from: JSONSerialization.data(withJSONObject: json))
        }
        #expect(LyricsText(nil) == .empty)
        #expect(try LyricsText(lyrics("[00:01.00]Un\n[00:02.50]Deux", "Un Deux")) == .synced([
            LyricLine(timeMs: 1000, text: "Un"), LyricLine(timeMs: 2500, text: "Deux"),
        ]))
        #expect(try LyricsText(lyrics(" \n ", "Texte")) == .plain("Texte"))
        #expect(try LyricsText(lyrics(nil, "  ")) == .empty)
    }

    // MARK: Minuterie

    /// Au-delà de l'heure, l'arrondi des minutes au-dessus doit passer aux heures : 1:59:59
    /// restantes s'affichaient « 1h00 ».
    @Test func sleepShortCarriesRoundedMinutesIntoHours() {
        #expect(SleepTimes.short(7199) == "2h00")
        #expect(SleepTimes.short(7170) == "2h00")
        #expect(SleepTimes.short(7140) == "1h59")
        #expect(SleepTimes.short(3601) == "1h01")
        #expect(SleepTimes.short(3600) == "1h00")
        #expect(SleepTimes.short(3599) == "60")
        #expect(SleepTimes.short(600) == "10")
        #expect(SleepTimes.short(599) == "9:59")
        #expect(SleepTimes.short(0.2) == "0:01")
        #expect(SleepTimes.clock(5399.5) == "1:30:00")
        #expect(SleepTimes.clock(59) == "0:59")
    }

    @Test func sleepLabelsAndSteps() {
        #expect(SleepTimes.label(20) == "20 min")
        #expect(SleepTimes.label(60) == "1 h")
        #expect(SleepTimes.label(75) == "1 h 15")
        #expect(SleepTimes.presetLabel(15) == "15 minutes")
        #expect(SleepTimes.presetLabel(60) == "1 heure")
        #expect(SleepTimes.presetLabel(90) == "1 h 30")
        // 5 min jusqu'à 2 h, puis 15 min, dans les deux sens et dans les bornes
        #expect(SleepTimes.stepUp(115) == 120)
        #expect(SleepTimes.stepUp(120) == 135)
        #expect(SleepTimes.stepDown(135) == 120)
        #expect(SleepTimes.stepDown(120) == 115)
        #expect(SleepTimes.stepUp(720) == 720)
        #expect(SleepTimes.stepDown(5) == 5)
        #expect(SleepTimes.clamp(1000) == 720)
        #expect(SleepTimes.clamp(0) == 5)
    }

    // MARK: Clés de listes

    @Test func occurrenceKeysAreUniqueAndSurviveRemovals() {
        #expect(occurrenceKeys(["a", "b", "a", "c", "a"]) == ["a#1", "b#1", "a#2", "c#1", "a#3"])
        // Retirer un titre ne change pas la clé des suivants (contrairement à leur position)
        #expect(occurrenceKeys(["a", "a", "c", "a"]) == ["a#1", "a#2", "c#1", "a#3"])
        #expect(occurrenceKeys(["b", "c"]) == ["b#1", "c#1"])
        #expect(occurrenceKeys([]).isEmpty)
    }

    // MARK: Album

    @Test func albumDiscsKeepFirstAppearanceOrder() {
        let tracks = [track("a", disc: 2), track("b", disc: 1), track("c", disc: 2), track("d", disc: 1), track("e", disc: 3)]
        #expect(albumDiscs(tracks) == [
            AlbumDisc(id: 2, indices: [0, 2]), AlbumDisc(id: 1, indices: [1, 3]), AlbumDisc(id: 3, indices: [4]),
        ])
        #expect(albumDiscs([]).isEmpty)
    }

    /// La date de sortie est un jour du calendrier : lue et écrite en UTC, elle ne recule pas
    /// d'un jour dans les fuseaux à l'ouest de Greenwich.
    @Test func albumReleaseReadsTagsAndKeepsTheDay() throws {
        let tags = #"{"custom_tags": {"releasedate": "2001-05-14T00:00:00", "Label": " Virgin "}, "copyright": "2001 EMI"}"#
        let release = AlbumRelease(tracks: [track("a"), track("b", tags: "pas du JSON"), track("c", tags: tags)])
        #expect(release.label == "Virgin")
        #expect(release.copyright == "© 2001 EMI")
        #expect(release.lines(year: 1999, locale: Locale(identifier: "fr_FR")) == ["Sorti le 14 mai 2001", "Label : Virgin", "© 2001 EMI"])
        // Le jour suit la langue de l'appareil, toujours en UTC
        let released = try #require(release.date)
        #expect(released.formatted(AlbumRelease.dayStyle(Locale(identifier: "fr_FR"))) == "14 mai 2001")
        #expect(released.formatted(AlbumRelease.dayStyle(Locale(identifier: "en_US"))) == "May 14, 2001")

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let day = AlbumRelease.releaseDay("1997-12-31").map { utc.dateComponents([.year, .month, .day, .hour], from: $0) }
        #expect(day == DateComponents(year: 1997, month: 12, day: 31, hour: 0))
        #expect(AlbumRelease.releaseDay("1997") == nil)
        #expect(AlbumRelease.releaseDay("1997-02-30") == nil)
        // Sans jour complet : l'année de l'album
        #expect(AlbumRelease(tracks: [track("a", tags: #"{"date": "1997"}"#)]).lines(year: 1997) == ["Sorti en 1997"])
        #expect(AlbumRelease(tracks: []).lines(year: nil).isEmpty)
    }

    // MARK: Artiste

    @Test func topGenresByCountThenFirstAppearance() {
        let tracks = [
            track("1", genre: "Jazz"), track("2", genre: "Rock"), track("3", genre: "Rock"), track("4", genre: " "),
            track("5", genre: "Soul"), track("6", genre: "Funk"), track("7", genre: "Soul"), track("8"),
        ]
        #expect(topGenres(tracks) == ["Rock", "Soul", "Jazz"])
        #expect(topGenres([]).isEmpty)
    }
}
