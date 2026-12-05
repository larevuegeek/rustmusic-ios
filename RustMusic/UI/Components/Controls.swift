import SwiftUI

// Les réglettes et interrupteurs de l'app : l'interrupteur natif d'iOS teinté à l'accent, et une
// réglette redessinée, au pouce rond (comme RmSlider sur Android).

/// Interrupteur de l'app : le `Toggle` natif, piste d'accent allumée, sans libellé.
struct RmSwitch: View {
    @Binding var isOn: Bool
    var enabled = true
    @Environment(\.palette) private var rm

    init(isOn: Binding<Bool>, enabled: Bool = true) {
        _isOn = isOn
        self.enabled = enabled
    }

    var body: some View {
        Toggle(String(), isOn: $isOn)
            .labelsHidden()
            .tint(rm.accent)
            .disabled(!enabled)
    }
}

/// Réglette (position du morceau) : une piste fine et un pouce rond (celui du `Slider` d'iOS 26
/// est ovale), qui grossit sous le doigt. Elle suit `value` tant qu'on ne la touche pas, et
/// n'envoie la nouvelle valeur qu'au lâcher (`onCommit`) ; `onChanging` reçoit la valeur pendant
/// le glissement (pour afficher le temps visé). `tint` : la part remplie. Pour VoiceOver, c'est
/// une réglette native.
struct RmSlider: View {
    var value: Double
    var range: ClosedRange<Double> = 0...1
    var tint: Color?
    var onChanging: ((Double?) -> Void)?
    var onCommit: (Double) -> Void

    @Environment(\.palette) private var rm
    @Environment(\.isEnabled) private var enabled
    @State private var dragging: Double?

    /// Le pouce au repos et sous le doigt, la piste au repos et sous le doigt.
    private let thumb: CGFloat = 16
    private let thumbActive: CGFloat = 24
    private let track: CGFloat = 5
    private let trackActive: CGFloat = 8

    init(value: Double, in range: ClosedRange<Double> = 0...1, tint: Color? = nil,
         onChanging: ((Double?) -> Void)? = nil, onCommit: @escaping (Double) -> Void) {
        self.value = value
        self.range = range
        self.tint = tint
        self.onChanging = onChanging
        self.onCommit = onCommit
    }

    var body: some View {
        let span = max(range.upperBound - range.lowerBound, .ulpOfOne)
        let shown = dragging ?? min(max(value, range.lowerBound), range.upperBound)
        let fraction = (shown - range.lowerBound) / span
        let active = dragging != nil
        let knob = active ? thumbActive : thumb
        let height = active ? trackActive : track
        GeometryReader { geo in
            // Le centre du pouce va d'un bout à l'autre de la piste sans en dépasser
            let usable = max(0, geo.size.width - thumb)
            let x = thumb / 2 + usable * fraction
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(rm.label.opacity(0.18))
                    .frame(height: height)
                Capsule()
                    .fill(enabled ? tint ?? rm.accent : rm.label.opacity(0.3))
                    .frame(width: max(height, x), height: height)
                Circle()
                    .fill(.white)
                    .frame(width: knob, height: knob)
                    .shadow(color: .black.opacity(0.3), radius: active ? 6 : 3, y: 1)
                    .offset(x: x - knob / 2)
                    .opacity(enabled ? 1 : 0)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        guard enabled else { return }
                        let f = min(max((g.location.x - thumb / 2) / max(usable, 1), 0), 1)
                        let v = range.lowerBound + f * span
                        dragging = v
                        onChanging?(v)
                    }
                    .onEnded { _ in
                        guard let v = dragging else { return }
                        onCommit(v)
                        dragging = nil
                        onChanging?(nil)
                    }
            )
        }
        .frame(height: 30)
        .animation(.spring(duration: 0.25), value: active)
        .sensoryFeedback(.selection, trigger: active)
        .accessibilityRepresentation {
            Slider(value: Binding(get: { shown }, set: { onCommit($0) }), in: range)
        }
    }
}
