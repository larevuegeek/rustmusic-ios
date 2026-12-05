import SwiftUI

/// L'accueil : choix du serveur, connexion (mot de passe, double authentification, appairage
/// par code ou QR code), puis choix du profil. La coquille ouvre l'app dès qu'un profil est choisi.
///
/// `pairURL` : lien d'appairage reçu (`rustmusic://pair?...`), remis à nil une fois pris.
struct OnboardingScreen: View {
    @Binding var pairURL: URL?

    @Environment(AppContainer.self) private var app
    @State private var model: OnboardingModel?

    var body: some View {
        ZStack {
            GlowBackdrop()
            if let model {
                OnboardingContent(model: model, pairURL: $pairURL)
            }
        }
        .onAppear {
            guard model == nil else { return }
            let m = OnboardingModel(app: app)
            model = m
            m.restart()
        }
    }
}

private struct OnboardingContent: View {
    @Bindable var model: OnboardingModel
    @Binding var pairURL: URL?

    @Environment(SessionStore.self) private var store

    var body: some View {
        let step = model.step.underlying
        NavigationStack {
            GeometryReader { geo in
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            stepView(step)
                        }
                        .frame(maxWidth: 460)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 40)
                        .frame(maxWidth: .infinity, minHeight: geo.size.height)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .scrollBounceBehavior(.basedOnSize)
                    // Clavier ouvert : le champ et le bouton de l'étape restent visibles au-dessus
                    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo(StepButton.anchor, anchor: .bottom)
                        }
                    }
                }
            }
            .id(step.screenKey)
            .transition(.opacity)
            .toolbar {
                if step != .server, !step.isProfiles {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { model.back() } label: { Image(systemName: "chevron.left") }
                            .accessibilityLabel("Retour")
                    }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .background(Color.clear)
            .containerBackground(.clear, for: .navigation)
        }
        .animation(.easeInOut(duration: 0.3), value: step.screenKey)
        // Le scan prend tout l'écran, par-dessus l'étape d'où l'on vient
        .fullScreenCover(isPresented: Binding(
            get: { model.step.isScan },
            set: { if !$0, model.step.isScan { model.back() } }
        )) {
            ScanStep(model: model)
        }
        // Lien d'appairage : pris dès que rien d'autre n'est en cours, et marqué lu seulement alors.
        // Compte déjà ouvert : la coquille l'écarte elle-même.
        .task(id: PairLinkTrigger(link: pairURL, busy: model.busy)) {
            guard let url = pairURL, !model.busy, !store.session.isSignedIn else { return }
            if model.handleURL(url) { pairURL = nil }
        }
        .onChange(of: store.session.isSignedIn) { _, signedIn in
            model.sessionChanged(signedIn: signedIn)
        }
    }

    /// Ce qui relance la prise du lien d'appairage : un nouveau lien, ou la fin d'une action.
    private struct PairLinkTrigger: Hashable {
        var link: URL?
        var busy: Bool
    }

    @ViewBuilder
    private func stepView(_ step: OnboardingStep) -> some View {
        switch step {
        case .server: ServerStep(model: model)
        case .login(let url, let name): LoginStep(model: model, url: url, name: name)
        case .twoFactor(_, let challenge): TwoFactorStep(model: model, challenge: challenge)
        case .pair(let url, let name): PairStep(model: model, url: url, name: name)
        case .profiles(let profils): ProfilesStep(model: model, profils: profils)
        case .scan: EmptyView()
        }
    }
}

// MARK: - Pièces communes des étapes

/// Apparition échelonnée : fondu et léger glissement vers le haut.
private struct Rise: ViewModifier {
    var order: Int
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 22)
            .onAppear {
                withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.56).delay(Double(order) * 0.09)) { shown = true }
            }
    }
}

extension View {
    /// Apparition échelonnée d'un élément de l'accueil (`order` : son rang).
    func rise(_ order: Int) -> some View { modifier(Rise(order: order)) }
}

/// Le logo en tête d'étape.
struct StepLogo: View {
    var body: some View { RustMusicIcon(size: 72).rise(0) }
}

/// Titre de page : surtitre vert espacé, titre extra-gras serré (comme le logotype), sous-titre adouci.
struct StepTitle: View {
    var title: String
    var subtitle: String
    var eyebrow: String?

    @Environment(\.palette) private var rm

    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: 24)
            if let eyebrow {
                Overline(eyebrow, tracking: 0.18).rise(1)
                Spacer().frame(height: 10)
            }
            Text(title)
                .font(.rm(.text, size: 30, weight: .extraBold, relativeTo: .largeTitle))
                .tracking(-0.04 * 30)
                .lineSpacing(2)
                .multilineTextAlignment(.center)
                .foregroundStyle(rm.label)
                .rise(1)
            Spacer().frame(height: 10)
            Text(subtitle)
                .rmStyle(.bodyMedium)
                .foregroundStyle(rm.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
                .fixedSize(horizontal: false, vertical: true)
                .rise(2)
            Spacer().frame(height: 28)
        }
    }
}

/// Message d'erreur d'une étape, centré en rouge.
struct StepError: View {
    var error: String?
    @Environment(\.palette) private var rm

    var body: some View {
        if let error {
            Text(error)
                .rmStyle(.bodySmall)
                .foregroundStyle(rm.danger)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .transition(.opacity)
        }
    }
}

/// Le bouton principal d'une étape : pleine largeur, sous les champs.
struct StepButton: View {
    var text: String
    var busy: Bool
    var enabled: Bool = true
    var trailing: String? = "arrow.right"
    var action: () -> Void

    /// Ce que l'écran garde visible quand le clavier s'ouvre.
    static let anchor = "step-submit"

