import SwiftUI

// Les boutons de l'app. Les icônes sont des noms de SF Symbols.

/// Retour au toucher commun aux boutons de l'app : un léger enfoncement.
private struct PressStyle: ButtonStyle {
    var scale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Bouton principal : pilule pleine couleur d'accent, 50 pt de haut.
///
/// - `icon` / `trailingIcon` : SF Symbols avant / après le texte.
/// - `busy` : une roue remplace le contenu, le bouton ne répond plus.
/// - `wide` : occupe toute la largeur offerte.
///
/// Désactivé : bouton en verre (voile translucide, liseré fin, texte atténué), qui passe en
/// fondu à l'accent quand il s'active.
struct PrimaryButton: View {
    var text: String
    var icon: String? = nil
    var trailingIcon: String? = nil
    var enabled: Bool = true
    var busy: Bool = false
    var wide: Bool = false
    var action: () -> Void

    init(
        _ text: String, icon: String? = nil, trailingIcon: String? = nil,
        enabled: Bool = true, busy: Bool = false, wide: Bool = false, action: @escaping () -> Void
    ) {
        self.text = text; self.icon = icon; self.trailingIcon = trailingIcon
        self.enabled = enabled; self.busy = busy; self.wide = wide; self.action = action
    }

    @Environment(\.palette) private var rm

    var body: some View {
        let glass: Color = rm.isDark ? .white : .black
        let bg = enabled ? rm.accent : glass.opacity(rm.isDark ? 0.06 : 0.04)
        let fg = enabled ? rm.onAccent : glass.opacity(rm.isDark ? 0.38 : 0.32)
        let edge = enabled ? Color.clear : glass.opacity(rm.isDark ? 0.12 : 0.08)
        Button(action: action) {
            HStack(spacing: 0) {
                if busy {
                    ProgressView().tint(fg).controlSize(.regular)
                } else {
                    if let icon {
                        Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                        Spacer().frame(width: 6)
                    }
                    Text(text).rmStyle(.labelLarge).lineLimit(1)
                    if let trailingIcon {
                        Spacer().frame(width: 8)
                        Image(systemName: trailingIcon).font(.system(size: 16, weight: .bold))
                    }
                }
            }
            .foregroundStyle(fg)
            .padding(.horizontal, 18)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: 50, maxHeight: 50)
            .background(bg, in: Capsule())
            .overlay(Capsule().strokeBorder(edge, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled || busy)
        .animation(.easeInOut(duration: 0.22), value: enabled)
    }
}

/// Bouton secondaire : contour fin, sans fond, 50 pt de haut. `tint` : couleur du texte et de
/// l'icône (le texte du thème sinon) ; `wide` : toute la largeur offerte.
struct GhostButton: View {
    var text: String
    var icon: String? = nil
    var tint: Color? = nil
    var wide: Bool = false
    var action: () -> Void

    init(_ text: String, icon: String? = nil, tint: Color? = nil, wide: Bool = false, action: @escaping () -> Void) {
        self.text = text; self.icon = icon; self.tint = tint; self.wide = wide; self.action = action
    }

    @Environment(\.palette) private var rm

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon).font(.system(size: 17, weight: .medium)) }
                Text(text).rmStyle(.titleSmall).lineLimit(1).truncationMode(.tail)
            }
            .foregroundStyle(tint ?? rm.label)
            .padding(.horizontal, 18)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: 50, maxHeight: 50)
            .overlay(Capsule().strokeBorder(rm.borderStrong, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

/// Action en texte seul (« Tout voir », « Changer ») : texte d'accent, zone de toucher arrondie.
/// `cornerRadius` : un grand rayon en fait une pilule.
struct TextAction: View {
    var text: String
    var color: Color? = nil
    var style: RMTextStyle = .labelLarge
    var cornerRadius: CGFloat = 8
    var padding = EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8)
    var action: () -> Void

    init(
        _ text: String, color: Color? = nil, style: RMTextStyle = .labelLarge, cornerRadius: CGFloat = 8,
        padding: EdgeInsets = EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8), action: @escaping () -> Void
    ) {
        self.text = text; self.color = color; self.style = style; self.cornerRadius = cornerRadius
        self.padding = padding; self.action = action
    }

    @Environment(\.palette) private var rm

    var body: some View {
        Button(action: action) {
            Text(text)
                .rmStyle(style)
                .foregroundStyle(color ?? rm.accentText)
                .padding(padding)
                .contentShape(RoundedRectangle(cornerRadius: cornerRadius))
        }
        .buttonStyle(PressStyle(scale: 0.95))
    }
}

/// Puce de filtre : active en accent doux, comme la 0.5 (36 pt de haut).
struct FilterPill: View {
    var label: String
    var selected: Bool
    var action: () -> Void

    init(_ label: String, selected: Bool, action: @escaping () -> Void) {
        self.label = label; self.selected = selected; self.action = action
    }

    @Environment(\.palette) private var rm

    var body: some View {
        Button(action: action) {
            Text(label)
                .rmStyle(.labelMedium)
                .lineLimit(1)
                .foregroundStyle(selected ? rm.accentText : rm.soft)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(selected ? rm.accentSoft : rm.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(selected ? rm.accentBorder : rm.border, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle(scale: 0.95))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Contrôle segmenté en verre liquide, comme la barre d'onglets : capsule de verre et pastille
/// qui glisse sous le segment actif (texte d'accent).
///
/// `Segmented(options: [.a, .b], selection: $value) { $0.title }`
struct Segmented<T: Hashable>: View {
    var options: [T]
    @Binding var selection: T
    var label: (T) -> String

    @Environment(\.palette) private var rm
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let active = option == selection
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.72)) { selection = option }
                } label: {
                    Text(label(option))
                        .font(.rm(.text, size: 13, weight: active ? .semibold : .medium, relativeTo: .footnote))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(active ? rm.accentText : rm.label.opacity(0.72))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            if active {
                                Capsule()
                                    .fill(rm.label.opacity(rm.isDark ? 0.10 : 0.06))
                                    .overlay(Capsule().strokeBorder(.white.opacity(rm.isDark ? 0.14 : 0.6), lineWidth: 1))
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(4)
        .frame(height: 46)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular, in: Capsule())
    }
}

/// Bascule d'affichage (grille, liste…) : icône d'accent quand elle est active. `label` sert à
/// l'accessibilité.
struct ViewToggle: View {
    var icon: String
    var label: String
    var active: Bool
    var action: () -> Void

    @Environment(\.palette) private var rm

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(active ? rm.accentText : rm.secondary)
                .frame(width: 38, height: 38)
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle(scale: 0.9))
        .animation(.easeInOut(duration: 0.2), value: active)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
