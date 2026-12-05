import SwiftUI

// MARK: - Teintes et initiales

/// Initiales d'un nom d'artiste : « Neon Tides » → « NT », « Björk » → « B ».
nonisolated func initialsOf(_ name: String) -> String {
    let stop: Set<String> = ["the", "les", "le", "la"]
    let words = name.split(omittingEmptySubsequences: false) { " -_&/".contains($0) }
        .filter { w in (w.first?.isLetter == true || w.first?.isNumber == true) && !stop.contains(w.lowercased()) }
    let letters = words.prefix(2).map { $0.first!.uppercased() }.joined()
    if !letters.isEmpty { return letters }
    return name.first { $0.isLetter || $0.isNumber }.map { $0.uppercased() } ?? ""
}

extension Color {
    /// Couleur TSV (teinte en degrés), comme `Color.hsv` de Compose.
    static func hsv(_ hue: Double, _ saturation: Double, _ value: Double, opacity: Double = 1) -> Color {
        Color(hue: (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 360,
              saturation: saturation, brightness: value, opacity: opacity)
    }
}

// MARK: - Forme et repli

/// La forme d'une image : coins arrondis (10 pt par défaut, comme la 0.5), rond (portraits), ou
/// carré (cases d'une mosaïque).
struct ArtworkShape: Shape {
    var cornerRadius: CGFloat
    var isCircle = false

    static func rounded(_ radius: CGFloat) -> ArtworkShape { ArtworkShape(cornerRadius: radius) }
    static let circle = ArtworkShape(cornerRadius: 0, isCircle: true)
    static let square = ArtworkShape(cornerRadius: 0)

    func path(in rect: CGRect) -> Path {
        if isCircle { return Circle().path(in: rect) }
        if cornerRadius <= 0 { return Rectangle().path(in: rect) }
        return RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: rect)
    }
}

/// Ce que montre une image absente : une icône (symbole SF) ou, pour un artiste, ses initiales.
enum ArtworkFallback: Hashable {
    case icon(String)
    case initials

    /// Une note de musique : albums, morceaux.
    static let music = ArtworkFallback.icon("music.note")
}

/// Pochette de repli : dégradé à la teinte du texte, icône (ou initiales d'artiste) au centre.
struct PlaceholderArt: View {
    var seed: String
    var fallback: ArtworkFallback = .music

    init(seed: String, fallback: ArtworkFallback = .music) {
        self.seed = seed
        self.fallback = fallback
    }

