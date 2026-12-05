import SwiftUI

/// Saisie du code : une case par caractère, en deux blocs au style des autres champs (même fond,
/// mêmes coins, bordure verte sur la case en cours). Un vrai champ invisible reçoit le clavier,
/// le collage et le code proposé par iOS (`.oneTimeCode`) ; un lien `rustmusic://` collé lance
/// directement l'appairage (`onLink`).
///
/// - `normalize` : ramène la saisie à ce que le serveur attend (chiffres, capitales…).
/// - `cellWidth` : largeur fixe des cases (centrées) ; sinon elles se partagent toute la largeur.
struct CodeInput: View {
    var code: String
    var length: Int
    var normalize: (String) -> String
    var onChange: (String) -> Void
    var onLink: ((URL) -> Void)? = nil
    var onDone: () -> Void
    var numeric: Bool = false
    var cellWidth: CGFloat? = nil

    @FocusState private var focused: Bool
    @State private var field = ""
    @State private var blink = false

    var body: some View {
        let chars = Array(code)
        ZStack {
            HStack(spacing: 0) {
                ForEach(0..<length, id: \.self) { i in
                    // Peu d'espace entre les cases, un espace plus large entre les deux moitiés
                    if i > 0 {
                        Spacer().frame(width: i == length / 2 ? (cellWidth != nil ? 16 : 10) : (cellWidth != nil ? 6 : 3))
                    }
                    CodeCell(
                        char: i < chars.count ? chars[i] : nil,
                        active: focused && i == chars.count,
                        blink: blink
                    )
                    .frame(width: cellWidth)
                    .frame(maxWidth: cellWidth == nil ? .infinity : nil)
                }
            }
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)

            // Le champ réel, invisible (ni texte, ni curseur, ni sélection) mais qui reçoit les touches
            TextField("" as String, text: $field)
                .focused($focused)
                .keyboardType(numeric ? .numberPad : .asciiCapable)
                .textContentType(numeric ? .oneTimeCode : nil)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit(onDone)
                .foregroundStyle(.clear)
                .tint(.clear)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .accessibilityLabel("Code")
                .accessibilityValue(code)
        }
        .frame(height: 42)
        .onAppear {
            field = code
            withAnimation(.easeInOut(duration: 0.56).repeatForever(autoreverses: true)) { blink = true }
        }
        .onChange(of: code) { _, new in if field != new { field = new } }
        .onChange(of: field) { _, value in
            let raw = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if let onLink, raw.hasPrefix("rustmusic://"), let url = URL(string: raw) {
                field = code
                onLink(url)
                return
            }
            let normalized = normalize(value)
            // Le champ suit toujours le code normalisé (pas de caractère refusé qui y traîne)
            if normalized != value { field = normalized }
            if normalized != code { onChange(normalized) }
        }
    }
}

/// Une case du code, au style des champs : fond sombre, liseré discret, bordure verte sur la case en cours.
private struct CodeCell: View {
    var char: Character?
    var active: Bool
    var blink: Bool

    @Environment(\.palette) private var rm

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let container = Color.black.opacity(rm.isDark ? (active ? 0.36 : 0.28) : (active ? 0.06 : 0.04))
        let edge: Color = if active { rm.accent.opacity(0.7) }
            else if char != nil { rm.isDark ? .white.opacity(0.16) : rm.borderStrong }
            else { rm.isDark ? .white.opacity(0.08) : rm.border }
        ZStack {
            if let char {
                Text(String(char))
                    .font(.rm(.mono, size: 18, weight: .semibold, relativeTo: .body))
                    .foregroundStyle(rm.label)
            } else if active {
                RoundedRectangle(cornerRadius: 1).fill(rm.accent).frame(width: 2, height: 18).opacity(blink ? 0.15 : 1)
            } else {
                Circle().fill(rm.tertiary.opacity(0.6)).frame(width: 4, height: 4)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 42)
        .background(container, in: shape)
        .overlay(shape.strokeBorder(edge, lineWidth: 1))
    }
}

/// En-tête d'une saisie de code : « CODE » à gauche, « Coller » à droite.
///
/// Le bouton de collage du système : il lit le presse-papiers sans la demande d'autorisation
/// qu'iOS affiche à une lecture faite par l'app.
struct CodeHeader: View {
    var onPaste: (String) -> Void

    @Environment(\.palette) private var rm

    var body: some View {
        HStack {
            Overline(String(localized: "CODE", comment: "En-tête en capitales au-dessus des cases du code (appairage ou double authentification)"), color: rm.heading).padding(.leading, 4)
            Spacer()
            PasteButton(payloadType: String.self) { strings in
                let text = strings.first ?? ""
                Task { @MainActor in onPaste(text) }
            }
            .labelStyle(.titleAndIcon)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .tint(rm.accentSoft)
            .foregroundStyle(rm.accentText)
        }
        .padding(.bottom, 8)
    }
}

/// Petite indication sous une saisie de code.
struct CodeHint: View {
    var icon: String
    var text: String

    @Environment(\.palette) private var rm

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 12, weight: .medium))
            Text(text).rmStyle(.bodySmall)
            Spacer(minLength: 0)
        }
        .foregroundStyle(rm.tertiary)
        .padding(.leading, 4)
    }
}