    var body: some View {
        PrimaryButton(text, trailingIcon: trailing, enabled: enabled, busy: busy, wide: true, action: action)
            .padding(.top, 6)
            .id(Self.anchor)
    }
}

/// Les deux autres façons de se connecter : côte à côte s'il y a la place (iPad), l'une sous l'autre sur un iPhone.
struct AltButtons: View {
    var onScan: () -> Void
    var onPair: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let layout = sizeClass == .regular ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
        layout {
            GhostButton(String(localized: "Scanner un QR code"), icon: "qrcode.viewfinder", wide: true, action: onScan)
            GhostButton(String(localized: "Code d'appairage"), icon: "key.fill", wide: true, action: onPair)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Remarque discrète sous les boutons, précédée d'une icône d'information.
struct InfoNote: View {
    var text: String
    @Environment(\.palette) private var rm

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "info.circle.fill").font(.system(size: 13))
            Text(text).rmStyle(.bodySmall).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(rm.tertiary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Verre

/// Carte « verre liquide » : les lueurs du fond réfractées au travers (verre natif d'iOS 26),
/// voile sombre, reflet diagonal et liseré spéculaire (vif en haut à gauche, éteint au milieu,
/// rappel en bas à droite).
struct PremiumCard<Content: View>: View {
    @ViewBuilder var content: Content

    @Environment(\.palette) private var rm

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let sheen: [Color] = rm.isDark
            ? [.white.opacity(0.13), .clear, .white.opacity(0.06)]
            : [.white.opacity(0.7), .white.opacity(0.45), .white.opacity(0.6)]
        let rim: [Color] = rm.isDark
            ? [.white.opacity(0.6), .white.opacity(0.08), .white.opacity(0.3)]
            : [.white, rm.border, .white]
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(20)
            .frame(maxWidth: .infinity)
            .background {
                ZStack {
                    shape.fill(rm.background.opacity(rm.isDark ? 0.16 : 0.25))
                    shape.fill(LinearGradient(colors: sheen, startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .allowsHitTesting(false)
            }
            .glassEffect(.regular, in: shape)
            .overlay {
                shape.strokeBorder(LinearGradient(colors: rim, startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

/// Pastille en verre : voile clair dégradé et liseré lumineux en haut, comme la carte.
struct GlassTile<Content: View>: View {
    var size: CGFloat
    var radius: CGFloat
    @ViewBuilder var content: Content

    @Environment(\.palette) private var rm

    var body: some View {
        let dark = rm.isDark
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .frame(width: size, height: size)
            .background(
                LinearGradient(colors: [.white.opacity(dark ? 0.10 : 0.6), .white.opacity(dark ? 0.03 : 0.3)], startPoint: .top, endPoint: .bottom),
                in: shape
            )
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(dark ? 0.22 : 0.8), .white.opacity(dark ? 0.04 : 0.4)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
            )
    }
}

extension View {
    /// Encart posé dans la carte en verre (serveurs trouvés, serveur choisi) : voile blanc uni, liseré clair.
    func glassInset(cornerRadius: CGFloat, dark: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background(.white.opacity(dark ? 0.05 : 0.35), in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(dark ? 0.08 : 0.5), lineWidth: 1))
    }

    /// Fond des pilules dorées (formats audio, badge « Admin ») : or très atténué, en aplat, sans bordure.
    func onboardingGoldPill() -> some View {
        background(Color.gold.opacity(0.12), in: Capsule())
    }
}

/// Fond : quelques lueurs colorées très douces qui dérivent lentement, sur un noir profond.
private struct GlowBackdrop: View {
    @Environment(\.palette) private var rm
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var t: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            // Taille des lueurs plafonnée à celle d'un téléphone : sur iPad, elles ne noient plus tout l'écran
            let unit = min(w, 420)
            let cx = w / 2
            let strength: Double = (rm.isDark ? 1 : 0.6) * 0.7
            ZStack {
                rm.background
                glow(rm.accent, 0.30 * strength, CGPoint(x: w * (0.12 + 0.06 * t), y: h * 0.14), 0.75 * unit)
                // Deux lueurs derrière la carte (placées depuis le centre), pour que le verre ait de la couleur à réfracter.
                glow(rm.accent, 0.32 * strength, CGPoint(x: cx - unit * (0.30 - 0.10 * t), y: h * 0.50), 0.45 * unit)
                glow(Color(hex: 0x14B8A6), 0.30 * strength, CGPoint(x: cx + unit * (0.32 - 0.08 * t), y: h * (0.62 + 0.04 * t)), 0.48 * unit)
                glow(Color(hex: 0x6366F1), 0.5 * strength, CGPoint(x: w * 0.8, y: h * (0.82 - 0.05 * t)), 0.7 * unit)
                glow(.gold, 0.10 * strength, CGPoint(x: w * (0.08 + 0.05 * t), y: h * 0.86), 0.5 * unit)
                if rm.isDark {
                    // « Noir profond » : vignette sur les bords, fondu au noir dans la moitié basse
                    RadialGradient(colors: [.clear, .black.opacity(0.35)], center: UnitPoint(x: 0.5, y: 0.45), startRadius: 0, endRadius: max(w, h) * 0.7)
                    LinearGradient(stops: [.init(color: .clear, location: 0.5), .init(color: .black.opacity(0.45), location: 1)], startPoint: .top, endPoint: .bottom)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 16).repeatForever(autoreverses: true)) { t = 1 }
        }
    }

    private func glow(_ color: Color, _ alpha: Double, _ center: CGPoint, _ r: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(colors: [color.opacity(alpha), color.opacity(0)], center: .center, startRadius: 0, endRadius: r))
            .frame(width: r * 2, height: r * 2)
            .position(center)
    }
}
