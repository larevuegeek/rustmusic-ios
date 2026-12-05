import Foundation
import Testing
@testable import RustMusic

/// Les badges de qualité (portage de QualityTest.kt).
struct QualityTests {
    @Test func unFlac16Bit441KHzEstSansPerte() throws {
        let q = try #require(Quality.of("flac", bits: 16, rate: 44100))
        #expect(q.label == "Lossless")
        #expect(q.lossless)
        #expect(!q.hiRes)
    }

    @Test func vingtQuatreBitOuPlusDe48KHzCEstDuHiRes() {
        #expect(Quality.of("flac", bits: 24, rate: 96000) == Quality(label: "Hi-Res 24/96", hiRes: true, lossless: true))
        #expect(Quality.of(".FLAC", bits: 16, rate: 88200) == Quality(label: "Hi-Res 16/88,2", hiRes: true, lossless: true))
        // Sans fréquence connue, juste « Hi-Res »
        #expect(Quality.of("flac", bits: 24, rate: nil)?.label == "Hi-Res")
    }

    @Test func leDsdSeReconnaitALExtensionOuAu1Bit() {
        #expect(Quality.of("dsf", bits: nil, rate: nil)?.label == "DSD")
        #expect(Quality.of("wav", bits: 1, rate: 2_822_400)?.label == "DSD")
    }

    @Test func unFormatAvecPerteGardeSonNom() throws {
        let q = try #require(Quality.of("mp3", bits: nil, rate: 44100))
        #expect(q.label == "MP3")
        #expect(!q.lossless)
    }

    @Test func unFormatAvecPerteNEstJamaisHiRes() {
        #expect(Quality.of("mp3", bits: 24, rate: 96000) == Quality(label: "MP3", hiRes: false, lossless: false))
        #expect(Quality.of("AAC", bits: nil, rate: 96000) == Quality(label: "AAC", hiRes: false, lossless: false))
        // 1 bit sur un MP3 n'est pas du DSD
        #expect(Quality.of("mp3", bits: 1, rate: 48000)?.label == "MP3")
        // Format inconnu : on se fie aux mesures
        #expect(Quality.of(nil, bits: 24, rate: 96000)?.label == "Hi-Res 24/96")
    }

    @Test func sansFormatNiMesurePasDeBadge() {
        #expect(Quality.of(nil, bits: nil, rate: nil) == nil)
    }

    @Test func laLigneTechniqueDUnMorceau() {
        let t = Track(id: "1", path: "/a.flac", title: "A", extension: "flac", bitsPerSample: 24, sampleRate: 44100)
        #expect(t.qualityLine == "FLAC · 24 bit · 44,1 kHz")
        // 1 bit ne veut rien dire pour un MP3 : il n'est pas affiché
        let mp3 = Track(id: "2", path: "/b.mp3", title: "B", bitsPerSample: 1, sampleRate: 48000, audioFormat: ".mp3")
        #expect(mp3.qualityLine == "MP3 · 48 kHz")
        #expect(Track(id: "3", path: "/c", title: "C").qualityLine == nil)
    }

    @Test func unAlbumNADeBadgeQueSIlEstHiRes() throws {
        #expect(try album().quality == nil)
        #expect(try album(bits: 16, rate: 44100).quality == nil)
        #expect(try album(bits: 24, rate: 192_000).quality?.label == "Hi-Res 24/192")
    }

    private func album(bits: Int? = nil, rate: Int? = nil) throws -> Album {
        var json: [String: Any] = ["id": "a", "library_id": 1, "title": "A", "year": 2000]
        json["max_bits"] = bits
        json["max_sample_rate"] = rate
        return try JSONDecoder().decode(Album.self, from: JSONSerialization.data(withJSONObject: json))
    }
}
