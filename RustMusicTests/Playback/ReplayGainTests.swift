import Foundation
import Testing
@testable import RustMusic

struct ReplayGainTests {
    private typealias F = PlaybackFixtures

    private func tags(_ pairs: (String, String)...) -> String {
        #"{"title":"x","custom_tags":["# + pairs.map { #"[""# + $0.0 + #"",""# + $0.1 + #""]"# }.joined(separator: ",") + "]}"
    }

    @Test func `les gains se lisent dans les tags bruts`() {
        let t = F.track("1", tags: tags(("replaygain_track_gain", "-6.43 dB"), ("REPLAYGAIN_ALBUM_GAIN", "+1,5 dB")))
        #expect(t.gains == Gains(track: -6.43, album: 1.5))
    }

    @Test func `des tags absents, illisibles ou absurdes ne donnent aucun gain`() {
        let none = Gains(track: nil, album: nil)
        #expect(F.track("1").gains == none)
        #expect(F.track("1", tags: "pas du json").gains == none)
        #expect(F.track("1", tags: "{cassé").gains == none)
        #expect(F.track("1", tags: tags(("REPLAYGAIN_TRACK_GAIN", "99999 dB"))).gains == none)
        #expect(F.track("1", tags: tags(("REPLAYGAIN_TRACK_GAIN", "fort"))).gains == none)
    }

    @Test func `la file garde seulement les tags ReplayGain`() throws {
        let t = F.track("1", tags: tags(("ARTIST", "A"), ("REPLAYGAIN_TRACK_GAIN", "-3 dB"), ("LABEL", "B")))
        let kept = try #require(t.gainTagsOnly())
        let json = try JSONSerialization.jsonObject(with: Data(kept.utf8)) as? [String: Any]
        #expect((json?["custom_tags"] as? [[String]])?.count == 1)
        // Et ce qu'on a gardé se relit pareil
        #expect(F.track("2", tags: kept).gains == Gains(track: -3, album: nil))
        #expect(t.forQueue.gains == Gains(track: -3, album: nil))
    }

    @Test func `sans ReplayGain, rien a garder`() {
        #expect(F.track("1", tags: tags(("ARTIST", "A"))).gainTagsOnly() == nil)
        #expect(F.track("1").gainTagsOnly() == nil)
    }

    @Test func `le facteur de volume selon le mode`() {
        let g = Gains(track: -6, album: -3)
        #expect(ReplayGain.factor(g, mode: .off) == 1)
        #expect(abs(ReplayGain.factor(g, mode: .track) - pow(10, Float(-6) / 20)) < 0.0001)
        #expect(abs(ReplayGain.factor(g, mode: .album) - pow(10, Float(-3) / 20)) < 0.0001)
        // L'un manque : l'autre le remplace ; aucun : le niveau médian de la bibliothèque
        #expect(abs(ReplayGain.factor(Gains(track: nil, album: -3), mode: .track) - pow(10, Float(-3) / 20)) < 0.0001)
        #expect(abs(ReplayGain.factor(Gains(track: nil, album: nil), mode: .album) - pow(10, ReplayGain.fallbackDb / 20)) < 0.0001)
        // Le volume ne peut que baisser
        #expect(ReplayGain.factor(Gains(track: 4, album: nil), mode: .track) == 1)
    }
}
