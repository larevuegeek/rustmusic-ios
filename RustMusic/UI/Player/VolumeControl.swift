import MediaPlayer
import SwiftUI

/// Le volume de l'appareil, pour le lecteur des grands écrans (et pendant l'écoute sur un appareil
/// du réseau). `remote` : celui de l'appareil du réseau qui joue (0 à 100), avec son haut-parleur
/// qui coupe et rend le son. Sinon, le volume du système (celui des touches de volume, du
/// Bluetooth, de l'AirPlay) : iOS ne le laisse régler que par sa propre réglette, `MPVolumeView`,
/// qui suit aussi les changements faits ailleurs.
struct VolumeControl: View {
    var remote: Bool
    var width: CGFloat = 112

    var body: some View {
        if remote {
            RemoteVolume(width: width)
        } else {
            SystemVolume(width: width)
        }
    }
}

/// Un appareil du réseau joue : c'est son volume qu'on règle (0 à 100), envoyé pendant le glissement.
private struct RemoteVolume: View {
    var width: CGFloat
    @Environment(Player.self) private var player
    /// Le niveau pendant le glissement (le serveur ne répond qu'après un court instant).
    @State private var dragging: Double?
    /// Le niveau d'avant la coupure, pour le rendre d'un geste.
    @State private var beforeMute = 0

    var body: some View {
        let volume = player.remoteVolume
        let enabled = volume != nil
        let level = dragging.map { Int($0.rounded()) } ?? volume ?? 0
        HStack(spacing: 4) {
            Button {
                if level == 0 {
                    set(beforeMute > 0 ? beforeMute : 33)
                } else {
                    beforeMute = level
                    set(0)
                }
            } label: {
                Image(systemName: speakerIcon(level))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(level == 0 ? 0.5 : 0.85))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 36, height: 36)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .accessibilityLabel(level == 0 ? "Rétablir le son" : "Couper le son")

            Slider(
                value: Binding(
                    get: { dragging ?? Double(volume ?? 0) },
                    set: { v in
                        dragging = v
                        set(Int(v.rounded()))
                    }
                ),
                in: 0...100
            ) { editing in
                if !editing { dragging = nil }
            }
            .tint(.white.opacity(0.9))
            .disabled(!enabled)
            .frame(width: width)
            .accessibilityLabel("Volume")
        }
    }

    private func set(_ value: Int) {
        let v = min(max(value, 0), 100)
        guard player.remoteVolume != nil, v != player.remoteVolume else { return }
        player.setRemoteVolume(v)
    }

    private func speakerIcon(_ level: Int) -> String {
        if level == 0 { return "speaker.slash.fill" }
        return level < 50 ? "speaker.wave.1.fill" : "speaker.wave.3.fill"
    }
}

/// Le volume du système, par sa réglette native, entre deux haut-parleurs.
private struct SystemVolume: View {
    var width: CGFloat

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "speaker.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
            SystemVolumeSlider()
                .frame(width: width, height: 34)
            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
        }
        .accessibilityElement(children: .contain)
    }
}

/// La réglette de volume d'iOS (`MPVolumeView`), teintée de blanc.
private struct SystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.tintColor = .white
        return view
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {}
}
