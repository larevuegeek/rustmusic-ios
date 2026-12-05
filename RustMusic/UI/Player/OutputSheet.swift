import AVFoundation
import AVKit
import Combine
import SwiftUI

/// Ce que montre la partie « Sur le réseau » du choix de sortie.
private enum Devices {
    case searching
    /// Le compte n'est pas administrateur : les appareils de la maison lui sont fermés.
    case notAdmin
    /// AirPlay et UPnP sont coupés sur le serveur.
    case disabled(NetworkSettings)
    case found([NetworkDevice])
    case failed(String)
}

extension NetworkDevice {
    /// L'icône d'un appareil : AirPlay, ou une enceinte (UPnP, Sonos).
    fileprivate var icon: String { isAirplay ? "airplayaudio" : "hifispeaker.fill" }

    /// « AirPlay · Apple TV », « UPnP · Denon AVR-X2700H ».
    fileprivate var detail: String {
        let product = [manufacturer, model].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: " ")
        return [isAirplay ? "AirPlay" : "UPnP", product].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// L'icône du bouton « Écouter sur… » selon la sortie.
func outputIcon(_ remote: Bool) -> String { remote ? "hifispeaker.2.fill" : "hifispeaker.fill" }

/// Cet appareil, dans les textes : « ce téléphone » ou « cette tablette ».
private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

/// Où joue cet iPhone : haut-parleur, casque, enceinte Bluetooth ou AirPlay choisie dans iOS.
private func currentRouteName() -> String {
    AVAudioSession.sharedInstance().currentRoute.outputs.first?.portName ?? ""
}

/// Les changements de sortie d'iOS (casque branché, AirPlay choisi…), reçus sur le fil principal.
private let routeChanges = NotificationCenter.default
    .publisher(for: AVAudioSession.routeChangeNotification)
    .receive(on: DispatchQueue.main)

/// « Écouter sur… » : cet iPhone, ou un appareil du réseau (AirPlay, UPnP/DLNA, Sonos) que le
/// serveur fait jouer. Choisir un appareil y envoie la file et la position en cours. Pour cet
/// iPhone, le choix natif d'iOS (AirPlay depuis le téléphone, Bluetooth) est proposé aussi.
struct OutputSheet: View {
    @Environment(Player.self) private var player
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm
    @Environment(\.dismiss) private var dismiss
    @State private var devices = Devices.searching
    @State private var search = 0
    /// L'appareil en cours de connexion (« » : cet iPhone).
    @State private var connecting: String?
    @State private var problem: String?
    @State private var enabling = false
    @State private var route = RoutePickerTrigger()
    /// La sortie d'iOS, tenue à jour : elle change quand on en choisit une dans le choix natif.
    @State private var routeName = currentRouteName()

