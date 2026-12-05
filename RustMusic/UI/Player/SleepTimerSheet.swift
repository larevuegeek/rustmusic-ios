import SwiftUI

/// Les durées et les textes de la minuterie (minutes, temps restant, heure d'arrêt).
nonisolated enum SleepTimes {
    /// Durées proposées, en minutes.
    static let presets = [5, 15, 30, 45, 60, 90]
    /// Bornes de la durée personnalisée, en minutes (12 h au plus).
    static let customRange = 5...720

    /// Temps restant, en entier : « 4:59 », « 1:29:59 ».
    static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// Temps restant, court, pour l'intérieur du bouton : « 4:59 », « 45 », « 1h29 ». Au-delà de
    /// dix minutes, les minutes sont arrondies au-dessus, la retenue passant aux heures (1:59:30 →
    /// « 2h00 », pas « 1h00 » comme sur Android).
    static func short(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        if s < 600 { return String(format: "%d:%02d", s / 60, s % 60) }
        let minutes = (s + 59) / 60
        if s < 3600 { return "\(minutes)" }
        return String(
            localized: "\(minutes / 60)h\(twoDigits(minutes % 60))",
            comment: "Temps restant de la minuterie, très court (« 1h29 ») : heures, puis minutes sur deux chiffres"
        )
    }

    /// « 20 min », « 1 h », « 1 h 15 ».
    static func label(_ minutes: Int) -> String {
        if minutes < 60 { return String(localized: "\(minutes) min", comment: "Durée de la minuterie, en minutes") }
        if minutes % 60 == 0 { return String(localized: "\(minutes / 60) h", comment: "Durée de la minuterie, en heures pleines") }
        return String(
            localized: "\(minutes / 60) h \(twoDigits(minutes % 60))",
            comment: "Durée de la minuterie (« 1 h 15 ») : heures, puis minutes sur deux chiffres"
        )
    }

    /// Le libellé d'une durée proposée : « 15 minutes », « 1 heure », « 1 h 30 ».
    static func presetLabel(_ minutes: Int) -> String {
        minutes < 60 ? String(localized: "\(minutes) minutes", comment: "Durée proposée par la minuterie")
            : minutes == 60 ? String(localized: "1 heure", comment: "Durée proposée par la minuterie") : label(minutes)
    }

    /// « 05 » : les minutes d'une heure, sur deux chiffres.
    private static func twoDigits(_ n: Int) -> String { String(format: "%02d", n) }

    /// L'heure d'arrêt dans `minutes` : « 23:15 ».
    static func until(_ minutes: Int, from now: Date = .now) -> String {
        now.addingTimeInterval(Double(minutes) * 60).formatted(date: .omitted, time: .shortened)
    }

    /// Pas du réglage : 5 min jusqu'à 2 h, puis 15 min (jusqu'à 12 h).
    static func stepUp(_ minutes: Int) -> Int { min(minutes < 120 ? minutes + 5 : minutes + 15, customRange.upperBound) }
    static func stepDown(_ minutes: Int) -> Int { max(minutes <= 120 ? minutes - 5 : minutes - 15, customRange.lowerBound) }

    /// Une durée personnalisée gardée, ramenée dans les bornes.
    static func clamp(_ minutes: Int) -> Int { min(max(minutes, customRange.lowerBound), customRange.upperBound) }
}

/// Bouton de la minuterie, dans la barre du lecteur : une lune en verre. Quand la minuterie
/// tourne, un anneau d'accent se vide avec le temps et le temps restant s'affiche au centre
/// (la lune d'accent pour « Fin du morceau »). Même taille que les autres boutons : le titre ne bouge pas.
struct SleepButton: View {
    var action: () -> Void
    @Environment(Player.self) private var player
    @Environment(\.palette) private var rm

