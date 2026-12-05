import Foundation
import os
import SwiftUI
import Testing
import UIKit
@testable import RustMusic

/// Les briques partagées de l'interface : pipeline d'images, caches, petits calculs de texte.
struct ComponentsTests {

    // MARK: - Teintes et textes

    @Test func leHachageEstCeluiDeJava() {
        // "hello".hashCode() en Java
        #expect(javaHashCode("hello") == 99_162_322)
        #expect(javaHashCode("") == 0)
        #expect(hueOf("Rock") == hueOf("rock"))
        #expect((0..<360).contains(hueOf("Musique du monde")))
    }

    @Test func lesDoublonsPartentDansLOrdre() {
        #expect(["a", "b", "a", "c", "b"].uniqued() == ["a", "b", "c"])
        #expect([String]().uniqued().isEmpty)
    }

    @Test func unTexteBlancNeComptePas() {
        #expect("  ".nonBlank == nil)
        #expect(" a ".nonBlank == " a ")
        #expect(String?.none.nonBlank == nil)
        #expect(Optional("\n").nonBlank == nil)
        #expect(dotJoined("Artiste", nil, " ", "Album") == "Artiste · Album")
        #expect(dotJoined(nil, "") == nil)
    }

    @Test func lAnneeSeTireDeLaDate() {
        #expect(yearText("2019-03-01") == "2019")
        #expect(yearText("1999") == "1999")
        #expect(yearText("    ") == nil)
        #expect(yearText(nil) == nil)
    }

    @Test func laProgressionNeDiviseJamaisParZero() {
        #expect(progressFraction(30, of: 0) == 0)
        #expect(progressFraction(30, of: -5) == 0)
        #expect(progressFraction(.nan, of: 100) == 0)
        #expect(progressFraction(30, of: .infinity) == 0)
        #expect(progressFraction(50, of: 200) == 0.25)
        #expect(progressFraction(500, of: 200) == 1)
        #expect(progressFraction(-3, of: 200) == 0)
    }

    private func library(_ json: String) throws -> Library {
        try JSONDecoder().decode(Library.self, from: Data(json.utf8))
    }

