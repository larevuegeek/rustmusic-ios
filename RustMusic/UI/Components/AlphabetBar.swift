import SwiftUI

/// Alphabet discret sur le bord droit : toucher ou glisser saute à la lettre, avec une bulle
/// qui l'affiche et un petit retour haptique à chaque changement. `letters` : les lettres
/// présentes dans la liste (`LetterLayout.letters`) ; une lettre absente mène à la plus proche
/// qui existe en dessous (puis au-dessus).
///
/// ```swift
/// ScrollViewReader { proxy in
///     RootScaffold("Artistes") { LetterGroupedItems(layout, …) }
///         .overlay(alignment: .trailing) {
///             AlphabetBar(letters: layout.letters) { letter in
///                 if let key = layout.anchor(for: letter) { proxy.scrollTo(key, anchor: .top) }
///             }
///             .padding(.top, 150).padding(.bottom, 16)
///         }
/// }
/// ```
struct AlphabetBar: View {
    var letters: [Character]
    var onSelect: (Character) -> Void

    @Environment(\.palette) private var rm
    @State private var active: Character?
    /// La dernière lettre choisie avec VoiceOver (balayer vers le haut ou le bas).
    @State private var spoken: Character?
    @State private var height: CGFloat = 1

    private static let all: [Character] = ["#"] + (UnicodeScalar("A").value...UnicodeScalar("Z").value).map { Character(UnicodeScalar($0)!) }

    init(letters: [Character], onSelect: @escaping (Character) -> Void) {
        self.letters = letters
        self.onSelect = onSelect
    }

    var body: some View {
        let present = Set(letters)
        VStack(spacing: 0) {
            ForEach(Self.all, id: \.self) { l in
                Text(String(l))
                    .font(.rm(.text, size: 10, weight: .semibold, relativeTo: .caption2))
                    .frame(height: 14)
                    .foregroundStyle(l == active ? rm.accentText : present.contains(l) ? rm.secondary : rm.secondary.opacity(0.3))
            }
        }
        .frame(width: 26)
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = max($0, 1) }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { jump($0.location.y, present) }
                .onEnded { _ in active = nil }
        )
        .sensoryFeedback(.selection, trigger: active) { _, new in new != nil }
        // La bulle de la lettre, à gauche de l'alphabet pendant le geste
        .overlay {
            if let l = active {
                Text(String(l))
                    .font(.rm(.text, size: 26, weight: .extraBold))
                    .foregroundStyle(rm.accentText)
                    .frame(width: 58, height: 58)
                    .glassEffect(.regular, in: .circle)
                    .offset(x: -64)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.spring(duration: 0.2), value: active == nil)
        .accessibilityElement()
        .accessibilityLabel("Index alphabétique")
        .accessibilityValue(spoken.map(String.init) ?? "")
        .accessibilityAdjustableAction { direction in
            // Repart de la dernière lettre choisie au balayage (le geste du doigt ne la retient pas)
            let list = letters
            guard !list.isEmpty else { return }
            let current = spoken.flatMap { list.firstIndex(of: $0) } ?? -1
            let next = direction == .increment ? min(current + 1, list.count - 1) : max(current - 1, 0)
            spoken = list[next]
            onSelect(list[next])
        }
    }

    private func jump(_ y: CGFloat, _ present: Set<Character>) {
        let all = Self.all
        let i = min(max(Int(y / height * CGFloat(all.count)), 0), all.count - 1)
        let wanted = all[i]
        guard let target = all[i...].first(where: present.contains) ?? all[..<i].last(where: present.contains) else { return }
        if wanted != active {
            active = wanted
            onSelect(target)
        }
    }
}