    var body: some View {
        switch player.sleep {
        case nil:
            GlassCircle("moon.zzz.fill", label: String(localized: "Minuterie"), iconSize: 17, action: action)
        case .endOfTrack:
            ring(fraction: 1) {
                Image(systemName: "moon.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(rm.accent)
            }
            .accessibilityLabel("Minuterie : fin du morceau")
        case .at(let endsAt, let total):
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = max(0, endsAt.timeIntervalSince(context.date))
                ring(fraction: total > 0 ? left / total : 0) {
                    Text(SleepTimes.short(left))
                        .font(.rm(.mono, size: 11, weight: .medium, relativeTo: .caption2))
                        .tracking(-0.3)
                        .foregroundStyle(onPlayer)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .animation(.linear(duration: 1), value: left)
            }
            .accessibilityLabel("Minuterie")
        }
    }

    private func ring<Content: View>(fraction: Double, @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) {
            content()
                .frame(width: 42, height: 42)
                .background(ProgressRing(fraction: fraction, color: rm.accent, trackColor: rm.accent.opacity(0.18), inset: 2))
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
    }
}

/// Choix de la minuterie : une durée (le son baisse doucement à la fin), ou la fin du morceau.
struct SleepTimerSheet: View {
    @Environment(Player.self) private var player
    @Environment(SessionStore.self) private var store
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm
    @Environment(\.dismiss) private var dismiss
    @State private var custom = false

