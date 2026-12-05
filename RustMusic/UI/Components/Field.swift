import SwiftUI
import UIKit

/// Champ de saisie de l'app : cadre arrondi, libellé flottant (dans le champ tant qu'il est vide,
/// au-dessus du texte ensuite), accent au focus.
///
/// - `icon` : SF Symbol à gauche, d'accent au focus.
/// - `password` : texte masqué, avec l'œil qui le montre.
/// - `onGlass` : posé sur une carte en verre (fond voilé de noir plutôt que le fond de l'écran).
/// - `keyboard`, `contentType`, `capitalization`, `autocorrect` : le clavier et ce que le
///   gestionnaire de mots de passe peut proposer (`.username`, `.password`, `.URL`…).
/// - `submitLabel` / `onSubmit` : la touche de validation du clavier.
/// - `focus` : pour piloter le focus de l'extérieur (passer au champ suivant).
/// - `trailing` : un contenu à droite (remplace l'œil d'un mot de passe).
///
/// ```swift
/// Field(text: $login, label: "Nom d'utilisateur", icon: "person.fill", contentType: .username)
/// ```
struct Field<Trailing: View>: View {
    @Binding var text: String
    var label: String
    var icon: String?
    var password: Bool
    var onGlass: Bool
    var keyboard: UIKeyboardType
    var contentType: UITextContentType?
    var capitalization: TextInputAutocapitalization
    var autocorrect: Bool
    var submitLabel: SubmitLabel
    var focus: Binding<Bool>?
    var onSubmit: () -> Void
    var trailing: Trailing

    @Environment(\.palette) private var rm
    @FocusState private var focused: Kind?
    @State private var visible = false

    private enum Kind { case plain, secure }

    init(
        text: Binding<String>, label: String, icon: String? = nil, password: Bool = false, onGlass: Bool = false,
        keyboard: UIKeyboardType = .default, contentType: UITextContentType? = nil,
        capitalization: TextInputAutocapitalization = .sentences, autocorrect: Bool = true,
        submitLabel: SubmitLabel = .done, focus: Binding<Bool>? = nil, onSubmit: @escaping () -> Void = {},
        @ViewBuilder trailing: () -> Trailing
    ) {
        _text = text
        self.label = label; self.icon = icon; self.password = password; self.onGlass = onGlass
        self.keyboard = keyboard; self.contentType = contentType; self.capitalization = capitalization
        self.autocorrect = autocorrect && !password; self.submitLabel = submitLabel; self.focus = focus
        self.onSubmit = onSubmit; self.trailing = trailing()
    }

    private var isFocused: Bool { focused != nil }
    private var floating: Bool { isFocused || !text.isEmpty }
    private var secure: Bool { password && !visible }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let fill: Color = if !onGlass { rm.background }
            else if isFocused { .black.opacity(rm.isDark ? 0.36 : 0.06) }
            else { .black.opacity(rm.isDark ? 0.28 : 0.04) }
        let edge: Color = if isFocused { rm.accent.opacity(0.55) }
            else if onGlass && rm.isDark { .white.opacity(0.08) }
            else { rm.border }

        HStack(spacing: 12) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isFocused ? rm.accentText : rm.secondary)
                    .frame(width: 22)
            }
            ZStack(alignment: .leading) {
                // Le libellé : dans le champ tant qu'il est vide, puis remonté en petit au-dessus du texte
                Text(label)
                    .font(.rm(.text, size: floating ? 11.5 : 15, weight: floating ? .semibold : .regular))
                    .foregroundStyle(isFocused ? rm.accentText : rm.secondary)
                    .lineLimit(1)
                    .offset(y: floating ? -11 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                input
                    .offset(y: floating ? 8 : 0)
                    .opacity(floating ? 1 : 0.011)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if Trailing.self != EmptyView.self {
                trailing
            } else if password {
                Button {
                    let wasFocused = isFocused
                    visible.toggle()
                    // Le champ affiché change : le focus le suit
                    if wasFocused { focused = visible ? .plain : .secure }
                } label: {
                    Image(systemName: visible ? "eye.slash" : "eye")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(rm.secondary)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(visible ? "Masquer" : "Afficher")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, password || Trailing.self != EmptyView.self ? 6 : 14)
        .frame(height: 56)
        .background(fill, in: shape)
        .overlay(shape.strokeBorder(edge, lineWidth: isFocused ? 1.5 : 1))
        .contentShape(shape)
        .onTapGesture { focused = secure ? .secure : .plain }
        .animation(.easeOut(duration: 0.18), value: floating)
        .animation(.easeOut(duration: 0.18), value: isFocused)
        .padding(.vertical, 6)
        .onChange(of: focus?.wrappedValue) { _, wanted in
            guard let wanted, wanted != isFocused else { return }
            focused = wanted ? (secure ? .secure : .plain) : nil
        }
        .onChange(of: focused) { _, now in
            if let focus, focus.wrappedValue != (now != nil) { focus.wrappedValue = now != nil }
        }
    }

    @ViewBuilder private var input: some View {
        Group {
            if secure {
                SecureField(String(), text: $text)
                    .focused($focused, equals: .secure)
            } else {
                TextField(String(), text: $text)
                    .focused($focused, equals: .plain)
            }
        }
        .font(.rm(.bodyLarge))
        .foregroundStyle(rm.label)
        .tint(rm.accent)
        .keyboardType(keyboard)
        .textContentType(contentType)
        .textInputAutocapitalization(password ? .never : capitalization)
        .autocorrectionDisabled(!autocorrect)
        .submitLabel(submitLabel)
        .onSubmit(onSubmit)
        .accessibilityLabel(label)
    }
}

extension Field where Trailing == EmptyView {
    init(
        text: Binding<String>, label: String, icon: String? = nil, password: Bool = false, onGlass: Bool = false,
        keyboard: UIKeyboardType = .default, contentType: UITextContentType? = nil,
        capitalization: TextInputAutocapitalization = .sentences, autocorrect: Bool = true,
        submitLabel: SubmitLabel = .done, focus: Binding<Bool>? = nil, onSubmit: @escaping () -> Void = {}
    ) {
        self.init(
            text: text, label: label, icon: icon, password: password, onGlass: onGlass, keyboard: keyboard,
            contentType: contentType, capitalization: capitalization, autocorrect: autocorrect,
            submitLabel: submitLabel, focus: focus, onSubmit: onSubmit
        ) { EmptyView() }
    }
}
