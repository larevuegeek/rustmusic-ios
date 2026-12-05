import AppIntents
import ImageIO
import SwiftUI
import WidgetKit

@main
struct RustMusicWidgets: WidgetBundle {
    var body: some Widget {
        NowPlayingWidget()
    }
}

/// Le widget « En lecture » : pochette, titre, artiste, précédent · lecture · suivant.
/// Petit (carré), moyen (grand format) ou sur l'écran verrouillé. L'app pousse son état dans le
/// conteneur partagé ([WidgetShared]) ; le widget le relit quand elle le lui demande. Lecture,
/// app fermée : reprise de la dernière écoute.
struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetShared.kind, provider: NowPlayingProvider()) { entry in
            NowPlayingView(entry: entry)
        }
        .configurationDisplayName("En lecture")
        .description("Le morceau en cours, avec lecture, précédent et suivant")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct NowPlayingEntry: TimelineEntry {
    let date: Date
    let snapshot: NowPlayingSnapshot
    let art: UIImage?
}

struct NowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowPlayingEntry {
        NowPlayingEntry(date: .now, snapshot: NowPlayingSnapshot(), art: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
        completion(current(in: context))
    }

    /// Une seule entrée : l'app redemande le widget à chaque changement, rien n'est à prévoir.
    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
        completion(Timeline(entries: [current(in: context)], policy: .never))
    }

    /// Le plus grand facteur d'échelle des écrans d'iPhone : la pochette n'est jamais plus fine
    /// que l'écran, quel qu'il soit.
    private static let maxScale: CGFloat = 3

    private func current(in context: Context) -> NowPlayingEntry {
        let snapshot = WidgetShared.load()
        var art: UIImage?
        // L'écran verrouillé ne montre pas la pochette : inutile de la décoder
        if context.family != .accessoryRectangular, snapshot.loaded, snapshot.coverKey != nil, let url = WidgetShared.coverURL {
            let side = max(context.displaySize.width, context.displaySize.height) * Self.maxScale
            art = Self.downsampled(url, maxPixels: side)
        }
        return NowPlayingEntry(date: .now, snapshot: snapshot, art: art)
    }

    /// La pochette décodée à la taille du widget, pas plus (la mémoire d'une extension est comptée).
    private static func downsampled(_ url: URL, maxPixels: CGFloat) -> UIImage? {
        guard maxPixels > 0, let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxPixels.rounded(.up)),
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - Vues

struct NowPlayingView: View {
    let entry: NowPlayingEntry
    @Environment(\.widgetFamily) private var family

    private var s: NowPlayingSnapshot { entry.snapshot }
    private var title: String { s.loaded ? (s.title ?? "RustMusic") : "RustMusic" }
    private var subtitle: String { s.loaded ? (s.artist ?? "") : String(localized: "Rien en lecture") }
    /// Le bouton du milieu, pour VoiceOver.
    private var playLabel: String {
        s.playing ? String(localized: "Pause", comment: "Bouton : mettre la lecture en pause")
            : String(localized: "Lecture", comment: "Bouton : lancer la lecture")
    }
    /// Toucher le widget ouvre l'app ; sur le lecteur s'il y a un morceau.
    private var link: URL { URL(string: s.loaded ? "rustmusic://player" : "rustmusic://open")! }

    var body: some View {
        Group {
            if family == .accessoryRectangular {
                lockScreen
            } else {
                home(large: family == .systemMedium)
            }
        }
        .widgetURL(link)
    }

    // MARK: Écran d'accueil

    private func home(large: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: large ? 19 : 16, weight: .bold))
                    .lineLimit(large ? 1 : 2)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: large ? 14 : 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            controls(large: large)
                .padding(.top, large ? 6 : 4)
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) { background(large: large) }
    }

    private func controls(large: Bool) -> some View {
        HStack(spacing: large ? 18 : 4) {
            if large { Spacer(minLength: 0) }
            Button(intent: PreviousTrackIntent()) {
                Image(systemName: "backward.fill")
                    .font(.system(size: large ? 20 : 17))
                    .frame(width: large ? 44 : 36, height: large ? 44 : 36)
                    .contentShape(.rect)
            }
            .accessibilityLabel(Text("Précédent", comment: "Bouton : morceau précédent"))
            Button(intent: TogglePlaybackIntent()) {
                Image(systemName: s.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: large ? 20 : 17, weight: .semibold))
                    .foregroundStyle(Color(rgb: 0x0B0D0C))
                    .frame(width: large ? 48 : 42, height: large ? 48 : 42)
                    .background(Color(rgb: s.accent), in: .circle)
            }
            .accessibilityLabel(playLabel)
            Button(intent: NextTrackIntent()) {
                Image(systemName: "forward.fill")
                    .font(.system(size: large ? 20 : 17))
                    .frame(width: large ? 44 : 36, height: large ? 44 : 36)
                    .contentShape(.rect)
            }
            .accessibilityLabel(Text("Suivant", comment: "Bouton : morceau suivant"))
            Spacer(minLength: 0)
        }
        .buttonStyle(.plain)
    }

    /// La pochette en fond ; sans pochette, le fond teinté et le casque. La couleur de la pochette
    /// monte du bas, puis un voile sombre pour que le texte blanc reste lisible.
    private func background(large: Bool) -> some View {
        let tint = Color(rgb: entry.art != nil ? s.tint : WidgetShared.defaultTint)
        return ZStack {
            tint
            if let art = entry.art {
                Image(uiImage: art)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "headphones")
                    .font(.system(size: large ? 30 : 26, weight: .semibold))
                    .foregroundStyle(Color(rgb: s.accent))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(16)
            }
            LinearGradient(
                stops: [.init(color: tint.opacity(0), location: 0.25), .init(color: tint.opacity(0.92), location: 0.8)],
                startPoint: .top, endPoint: .bottom
            )
            LinearGradient(colors: [.clear, .black.opacity(0.3)], startPoint: .center, endPoint: .bottom)
        }
    }

    // MARK: Écran verrouillé

    private var lockScreen: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.headline)
                    .widgetAccentable()
                    .lineLimit(1)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(intent: TogglePlaybackIntent()) {
                Image(systemName: s.playing ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 30))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playLabel)
        }
        .containerBackground(for: .widget) { Color.clear }
    }
}

private extension Color {
    init(rgb: UInt32) {
        self.init(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }
}

#Preview(as: .systemMedium) {
    NowPlayingWidget()
} timeline: {
    NowPlayingEntry(date: .now, snapshot: NowPlayingSnapshot(title: "Kind of Blue", artist: "Miles Davis", playing: true, loaded: true), art: nil)
}