    var body: some View {
        let hue = hueOf(seed)
        LinearGradient(
            colors: [.hsv(hue, 0.35, 0.42), .hsv(hue + 40, 0.45, 0.22)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
        .overlay {
            GeometryReader { geo in
                let w = geo.size.width
                Group {
                    switch fallback {
                    case .initials:
                        // Artiste sans portrait : monogramme, à 38 % de la largeur, centré
                        Text(initialsOf(seed))
                            .font(.rm(.text, size: max(w * 0.38, 1), weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    case .icon(let symbol):
                        Image(systemName: symbol)
                            .resizable()
                            .scaledToFit()
                            .foregroundStyle(.white.opacity(0.55))
                            .frame(width: w * 0.36, height: w * 0.36)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Image distante

/// Une image du serveur, chargée par `ImagePipeline` à la taille affichée, avec un fondu à
/// l'arrivée ; `fallback` si l'adresse est nulle ou l'image introuvable. Remplit son cadre
/// (recadrée), sans forme : `Artwork` s'en charge.
struct RemoteImage<Fallback: View>: View {
    var url: URL?
    @ViewBuilder var fallback: Fallback

    @Environment(AppContainer.self) private var app
    @Environment(\.displayScale) private var scale
    @Environment(\.palette) private var rm
    @State private var image: UIImage?
    /// L'adresse de l'image affichée (`image` peut encore être celle d'avant pendant un chargement).
    @State private var shown: URL?
    @State private var failed = false
    /// Le palier de décodage (`ImagePipeline.bucket`) de la taille affichée ; 0 avant la mise en page.
    @State private var pixels = 0

    init(url: URL?, @ViewBuilder fallback: () -> Fallback) {
        self.url = url
        self.fallback = fallback()
        // Déjà vue (autre écran, autre taille) : affichée tout de suite, sans fond vide
        let preview = url.flatMap { ImagePipeline.shared.preview($0) }
        _image = State(initialValue: preview)
        _shown = State(initialValue: preview == nil ? nil : url)
    }

    var body: some View {
        rm.surface
            .overlay {
                if url == nil || (failed && shown != url) {
                    fallback
                } else if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
            // Le palier plutôt que la taille : une animation de taille ne relance ni le corps de
            // la vue ni un chargement à chaque image, seulement au passage d'un palier
            .onGeometryChange(for: Int.self) { [scale] proxy in
                let side = max(proxy.size.width, proxy.size.height)
                return side > 0 ? ImagePipeline.bucket(side * scale) : 0
            } action: { pixels = $0 }
            .task(id: LoadID(url: url, pixels: pixels)) { await load() }
    }

    private struct LoadID: Hashable { var url: URL?; var pixels: Int }

    private func load() async {
        guard let url, pixels > 0 else { return }
        failed = false
        if let hit = ImagePipeline.shared.cached(url, pixels: pixels) {
            image = hit
            shown = url
            return
        }
        // Autre adresse (vue réutilisée, morceau suivant) déjà vue en plus petit : elle remplace
        // tout de suite l'ancienne image, le temps de décoder la bonne taille
        if shown != url, let preview = ImagePipeline.shared.preview(url) {
            image = preview
            shown = url
        }
        do {
            let loaded = try await ImagePipeline.shared.image(url, pixels: pixels, client: app.client)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: shown == url ? 0 : 0.25)) {
                image = loaded
                shown = url
                failed = false
            }
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { return }
            // Une autre image s'affichait (morceau suivant) : le repli, pas l'ancienne pochette
            if shown != url { image = nil }
            failed = true
        }
    }
}

// MARK: - Pochettes

/// Pochette (ou portrait) servie par le serveur, avec un repli coloré tiré de `seed`.
///
/// ```swift
/// Artwork(album.cover, seed: album.title)                       // vignette arrondie
///     .frame(width: 56, height: 56)
/// Artwork(artist.thumbnailPath, seed: artist.name, shape: .circle, fallback: .initials)
/// Artwork(track.thumbnailPath, seed: track.album ?? track.title, full: true) // grande taille
/// ```
struct Artwork: View {
    var path: String?
    var seed: String
    var shape: ArtworkShape = .rounded(10)
    /// L'image d'origine plutôt que la vignette du serveur (grands formats).
    var full = false
    var fallback: ArtworkFallback = .music

    @Environment(AppContainer.self) private var app

    init(_ path: String?, seed: String, shape: ArtworkShape = .rounded(10), full: Bool = false, fallback: ArtworkFallback = .music) {
        self.path = path
        self.seed = seed
        self.shape = shape
        self.full = full
        self.fallback = fallback
    }

    var body: some View {
        RemoteImage(url: app.client.coverURL(path, full: full)) {
            PlaceholderArt(seed: seed, fallback: fallback)
        }
        .clipShape(shape)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Ombre portée des pochettes (comme la 0.5). À poser après la forme de l'image.
    func coverShadow(radius: CGFloat = 10, opacity: Double = 0.45) -> some View {
        shadow(color: .black.opacity(opacity), radius: radius * 0.6, y: radius * 0.35)
    }
}

/// Mosaïque de 4 pochettes (playlists, genres) ; moins de 4 pochettes différentes : la première,
/// en grand.
struct Mosaic: View {
    var covers: [String]
    var seed: String
    var shape: ArtworkShape = .rounded(10)
    var fallback: ArtworkFallback = .music

    init(_ covers: [String], seed: String, shape: ArtworkShape = .rounded(10), fallback: ArtworkFallback = .music) {
        self.covers = covers
        self.seed = seed
        self.shape = shape
        self.fallback = fallback
    }

    var body: some View {
        let distinct = covers.uniqued()
        if distinct.count < 4 {
            Artwork(distinct.first, seed: seed, shape: shape, full: true, fallback: fallback)
        } else {
            VStack(spacing: 0) {
                ForEach(0..<2, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<2, id: \.self) { col in
                            Artwork(distinct[row * 2 + col], seed: seed, shape: .square)
                        }
                    }
                }
            }
            .clipShape(shape)
        }
    }
}