    var body: some View {
        let output = player.output
        RmSheet {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Écouter sur").rmStyle(.titleMedium)
                    Text(problem ?? intro)
                        .rmStyle(.bodySmall)
                        .foregroundStyle(problem != nil ? rm.danger : rm.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)

                Grouped {
                    OutputRow(
                        icon: isPad ? "ipad" : "iphone",
                        title: isPad ? String(localized: "Cette tablette") : String(localized: "Ce téléphone"),
                        detail: String(localized: "Haut-parleur, casque ou Bluetooth"),
                        selected: output == nil,
                        busy: connecting == ""
                    ) { listenHere() }
                    Separator(start: 56)
                    // Le choix natif d'iOS : AirPlay depuis le téléphone, Bluetooth, casque
                    OutputRow(
                        icon: "airplayaudio",
                        title: String(localized: "AirPlay et Bluetooth"),
                        detail: routeName,
                        selected: false,
                        busy: false,
                        trailing: "chevron.right"
                    ) { route.open() }
                    .background(RoutePickerHost(trigger: route).frame(width: 1, height: 1).opacity(0.01), alignment: .trailing)
                }

                HStack {
                    GroupLabel(String(localized: "Sur le réseau", comment: "Les appareils du réseau local (AirPlay, UPnP)"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if case .found = devices { refresh } else if case .failed = devices { refresh }
                }
                .frame(minHeight: 36)
                .padding(.leading, 24)
                .padding(.trailing, 12)
                .padding(.top, 22)
                .padding(.bottom, 6)

                network(output)
            }
            .animation(.easeOut(duration: 0.2), value: connecting)
        }
        .task(id: search) { await discover() }
        .onReceive(routeChanges) { _ in routeName = currentRouteName() }
    }

    /// Ce que fait le choix d'un appareil du réseau.
    private var intro: String {
        isPad
            ? String(localized: "La musique part du serveur vers l'appareil choisi ; cette tablette devient la télécommande.")
            : String(localized: "La musique part du serveur vers l'appareil choisi ; ce téléphone devient la télécommande.")
    }

    private var refresh: some View {
        Button { search += 1 } label: {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(rm.secondary)
                .frame(width: 36, height: 36)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Chercher à nouveau")
    }

    @ViewBuilder
    private func network(_ output: NetworkDevice?) -> some View {
        switch devices {
        case .searching:
            HStack(spacing: 14) {
                ProgressView().tint(rm.accent).controlSize(.small)
                Text("Recherche des appareils…").rmStyle(.bodyMedium).foregroundStyle(rm.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        case .notAdmin:
            OutputNote(text: String(localized: "Les appareils de la maison sont réservés aux administrateurs du serveur."))
        case .disabled(let settings):
            VStack(alignment: .leading, spacing: 4) {
                OutputNote(text: String(localized: "AirPlay et UPnP sont désactivés sur le serveur : il ne cherche pas les appareils du réseau."))
                PrimaryButton(String(localized: "Activer AirPlay et UPnP"), icon: "hifispeaker.2.fill", busy: enabling, wide: true) {
                    enable(settings)
                }
                .padding(.horizontal, 20)
            }
        case .failed(let message):
            OutputNote(text: message, danger: true)
        case .found(let list):
            if list.isEmpty {
                OutputNote(text: String(localized: "Aucun appareil trouvé. Vérifiez qu'il est allumé et sur le même réseau que le serveur."))
            } else {
                Grouped {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, device in
                        if i > 0 { Separator(start: 56) }
                        OutputRow(
                            icon: device.icon, title: device.name, detail: device.detail,
                            selected: output?.id == device.id, busy: connecting == device.id
                        ) { listen(on: device) }
                    }
                }
            }
        }
    }

    private func discover() async {
        devices = .searching
        do {
            let settings = try await player.networkSettings()
            if !settings.upnp && !settings.airplay {
                devices = .disabled(settings)
            } else {
                devices = .found(try await player.discoverDevices())
            }
        } catch {
            if error.isCancellation { return }
            let code = (error as? ApiError)?.httpCode
            devices = code == 403 || code == 401 ? .notAdmin : .failed(error.readable)
        }
    }

    private func enable(_ settings: NetworkSettings) {
        guard !enabling else { return }
        enabling = true
        problem = nil
        Task {
            do {
                _ = try await player.enableNetworkPlayers(settings)
                search += 1
            } catch {
                problem = error.readable
            }
            enabling = false
        }
    }

    private func listenHere() {
        if player.output == nil { return dismiss() }
        guard connecting == nil else { return }
        connecting = ""
        Task {
            _ = await player.switchOutput(nil)
            connecting = nil
            dismiss()
            nav.show(isPad ? String(localized: "Lecture sur cette tablette") : String(localized: "Lecture sur ce téléphone"))
        }
    }

    private func listen(on device: NetworkDevice) {
        if player.output?.id == device.id { return dismiss() }
        // Une seule connexion à la fois
        guard connecting == nil else { return }
        connecting = device.id
        problem = nil
        Task {
            let error = await player.switchOutput(device)
            connecting = nil
            if let error {
                problem = error
            } else {
                dismiss()
                nav.show(String(localized: "Lecture sur \(device.name)", comment: "La musique joue maintenant sur cet appareil du réseau"))
            }
        }
    }
}

private struct OutputNote: View {
    var text: String
    var danger = false
    @Environment(\.palette) private var rm

    var body: some View {
        Text(text)
            .rmStyle(.bodyMedium)
            .foregroundStyle(danger ? rm.danger : rm.secondary)
            .padding(.horizontal, 24)
            .padding(.vertical, 10)
    }
}

/// Une sortie : icône, nom et détail ; la choisie cochée, celle qui se connecte avec un indicateur.
private struct OutputRow: View {
    var icon: String
    var title: String
    var detail: String
    var selected: Bool
    var busy: Bool
    var trailing: String? = nil
    var action: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(selected ? rm.accentText : rm.secondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .rmStyle(.bodyLarge)
                        .foregroundStyle(selected ? rm.accentText : rm.label)
                        .lineLimit(1)
                    if !detail.isEmpty {
                        Text(detail).rmStyle(.bodySmall).foregroundStyle(rm.secondary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Group {
                    if busy {
                        ProgressView().tint(rm.accent).controlSize(.small)
                    } else if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(rm.accentText)
                    } else if let trailing {
                        Image(systemName: trailing)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(rm.secondary)
                    }
                }
                .frame(width: 20)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
        .buttonStyle(RowPressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel(selected ? String(localized: "\(title), choisi", comment: "VoiceOver : la sortie audio choisie") : title)
    }
}

// MARK: - Choix natif d'iOS (AirPlay, Bluetooth)

/// Ouvre le choix de sortie natif d'iOS depuis une ligne de l'app : `AVRoutePickerView` n'a pas
/// d'API pour s'ouvrir, on touche son bouton (caché derrière la ligne).
fileprivate final class RoutePickerTrigger {
    fileprivate weak var picker: AVRoutePickerView?

    func open() {
        picker?.subviews.compactMap { $0 as? UIButton }.first?.sendActions(for: .touchUpInside)
    }
}

/// Le `AVRoutePickerView` caché derrière la ligne « AirPlay et Bluetooth ».
private struct RoutePickerHost: UIViewRepresentable {
    var trigger: RoutePickerTrigger

    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = false
        trigger.picker = view
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {
        trigger.picker = view
    }
}

extension View {
    /// « Écouter sur… » : le choix de sortie en feuille, ouvert par `isPresented`.
    func outputPicker(isPresented: Binding<Bool>) -> some View {
        sheet(isPresented: isPresented) { OutputSheet() }
    }
}
