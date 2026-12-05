import AVFoundation
import SwiftUI
import UIKit

/// Côté de la fenêtre de visée.
private let frameSide: CGFloat = 256
private let frameRadius: CGFloat = 30
/// Un code refusé est de nouveau lu après cette absence du cadre.
private let leaveFrame: TimeInterval = 1.5
/// Le temps de voir la coche se poser avant que l'appairage démarre.
private let confirmDelay: Duration = .milliseconds(450)

/// Page « Scanner le QR code » : caméra plein écran assombrie, fenêtre de visée nette avec équerres
/// vertes qui respirent et ligne de balayage ; lampe torche ; à la lecture d'un QR RustMusic,
/// les équerres se resserrent, une coche apparaît et l'appairage démarre.
struct ScanStep: View {
    var model: OnboardingModel

    @Environment(\.palette) private var rm
    @Environment(\.scenePhase) private var scenePhase

    @State private var status = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var unavailable = false
    @State private var torch = false
    @State private var hasTorch = false
    @State private var detected = false
    @State private var localError: String?
    // Le code envoyé à l'appairage, et celui qu'on ignore après un échec tant qu'il reste dans le cadre
    @State private var submitted: String?
    /// Le lien lu, en attente de la fin de la coche (abandonné si l'on quitte le scan d'ici là).
    @State private var pendingLink: URL?
    @State private var ignored: String?
    @State private var ignoredSeenAt = Date.distantPast
    @State private var hole: CGRect = .zero
    @State private var accepted = 0
    @State private var rejected = 0

    private var granted: Bool { status == .authorized }
    /// Refus définitif : seuls les Réglages peuvent rendre la caméra.
    private var denied: Bool { status == .denied || status == .restricted }
    private var onCamera: Bool { granted && !unavailable }

    var body: some View {
        ZStack {
            if onCamera {
                Color.black.ignoresSafeArea()
                CameraPreview(
                    torch: torch,
                    onRaw: onRaw,
                    onTorchAvailable: { hasTorch = $0 },
                    onUnavailable: { unavailable = true }
                )
                // Voile sombre percé à l'endroit de la fenêtre de visée
                Canvas { ctx, size in
                    ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black.opacity(0.62)))
                    if hole != .zero {
                        ctx.blendMode = .clear
                        ctx.fill(Path(roundedRect: hole, cornerRadius: frameRadius, style: .continuous), with: .color(.black))
                    }
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            } else {
                rm.background.ignoresSafeArea()
            }

            VStack(spacing: 0) {
                HStack {
                    ScanCircleButton(icon: "chevron.left", label: String(localized: "Retour"), onCamera: onCamera) { model.back() }
                    Spacer()
                    if onCamera && hasTorch {
                        ScanCircleButton(icon: torch ? "flashlight.on.fill" : "flashlight.off.fill", label: String(localized: "Lampe torche"), onCamera: onCamera, active: torch) {
                            torch.toggle()
                        }
                    }
                }
                Spacer()

                if onCamera {
                    Viewfinder(detected: detected)
                        .frame(width: frameSide, height: frameSide)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("scan")) } action: { hole = $0 }
                    Spacer().frame(height: 30)
                    Text("Scanner le QR code").rmStyle(.headlineSmall).foregroundStyle(.white)
                    Spacer().frame(height: 8)
                    Text("Visez le QR code de Réglages › Applications mobiles, sur l'interface web du serveur.")
                        .rmStyle(.bodyMedium)
                        .foregroundStyle(.white.opacity(0.72))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 320)
                    Spacer().frame(height: 18)
                    ZStack {
                        if model.busy {
                            StatusPill(text: String(localized: "Appairage en cours…"), busy: true)
                        } else if let error = model.error {
                            StatusPill(text: error, onRetry: ignored != nil ? { ignored = nil } : nil)
                        } else if let localError {
                            StatusPill(text: localError)
                        }
                    }
                    .frame(height: 40)
                    .animation(.easeInOut(duration: 0.2), value: model.busy)
                } else {
                    CameraBlocked(unavailable: unavailable, denied: denied, onAllow: allow)
                }

                Spacer()
                ScanPillButton(text: String(localized: "Saisir un code à la place"), icon: "keyboard", onCamera: onCamera) {
                    if case .scan(let back) = model.step, case .pair = back { model.go(back) } else { model.go(.pair(url: nil, name: nil)) }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .coordinateSpace(.named("scan"))
        .sensoryFeedback(.success, trigger: accepted)
        .sensoryFeedback(.error, trigger: rejected)
        .onAppear {
            status = AVCaptureDevice.authorizationStatus(for: .video)
            if status == .notDetermined { allow() }
        }
        // Retour des Réglages d'iOS : la permission a pu changer
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { status = AVCaptureDevice.authorizationStatus(for: .video) }
        }
        .task(id: pendingLink) {
            guard let link = pendingLink else { return }
            try? await Task.sleep(for: confirmDelay)
            guard !Task.isCancelled else { return }
            pendingLink = nil
            // Une autre action a démarré entre-temps (lien d'appairage reçu) : on reprend la visée
            if !model.handleURL(link) { detected = false }
        }
        // L'appairage a échoué (chaque erreur a son numéro, même si le message est identique) : on
        // reprend la visée, sans renvoyer ce code-là tant qu'il est devant la caméra
        .onChange(of: model.errorId) {
            guard detected, !model.busy else { return }
            detected = false
            ignored = submitted
            ignoredSeenAt = .now
        }
    }

    private func allow() {
        if denied {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        } else {
            Task {
                _ = await AVCaptureDevice.requestAccess(for: .video)
                status = AVCaptureDevice.authorizationStatus(for: .video)
            }
        }
    }

    private func onRaw(_ raw: String) {
        if detected || model.busy { return }
        let now = Date.now
        if raw == ignored, now.timeIntervalSince(ignoredSeenAt) < leaveFrame {
            ignoredSeenAt = now // toujours dans le cadre : on attend qu'il en sorte, ou « Réessayer »
            return
        }
        ignored = nil
        if raw.hasPrefix("rustmusic://"), let url = URL(string: raw) {
            detected = true
            localError = nil
            submitted = raw
            accepted += 1
            pendingLink = url
        } else {
            rejected += 1
            localError = String(localized: "Ce QR code ne vient pas d'un serveur RustMusic")
            ignored = raw
            ignoredSeenAt = now
        }
    }
}