    var body: some View {
        RmSheet {
            Group {
                if custom {
                    CustomDuration(initial: store.session.sleepCustomMin, onBack: { custom = false }) { min in
                        store.update { $0.sleepCustomMin = min }
                        player.sleepIn(minutes: min)
                        close(stopsIn(min))
                    }
                    .transition(.opacity)
                } else {
                    choices.transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: custom)
        }
    }

    /// « Arrêt dans 20 min », une fois la minuterie lancée.
    private func stopsIn(_ minutes: Int) -> String {
        String(localized: "Arrêt dans \(SleepTimes.label(minutes))", comment: "La minuterie vient d'être lancée (« Arrêt dans 20 min »)")
    }

    private func close(_ message: String) {
        dismiss()
        nav.show(message)
    }

    private var choices: some View {
        let timer = player.sleep
        return VStack(alignment: .leading, spacing: 0) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 2) {
                    Text("Minuterie").rmStyle(.titleMedium)
                    Text(status(timer, now: context.date))
                        .rmStyle(.bodySmall)
                        .foregroundStyle(timer != nil ? rm.accentText : rm.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }

            if let timer {
                Grouped {
                    if case .at = timer {
                        MenuRow(String(localized: "Ajouter 5 minutes"), icon: "goforward.5") { player.extendSleep(minutes: 5) }
                        Separator(start: 52)
                    }
                    MenuRow(String(localized: "Désactiver", comment: "Arrêter la minuterie"), icon: "xmark", tint: rm.danger) {
                        player.cancelSleep()
                        close(String(localized: "Minuterie désactivée"))
                    }
                }
                .padding(.bottom, 12)
            }

            Grouped {
                // L'heure d'arrêt de chaque durée suit l'horloge tant que la feuille est ouverte
                TimelineView(.everyMinute) { context in
                    VStack(spacing: 0) {
                        ForEach(Array(SleepTimes.presets.enumerated()), id: \.element) { i, min in
                            if i > 0 { Separator(start: 16) }
                            SleepChoice(text: SleepTimes.presetLabel(min), until: SleepTimes.until(min, from: context.date)) {
                                player.sleepIn(minutes: min)
                                close(stopsIn(min))
                            }
                        }
                    }
                }
                Separator(start: 16)
                SleepChoice(
                    text: String(localized: "Fin du morceau", comment: "Minuterie : s'arrêter à la fin du morceau"),
                    until: nil, selected: timer == .endOfTrack
                ) {
                    player.sleepAtEndOfTrack()
                    close(String(localized: "Arrêt à la fin du morceau"))
                }
                Separator(start: 16)
                Button { custom = true } label: {
                    HStack(spacing: 6) {
                        Text("Personnalisée").rmStyle(.bodyLarge).frame(maxWidth: .infinity, alignment: .leading)
                        Text(SleepTimes.label(store.session.sleepCustomMin)).rmStyle(.bodyMedium).foregroundStyle(rm.secondary)
                        DisclosureChevron(color: rm.secondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .contentShape(.rect)
                }
                .buttonStyle(RowPressStyle())
            }
        }
    }

    private func status(_ timer: SleepTimer?, now: Date) -> String {
        switch timer {
        case .at(let endsAt, _):
            let left = max(0, endsAt.timeIntervalSince(now))
            let at = endsAt.formatted(date: .omitted, time: .shortened)
            return String(
                localized: "Arrêt dans \(SleepTimes.clock(left)), à \(at)",
                comment: "Minuterie en cours : le temps restant (« 4:59 »), puis l'heure d'arrêt"
            )
        case .endOfTrack:
            return String(localized: "Arrêt à la fin du morceau")
        case nil:
            return String(localized: "La musique s'arrête doucement à l'heure choisie.")
        }
    }
}

/// Une durée proposée, avec son heure d'arrêt (« jusqu'à 23:15 »).
private struct SleepChoice: View {
    var text: String
    var until: String?
    var selected = false
    var action: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        Button(action: action) {
            HStack {
                Text(text).rmStyle(.bodyLarge).frame(maxWidth: .infinity, alignment: .leading)
                if let until {
                    Text("jusqu'à \(until)").rmStyle(.bodyMedium).foregroundStyle(rm.secondary)
                }
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(rm.accent)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(.rect)
        }
        .buttonStyle(RowPressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Durée personnalisée : la durée en grand entre « − » et « + » (appui long : défile vite),
/// l'heure d'arrêt dessous, et « Lancer la minuterie ».
private struct CustomDuration: View {
    var onBack: () -> Void
    var onStart: (Int) -> Void
    @State private var min: Int
    @Environment(\.palette) private var rm

    init(initial: Int, onBack: @escaping () -> Void, onStart: @escaping (Int) -> Void) {
        self.onBack = onBack
        self.onStart = onStart
        _min = State(initialValue: SleepTimes.clamp(initial))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(rm.label)
                        .frame(width: 40, height: 40)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Retour")
                Text("Durée personnalisée").rmStyle(.titleMedium)
                Spacer()
            }
            .padding(.leading, 8)
            .padding(.trailing, 20)
            .padding(.top, 12)
            .padding(.bottom, 4)

            HStack {
                SleepStepButton(
                    icon: "minus", label: String(localized: "Moins", comment: "Raccourcir la durée de la minuterie"),
                    enabled: min > SleepTimes.customRange.lowerBound
                ) { min = SleepTimes.stepDown(min) }
                VStack(spacing: 2) {
                    Text(SleepTimes.label(min))
                        .font(.rm(.text, size: 40, weight: .regular, relativeTo: .largeTitle))
                        .foregroundStyle(rm.label)
                        .lineLimit(1)
                        .contentTransition(.numericText(value: Double(min)))
                    TimelineView(.everyMinute) { context in
                        Text("jusqu'à \(SleepTimes.until(min, from: context.date))").rmStyle(.bodyMedium).foregroundStyle(rm.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .animation(.snappy, value: min)
                SleepStepButton(
                    icon: "plus", label: String(localized: "Plus", comment: "Allonger la durée de la minuterie"),
                    enabled: min < SleepTimes.customRange.upperBound
                ) { min = SleepTimes.stepUp(min) }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)

            PrimaryButton(String(localized: "Lancer la minuterie"), icon: "moon.zzz.fill", wide: true) { onStart(min) }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
        }
    }
}

/// Bouton rond « − » / « + » : un appui fait un pas, un appui long défile (répétition native).
private struct SleepStepButton: View {
    var icon: String
    var label: String
    var enabled: Bool
    var step: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        Button(action: step) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(enabled ? rm.accent : rm.secondary.opacity(0.4))
                .frame(width: 52, height: 52)
                .background(rm.label.opacity(enabled ? 0.08 : 0.04), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(PressableStyle(scale: 0.92))
        .buttonRepeatBehavior(.enabled)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}
