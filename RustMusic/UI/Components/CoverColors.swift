import CoreGraphics
import SwiftUI
import UIKit

// MARK: - Pixels d'une image

/// Les pixels RGBA (8 bits, alpha prémultiplié) de `image` réduite à `side` × `side` : la matière
/// des couleurs tirées d'une pochette (fond du lecteur, teinte du widget). nil si le dessin échoue.
nonisolated func rgbaPixels(_ image: CGImage, side: Int) -> [UInt8]? {
    guard side > 0 else { return nil }
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
        guard let ctx = CGContext(
            data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return true
    }
    return drawn ? pixels : nil
}

// MARK: - Couleurs d'une pochette

/// Deux couleurs tirées d'une pochette (l'équivalent de Palette sur Android) : `top`, la couleur
/// vive (ou dominante), assombrie de 35 % ; `bottom`, la sombre et sourde, assombrie de 55 %.
/// Assez sombres pour du texte blanc : fond du lecteur, lueur d'ambiance.
nonisolated struct CoverColors: Hashable, Sendable {
    var top: Color
    var bottom: Color

    /// Les couleurs de repli d'une pochette absente : la teinte stable du texte (`hueOf`).
    static func fallback(seed: String) -> CoverColors {
        let hue = hueOf(seed)
        return CoverColors(
            top: Color(hue: hue / 360, saturation: 0.45, brightness: 0.42),
            bottom: Color(hue: (hue + 30).truncatingRemainder(dividingBy: 360) / 360, saturation: 0.5, brightness: 0.14)
        )
    }

    /// Côté de l'image réduite qu'on analyse : 1 024 pixels suffisent à un histogramme grossier.
    private static let sampleSide = 32

    /// Une couleur moyenne de l'histogramme, avec sa teinte et le nombre de pixels qu'elle résume.
    private struct Swatch {
        var rgb: (r: Double, g: Double, b: Double)
        var hsl: (h: Double, s: Double, l: Double)
        var count: Int
    }

    /// Couleurs tirées de l'image : un histogramme grossier (4 bits par canal), puis la couleur la
    /// plus vive bien représentée, et la plus sombre et sourde.
    static func extract(from image: UIImage) -> CoverColors? {
        guard let cg = image.cgImage, let pixels = rgbaPixels(cg, side: sampleSide) else { return nil }

        struct Bucket { var r = 0.0, g = 0.0, b = 0.0, n = 0 }
        var buckets = [Int: Bucket]()
        // Les pixels transparents (pochettes détourées) ne comptent pas
        for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i + 3] > 200 {
            let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
            let key = (r >> 4) << 8 | (g >> 4) << 4 | (b >> 4)
            var bucket = buckets[key, default: Bucket()]
            bucket.r += Double(r); bucket.g += Double(g); bucket.b += Double(b); bucket.n += 1
            buckets[key] = bucket
        }
        let swatches = buckets.values.map { b -> Swatch in
            let n = Double(b.n)
            let rgb = (r: b.r / n / 255, g: b.g / n / 255, b: b.b / n / 255)
            return Swatch(rgb: rgb, hsl: hsl(rgb), count: b.n)
        }
        guard let dominant = swatches.max(by: { $0.count < $1.count }) else { return nil }
        let total = Double(sampleSide * sampleSide)
        // Vive : saturée, ni trop claire ni trop sombre, et pas anecdotique
        let vibrant = swatches
            .filter { $0.hsl.s > 0.35 && (0.3...0.75).contains($0.hsl.l) && Double($0.count) / total > 0.01 }
            .max { score($0, total) < score($1, total) }
        // Sombre et sourde
        let darkMuted = swatches
            .filter { $0.hsl.l < 0.45 && $0.hsl.s < 0.5 }
            .max { $0.count < $1.count }
        let main = vibrant ?? dominant
        let dark = darkMuted ?? dominant
        // Mélangées au noir : 35 % pour la vive, 55 % pour la sombre
        func darkened(_ c: (r: Double, g: Double, b: Double), _ t: Double) -> Color {
            Color(.sRGB, red: c.r * (1 - t), green: c.g * (1 - t), blue: c.b * (1 - t))
        }
        return CoverColors(top: darkened(main.rgb, 0.35), bottom: darkened(dark.rgb, 0.55))
    }

    private static func score(_ s: Swatch, _ total: Double) -> Double {
        s.hsl.s * 3 + (1 - abs(s.hsl.l - 0.5) * 2) * 2 + Double(s.count) / total
    }

    private static func hsl(_ c: (r: Double, g: Double, b: Double)) -> (h: Double, s: Double, l: Double) {
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b)
        let l = (mx + mn) / 2
        guard mx != mn else { return (0, 0, l) }
        let d = mx - mn
        let s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
        var h: Double
        if mx == c.r {
            h = (c.g - c.b) / d + (c.g < c.b ? 6 : 0)
        } else if mx == c.g {
            h = (c.b - c.r) / d + 2
        } else {
            h = (c.r - c.g) / d + 4
        }
        h *= 60
        return (h, s, l)
    }
}
