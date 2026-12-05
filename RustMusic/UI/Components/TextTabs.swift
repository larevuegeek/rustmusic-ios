import SwiftUI

/// Onglets en texte, sans cadre (la navigation interne validée) : l'actif en gras, un petit trait
/// d'accent dessous qui glisse ; la rangée défile jusqu'à l'onglet actif et s'estompe aux bords
/// quand elle déborde.
struct TextTabs: View {
    var labels: [String]
    var selected: Int
    var onSelect: (Int) -> Void

    @Environment(\.palette) private var rm
    @Namespace private var underline
    @State private var fadeLeading = false
    @State private var fadeTrailing = false

    init(_ labels: [String], selected: Int, onSelect: @escaping (Int) -> Void) {
        self.labels = labels
        self.selected = selected
        self.onSelect = onSelect
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(labels.indices, id: \.self) { i in
                        tab(i)
                    }
                }
                .padding(.horizontal, 16)
            }
            .onScrollGeometryChange(for: [Bool].self) { geo in
                [geo.contentOffset.x > 1, geo.contentOffset.x + geo.containerSize.width < geo.contentSize.width - 1]
            } action: { _, edges in
                fadeLeading = edges[0]
                fadeTrailing = edges[1]
            }
            // Fondu aux bords quand la rangée déborde : on devine qu'elle défile
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(fadeLeading ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing).frame(width: 28)
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(fadeTrailing ? 0 : 1)], startPoint: .leading, endPoint: .trailing).frame(width: 28)
                }
            }
            // L'onglet actif reste entier à l'écran : la rangée défile jusqu'à lui
            .onChange(of: selected) {
                withAnimation(.spring(duration: 0.35)) { proxy.scrollTo(selected) }
            }
        }
    }

    private func tab(_ i: Int) -> some View {
        let active = i == selected
        return Button {
            onSelect(i)
        } label: {
            Text(labels[i])
                .font(.rm(.text, size: 15, weight: active ? .bold : .semibold, relativeTo: .subheadline))
                .foregroundStyle(active ? rm.label : rm.label.opacity(0.45))
                .lineLimit(1)
                .padding(.horizontal, 4)
                .padding(.vertical, 8)
                .overlay(alignment: .bottom) {
                    // Le trait : centré sous le libellé actif, plus court que lui
                    if active {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(rm.accent)
                            .frame(width: 18, height: 3)
                            .matchedGeometryEffect(id: "underline", in: underline)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: selected)
        .id(i)
        .accessibilityAddTraits(active ? [.isSelected, .isButton] : .isButton)
    }
}