/// Fenêtre de visée : équerres vertes qui respirent, liseré de verre, ligne de balayage ; coche à la lecture.
private struct Viewfinder: View {
    var detected: Bool

    @Environment(\.palette) private var rm
    @State private var sweep = false
    @State private var breathe = false

    var body: some View {
        let lock: CGFloat = detected ? 1 : 0
        ZStack {
            ZStack {
                // Liseré de verre et voile vert à la lecture
                RoundedRectangle(cornerRadius: frameRadius, style: .continuous)
                    .inset(by: 2)
                    .stroke(.white.opacity(0.2 * (1 - lock)), lineWidth: 1)
                RoundedRectangle(cornerRadius: frameRadius, style: .continuous)
                    .fill(rm.accent.opacity(0.22 * lock))
                Brackets(radius: frameRadius, arm: 44, inset: 2)
                    .stroke(rm.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            .scaleEffect(detected ? 0.95 : (breathe ? 1.03 : 1))

            // Ligne de balayage, avec un halo doux
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                let margin = frameRadius * 0.7
                let y = h * (0.14 + 0.72 * (sweep ? 1 : 0))
                ZStack {
                    LinearGradient(colors: [.clear, rm.accent.opacity(0.22), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 52)
                    LinearGradient(colors: [.clear, rm.accent, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(height: 2)
                }
                .frame(width: w - margin * 2)
                .position(x: w / 2, y: y)
            }
            .opacity(1 - lock)

            Image(systemName: "checkmark")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(rm.onAccent)
                .frame(width: 68, height: 68)
                .background(rm.accent, in: Circle())
                .scaleEffect(0.5 + 0.5 * lock)
                .opacity(lock)
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.55), value: detected)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.9).repeatForever(autoreverses: true)) { sweep = true }
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) { breathe = true }
        }
    }
}