    @Test func laBibliothequeActive() throws {
        let a = try library(#"{"id": 1, "name": "A"}"#)
        let b = try library(#"{"id": 2, "name": "B", "is_default": true}"#)
        #expect([a, b].active(1) == a)
        #expect([a, b].active(nil) == b)
        #expect([a, b].active(99) == b)
        #expect([a].active(99) == a)
        #expect([Library]().active(nil) == nil)
    }

    @Test func laValeurDUnChargement() {
        #expect(LoadState<Int>.loaded(3, refreshing: true).value == 3)
        #expect(LoadState<Int>.loading.value == nil)
        #expect(LoadState<Int>.failed("Oups").value == nil)
    }

    @Test func laPaletteEnCacheEstLaMeme() {
        let accent = Color(hex: 0x3B82F6)
        #expect(Palette.cached(accent: accent, dark: true) == Palette.dark(accent: accent))
        #expect(Palette.cached(accent: accent, dark: false) == Palette.light(accent: accent))
        #expect(Palette.cached(accent: accent, dark: true) == Palette.cached(accent: accent, dark: true))
    }

    // MARK: - Flou

    @Test func leFlouSuitDesPaliers() throws {
        #expect(BlurredArtwork.sigmaStep(radius: 36, scale: 3, longest: 0) == nil)
        #expect(BlurredArtwork.sigmaStep(radius: 0, scale: 3, longest: 300) == nil)
        // Le palier reste à moins de 2,5 % du flou exact
        for longest in stride(from: 80.0, through: 900, by: 37) {
            let exact = (0.57735 * 36 + 0.5 / 3) / longest
            let step = try #require(BlurredArtwork.sigmaStep(radius: 36, scale: 3, longest: longest))
            let approx = BlurredArtwork.relativeSigma(step: step)
            #expect(abs(approx / exact - 1) < 0.026)
        }
        // Un en-tête qui s'étire de 300 à 450 pt ne passe que par une poignée de paliers
        let steps = Set(stride(from: 300.0, through: 450, by: 1).compactMap {
            BlurredArtwork.sigmaStep(radius: 36, scale: 3, longest: $0)
        })
        #expect(steps.count <= 10)
    }

    // MARK: - Images

    @Test func lesPaliersDeDecodage() {
        #expect(ImagePipeline.bucket(1) == 64)
        #expect(ImagePipeline.bucket(64) == 64)
        #expect(ImagePipeline.bucket(100) == 128)
        #expect(ImagePipeline.bucket(5000) == 2048)
    }

    private func png(width: Int, height: Int, color: UIColor = .systemRed) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        return renderer.pngData { ctx in
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    @Test func leDecodageReduitSansJamaisAgrandir() throws {
        let data = png(width: 300, height: 200)
        let small = try #require(ImagePipeline.decode(data, shortSide: 64))
        #expect(small.pixelShortSide >= 64)
        #expect(small.pixelShortSide < 200)
        let full = try #require(ImagePipeline.decode(data, shortSide: 1024))
        #expect(full.pixelShortSide == 200)
        #expect(ImagePipeline.decode(Data("pas une image".utf8), shortSide: 64) == nil)
    }

    @Test func lesCouleursDUnePochette() throws {
        let image = try #require(ImagePipeline.decode(png(width: 64, height: 64), shortSide: 64))
        let cg = try #require(image.cgImage)
        #expect(rgbaPixels(cg, side: 8)?.count == 8 * 8 * 4)
        #expect(rgbaPixels(cg, side: 0) == nil)
        #expect(CoverColors.extract(from: image) != nil)
    }

    // MARK: - Une seule tâche par clé

    @Test func deuxDemandesSimultaneesNeLancentQuUneTache() async throws {
        let coalescer = Coalescer<Int>()
        let runs = OSAllocatedUnfairLock(initialState: 0)
        let work: @Sendable () async throws -> Int = {
            let n = runs.withLock { $0 += 1; return $0 }
            try await Task.sleep(for: .milliseconds(200))
            return n
        }
        async let a = coalescer.run("k", work)
        async let b = coalescer.run("k", work)
        let (x, y) = try await (a, b)
        #expect(x == y)
        #expect(runs.withLock { $0 } == 1)
        #expect(coalescer.count == 0)
    }

    @Test func laTacheEstAnnuleeQuandPlusPersonneNAttend() async throws {
        let coalescer = Coalescer<Int>()
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        let waiter = Task {
            try await coalescer.run("k") {
                do {
                    try await Task.sleep(for: .seconds(10))
                } catch {
                    cancelled.withLock { $0 = true }
                    throw error
                }
                return 1
            }
        }
        try await Task.sleep(for: .milliseconds(100))
        #expect(coalescer.count == 1)
        waiter.cancel()
        let result = await waiter.result
        #expect(throws: CancellationError.self) { try result.get() }
        #expect(cancelled.withLock { $0 })
        #expect(coalescer.count == 0)
    }

    @Test func unDemandeurQuiPartNAnnulePasLesAutres() async throws {
        let coalescer = Coalescer<Int>()
        let work: @Sendable () async throws -> Int = {
            try await Task.sleep(for: .milliseconds(300))
            return 7
        }
        let leaving = Task { try await coalescer.run("k", work) }
        let staying = Task { try await coalescer.run("k", work) }
        try await Task.sleep(for: .milliseconds(50))
        leaving.cancel()
        #expect(try await staying.value == 7)
    }

    // MARK: - Cache disque

    @Test func leCacheDisqueEcritLitEtSeVide() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("covers-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = DiskCache(dir: dir, limit: 1024 * 1024, trimEvery: 16 << 20, touchOnRead: true)
        let url = "https://example.test/api/covers?path=a"
        let bytes = Data(repeating: 7, count: 1000)
        #expect(cache.read(url) == nil)
        cache.write(url, bytes)
        #expect(cache.read(url) == bytes)
        #expect(cache.size() == 1000)
        cache.clear()
        #expect(cache.read(url) == nil)
        #expect(cache.size() == 0)
        // Le dossier existe encore : les écritures suivantes réussissent
        cache.write(url, bytes)
        #expect(cache.read(url) == bytes)
    }
}
