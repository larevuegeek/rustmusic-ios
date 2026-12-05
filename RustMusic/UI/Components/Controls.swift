import SwiftUI

// Les réglettes et interrupteurs de l'app : les contrôles natifs d'iOS, teintés à l'accent (sur
// Android, RmSlider et RmSwitch les redessinaient).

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

/// Réglette (position du morceau, volume) : le `Slider` natif, qui suit `value` tant qu'on ne la
/// touche pas, et n'envoie la nouvelle valeur qu'au lâcher (`onCommit`) ; `onChanging` reçoit la
/// valeur pendant le glissement (pour afficher le temps visé). `tint` : la part remplie.
struct RmSlider: View {
    var value: Double
    var range: ClosedRange<Double> = 0...1
    var tint: Color?
    var onChanging: ((Double?) -> Void)?
    var onCommit: (Double) -> Void

    @Environment(\.palette) private var rm
    @State private var dragging: Double?

    init(value: Double, in range: ClosedRange<Double> = 0...1, tint: Color? = nil,
         onChanging: ((Double?) -> Void)? = nil, onCommit: @escaping (Double) -> Void) {
        self.value = value
        self.range = range
        self.tint = tint
        self.onChanging = onChanging
        self.onCommit = onCommit
    }

    var body: some View {
        Slider(
            value: Binding(
                get: { dragging ?? min(max(value, range.lowerBound), range.upperBound) },
                set: { dragging = $0; onChanging?($0) }
            ),
            in: range
        ) { editing in
            if !editing, let v = dragging {
                onCommit(v)
                dragging = nil
                onChanging?(nil)
            }
        }
        .tint(tint ?? rm.accent)
    }
}
