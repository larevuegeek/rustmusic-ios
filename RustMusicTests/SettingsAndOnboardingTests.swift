import Foundation
import Testing
@testable import RustMusic

/// Les dates du serveur et leur « il y a … » (réglages : dernier scan, appareils connectés).
struct ServerTimeTests {
    private let utc = TimeZone(identifier: "UTC")!

    private func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int, _ s: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))!
    }

    @Test func lIso8601DuServeurEstLu() {
        #expect(parseServerTime("2026-12-03T15:02:24Z") == date(2026, 12, 3, 15, 2, 24))
    }

    @Test func lesFractionsDeSecondeSontAcceptees() {
        let parsed = parseServerTime("2026-12-03T15:02:24.500Z")
        #expect(parsed.map { abs($0.timeIntervalSince(date(2026, 12, 3, 15, 2, 24)) - 0.5) < 0.001 } == true)
    }

    @Test func leFormatSQLiteEstEnUTC() {
        #expect(parseServerTime("2026-12-03 19:19:25") == date(2026, 12, 3, 19, 19, 25))
        // Sans fuseau, avec un « T » : même lecture
        #expect(parseServerTime("2026-12-03T19:19:25") == date(2026, 12, 3, 19, 19, 25))
    }

    @Test func uneDateAbsenteOuIllisibleNeDonneRien() {
        #expect(parseServerTime(nil) == nil)
        #expect(parseServerTime("") == nil)
        #expect(parseServerTime("hier") == nil)
    }

    @Test func leTempsEcouleSeDitALaFrancaise() {
        let now = date(2026, 12, 5, 12, 0, 0)
        #expect(relativeServerTime("2026-12-05T11:59:30Z", now: now) == "à l'instant")
        #expect(relativeServerTime("2026-12-05T11:48:00Z", now: now) == "il y a 12 min")
        #expect(relativeServerTime("2026-12-05 09:00:00", now: now) == "il y a 3 h")
        #expect(relativeServerTime("2026-12-01T12:00:00Z", now: now) == "il y a 4 j")
        #expect(relativeServerTime("2026-10-01T12:00:00Z", now: now) == "il y a 2 mois")
        #expect(relativeServerTime(nil, now: now) == nil)
    }

    @Test func uneHorlogeEnAvanceDonneALInstant() {
        let now = date(2026, 12, 5, 12, 0, 0)
        #expect(relativeServerTime("2026-12-05T12:05:00Z", now: now) == "à l'instant")
    }
}

/// Les écritures des réglages du serveur, l'une après l'autre (interrupteurs touchés vite).
@MainActor
struct SerialWritesTests {
    @MainActor
    private final class Log {
        var started: [Int] = []
        var finished: [(value: Int?, isLatest: Bool)] = []
    }

    @Test func uneEcritureLenteNEstPasDoubleeParLaSuivante() async {
        let writes = SerialWrites()
        let log = Log()
        writes.enqueue({
            log.started.append(1)
            try await Task.sleep(for: .milliseconds(80))
            return 1
        }) { result, isLatest in log.finished.append(((try? result.get()), isLatest)) }
        writes.enqueue({
            log.started.append(2)
            return 2
        }) { result, isLatest in log.finished.append(((try? result.get()), isLatest)) }
        await writes.settle()
        #expect(log.started == [1, 2])
        #expect(log.finished.map(\.value) == [1, 2])
        // Seule la dernière demandée affiche sa réponse
        #expect(log.finished.map(\.isLatest) == [false, true])
    }

    @Test func unEchecNArretePasLesEcrituresSuivantes() async {
        struct Refused: Error {}
        let writes = SerialWrites()
        let log = Log()
        writes.enqueue({ () async throws -> Int in throw Refused() }) { result, isLatest in
            log.finished.append(((try? result.get()), isLatest))
        }
        writes.enqueue({ 7 }) { result, isLatest in log.finished.append(((try? result.get()), isLatest)) }
        await writes.settle()
        #expect(log.finished.map(\.value) == [nil, 7])
        #expect(log.finished.map(\.isLatest) == [false, true])
    }

    @Test func uneEcritureSeuleEstLaDerniere() async {
        let writes = SerialWrites()
        let log = Log()
        writes.enqueue({ 3 }) { result, isLatest in log.finished.append(((try? result.get()), isLatest)) }
        await writes.settle()
        #expect(log.finished.map(\.isLatest) == [true])
    }
}

/// L'accueil : navigation entre les étapes, liens et codes d'appairage.
struct OnboardingLogicTests {
    @Test func retourDepuisLaDoubleAuthentificationRameneALaConnexion() {
        let step = OnboardingStep.twoFactor(url: "http://nas:3000", challenge: "abc")
        #expect(step.previous(serverName: "Salon") == .login(url: "http://nas:3000", name: "Salon"))
    }

    @Test func retourDepuisLeScanRameneALEtapeDOrigine() {
        let origin = OnboardingStep.pair(url: "http://nas:3000", name: nil)
        #expect(OnboardingStep.scan(back: origin).previous(serverName: nil) == origin)
    }

    @Test func retourDepuisLesAutresEtapesRameneAuServeur() {
        #expect(OnboardingStep.login(url: "u", name: nil).previous(serverName: nil) == .server)
        #expect(OnboardingStep.pair(url: nil, name: nil).previous(serverName: nil) == .server)
    }

    @Test func leScanSAfficheParDessusLEtapeDOrigine() {
        let scan = OnboardingStep.scan(back: .login(url: "u", name: nil))
        #expect(scan.isScan)
        #expect(scan.underlying == .login(url: "u", name: nil))
        #expect(scan.screenKey == "login")
        #expect(!OnboardingStep.server.isScan)
        #expect(OnboardingStep.profiles([]).isProfiles)
    }

    @Test func unLienDAppairageDonneLeServeurEtLeCode() throws {
        let link = try #require(URL(string: "rustmusic://pair?url=http%3A%2F%2F192.168.1.20%3A3000&id=4&code=ABCDE12345"))
        let pairing = try #require(PairingLink(link))
        #expect(pairing.server == "http://192.168.1.20:3000")
        #expect(pairing.code == "ABCDE12345")
    }

    @Test func unLienIncompletNEstPasUnAppairage() throws {
        #expect(PairingLink(try #require(URL(string: "rustmusic://pair?url=http://nas"))) == nil)
        #expect(PairingLink(try #require(URL(string: "rustmusic://pair?code=ABC"))) == nil)
        #expect(PairingLink(try #require(URL(string: "rustmusic://player"))) == nil)
    }

    @Test func leCodeDAppairageEstNormalise() {
        #expect(normalizePairCode("abcde-fghjk") == "ABCDEFGHJK")
        #expect(normalizePairCode(" ab cd é 12 ") == "ABCD12")
        #expect(normalizePairCode("ABCDEFGHJKLMNOP") == "ABCDEFGHJK")
    }

    @Test func leCodeDeDoubleAuthentificationNeGardeQueSixChiffres() {
        #expect(TwoFactorStep.digits("123 456") == "123456")
        #expect(TwoFactorStep.digits("12a34b5678") == "123456")
        // Chiffres d'autres écritures refusés : le serveur n'attend que de l'ASCII
        #expect(TwoFactorStep.digits("١٢٣") == "")
    }
}
