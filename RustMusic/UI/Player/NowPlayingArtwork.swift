import SwiftUI

// Le décor du lecteur plein écran : le fond aux couleurs de la pochette, et la pochette devant
// son vinyle qui tourne.

/// Fond : les couleurs de la pochette en dégradé, puis la pochette elle-même très floutée, sous un
/// voile qui s'assombrit vers le bas.
struct PlayerBackdrop: View {
    var track: Track
    var colors: CoverColors

    var body: some View {
        let page = Color.nightInk
        ZStack {
            LinearGradient(colors: [colors.top.lerp(.black, 0.35), colors.bottom.lerp(.black, 0.5), page], startPoint: .top, endPoint: .bottom)
            BlurredArtwork(track.thumbnailPath, seed: track.title, radius: 70)
                .scaleEffect(1.45)
                .opacity(0.9)
            LinearGradient(stops: [
                .init(color: .black.opacity(0.32), location: 0),
                .init(color: .black.opacity(0.42), location: 0.45),
                .init(color: page.opacity(0.78), location: 0.75),
                .init(color: page.opacity(0.92), location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// La part du disque qui dépasse de la pochette pendant la lecture.
private let vinylPeek: CGFloat = 0.22

/// La pochette, avec un vinyle qui sort de derrière pendant la lecture : la pochette en étiquette,
/// le disque tourne. En pause, le disque rentre et la pochette se rétracte un peu.
struct BigArtwork: View {
    var track: Track
    var colors: CoverColors
    @Environment(Player.self) private var player

    var body: some View {
        let playing = player.isPlaying
        GeometryReader { geo in
            // La pochette et le disque qui dépasse (plus 2 % d'air) tiennent dans la largeur
            let side = max(0, min(geo.size.width / 1.24, geo.size.height - 20))
            let peek = playing ? side * vinylPeek : 0
            let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
            ZStack {
                // Le disque, derrière la pochette
                PlayerVinyl(track: track, size: side * 0.94, playing: playing)
                    .shadow(color: colors.top.opacity(0.5), radius: 11)
                    .offset(x: peek)
                    .animation(.spring(response: 0.55, dampingFraction: 0.7), value: playing)
                ZStack {
                    Artwork(track.thumbnailPath, seed: track.album ?? track.title, shape: .rounded(18), full: true)
                        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .clear, .white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
                        .id(track.thumbnailPath ?? track.id)
                        .transition(.opacity)
                }
                .frame(width: side, height: side)
                .animation(.easeInOut(duration: 0.35), value: track.id)
                .shadow(color: .black.opacity(0.5), radius: playing ? 18 : 8, y: playing ? 12 : 5)
                .shadow(color: colors.top.opacity(0.45), radius: playing ? 26 : 10)
            }
            .frame(width: side, height: side)
            .offset(x: -peek / 2)
            .scaleEffect(playing ? 1 : 0.9)
            .animation(.spring(response: 0.45, dampingFraction: 0.62), value: playing)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityElement()
        .accessibilityLabel(
            track.album.map { String(localized: "Pochette de \($0)", comment: "Suivi du nom de l'album") } ?? String(localized: "Pochette")
        )
    }
}

/// Le vinyle : la pochette en étiquette, un tour en 7 s pendant la lecture ; il garde son angle en pause.
private struct PlayerVinyl: View {
    var track: Track
    var size: CGFloat
    var playing: Bool

    var body: some View {
        SpinningDisc(spinning: playing, secondsPerTurn: 7) {
            VinylDisc(size: size, labelFraction: 0.34, hole: 7) {
                Artwork(track.thumbnailPath, seed: track.album ?? track.title, shape: .circle)
            }
            .overlay(Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.30), .white.opacity(0.04), .white.opacity(0.14)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
        }
    }
}