/// Les quatre équerres : bras vertical, coin arrondi, bras horizontal.
private struct Brackets: Shape {
    var radius: CGFloat
    var arm: CGFloat
    var inset: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let r = radius - inset
        let w = rect.width, h = rect.height
        /// `sx`/`sy` : sens vers l'intérieur du cadre.
        func corner(_ x: CGFloat, _ y: CGFloat, _ sx: CGFloat, _ sy: CGFloat) {
            path.move(to: CGPoint(x: x, y: y + sy * arm))
            path.addLine(to: CGPoint(x: x, y: y + sy * r))
            path.addQuadCurve(to: CGPoint(x: x + sx * r, y: y), control: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x + sx * arm, y: y))
        }
        corner(inset, inset, 1, 1)
        corner(w - inset, inset, -1, 1)
        corner(inset, h - inset, 1, -1)
        corner(w - inset, h - inset, -1, -1)
        return path
    }
}

/// Pas de caméra : permission refusée, ou aucun appareil utilisable.
private struct CameraBlocked: View {
    var unavailable: Bool
    var denied: Bool
    var onAllow: () -> Void

    @Environment(\.palette) private var rm

    var body: some View {
        VStack(spacing: 0) {
            GlassTile(size: 72, radius: 22) {
                Image(systemName: "video.slash.fill").font(.system(size: 26, weight: .medium)).foregroundStyle(rm.soft)
            }
            Spacer().frame(height: 22)
            Text(unavailable ? String(localized: "Caméra indisponible") : String(localized: "Accès à la caméra"))
                .rmStyle(.headlineSmall)
                .foregroundStyle(rm.label)
                .multilineTextAlignment(.center)
            Spacer().frame(height: 8)
            Text(unavailable
                 ? String(localized: "Aucune caméra utilisable sur cet appareil. Saisissez plutôt le code d'appairage.")
                 : String(localized: "RustMusic n'utilise la caméra que pour lire le QR code de votre serveur."))
                .rmStyle(.bodyMedium)
                .foregroundStyle(rm.secondary)
                .multilineTextAlignment(.center)
            if !unavailable {
                Spacer().frame(height: 24)
                PrimaryButton(denied ? String(localized: "Ouvrir les réglages") : String(localized: "Autoriser la caméra"), icon: "camera.fill", wide: true, action: onAllow)
            }
        }
        .frame(maxWidth: 360)
    }
}

/// Bouton rond en verre (retour, lampe). Sur la caméra : verre sombre et icône blanche.
private struct ScanCircleButton: View {
    var icon: String
    var label: String
    var onCamera: Bool
    var active: Bool = false
    var action: () -> Void

    @Environment(\.palette) private var rm

    var body: some View {
        let ink: Color = onCamera ? .white : rm.label
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(active ? .black : ink)
                .frame(width: 46, height: 46)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(active ? .regular.tint(.white.opacity(0.92)).interactive() : .regular.interactive(), in: Circle())
        .accessibilityLabel(label)
    }
}

/// Pilule en verre pour l'action secondaire du bas.
private struct ScanPillButton: View {
    var text: String
    var icon: String
    var onCamera: Bool
    var action: () -> Void

    @Environment(\.palette) private var rm

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 17, weight: .medium))
                Text(text).rmStyle(.labelLarge)
            }
            .foregroundStyle(onCamera ? .white : rm.label)
            .padding(.horizontal, 22)
            .frame(height: 50)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Capsule())
    }
}

/// Message d'état sous la visée : appairage en cours, ou erreur (avec « Réessayer » le même code).
private struct StatusPill: View {
    var text: String
    var busy: Bool = false
    var onRetry: (() -> Void)?

    @Environment(\.palette) private var rm

    var body: some View {
        let content = HStack(spacing: 8) {
            if busy {
                ProgressView().controlSize(.small).tint(rm.accent)
            } else {
                Image(systemName: "exclamationmark.circle").font(.system(size: 14, weight: .semibold)).foregroundStyle(rm.danger)
            }
            Text(text).rmStyle(.bodySmall).foregroundStyle(.white.opacity(0.92)).lineLimit(2)
            if onRetry != nil {
                Spacer().frame(width: 2)
                Text("Réessayer").rmStyle(.labelMedium).foregroundStyle(rm.accent).lineLimit(1).fixedSize()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.black.opacity(0.5), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1))

        if let onRetry {
            Button(action: onRetry) { content }
                .buttonStyle(.plain)
                .accessibilityHint("Réessayer")
        } else {
            content
        }
    }
}
