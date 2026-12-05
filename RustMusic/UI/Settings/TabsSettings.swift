import SwiftUI

/// Choix des onglets du bas : un aperçu de la barre, les onglets présents (poignées pour les
/// réordonner, « − » pour les retirer ; Écouter reste toujours en premier) puis ceux qu'on peut
/// ajouter, jusqu'à cinq.
///
/// Chaque changement est enregistré tout de suite (la vraie barre suit) : l'ordre affiché est
/// celui de la session, sans copie locale.
struct TabsSettingsScreen: View {
    @Environment(SessionStore.self) private var store
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm
    @State private var preview: AppTab?

    private var order: [AppTab] { AppTab.from(store.session.bottomTabs) }
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    var body: some View {
        let order = order
        let full = order.count >= AppTab.max
        let others = AppTab.allCases.filter { !order.contains($0) }
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    GroupLabel(isPad ? String(localized: "Onglets") : String(localized: "Barre du bas", comment: "La barre d'onglets en bas de l'écran"))
                    Text("Jusqu'à \(AppTab.max) onglets. Maintenez une ligne pour changer l'ordre.")
                        .rmStyle(.bodyMedium)
                        .foregroundStyle(rm.secondary)
                    // Aperçu : la barre, avec la pastille qu'on peut promener. Pas sur iPad, dont la
                    // barre (en haut, sans icônes) ne ressemble pas à celle de l'iPhone
                    if !isPad {
                        TabBarPreview(tabs: order, selected: Binding(
                            get: { preview.flatMap { order.contains($0) ? $0 : nil } ?? order.dropFirst().first ?? .home },
                            set: { preview = $0 }
                        ))
                        .padding(.top, 16)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            }

            SettingsSection(String(localized: "Dans la barre", comment: "Onglets présents dans la barre du bas")) {
                ForEach(order) { t in
                    let locked = t == .home
                    TabRowLabel(tab: t, subtitle: locked ? String(localized: "Toujours présent", comment: "L'onglet Écouter ne peut pas être retiré") : nil) {
                        if locked {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(rm.tertiary)
                                .accessibilityLabel("Toujours présent")
                        }
                    }
                    .moveDisabled(locked)
                    // Deux onglets au moins : Écouter et un autre
                    .deleteDisabled(locked || order.count <= 2)
                }
                .onMove { from, to in
                    var next = order
                    next.move(fromOffsets: from, toOffset: max(1, to))
                    save(next)
                }
                .onDelete { offsets in
                    var next = order
                    next.remove(atOffsets: offsets)
                    save(next)
                }
            }

            if !others.isEmpty {
                SettingsSection(full ? String(localized: "Autres onglets · barre complète") : String(localized: "Autres onglets")) {
                    ForEach(others) { t in
                        HStack(spacing: 12) {
                            Button {
                                preview = t
                                save(order + [t])
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 22))
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(full ? rm.tertiary : rm.onAccent, full ? rm.label.opacity(0.08) : rm.accent)
                            }
                            .buttonStyle(.borderless)
                            .disabled(full)
                            .accessibilityLabel("Ajouter \(t.label)")
                            TabRowLabel(tab: t, dimmed: full) { EmptyView() }
                        }
                        .moveDisabled(true)
                        .deleteDisabled(true)
                    }
                }
            }

            if order != AppTab.defaults {
                Section {
                    Button("Rétablir les onglets d'origine") {
                        preview = .mixes
                        save(nil)
                    }
                    .rmStyle(.labelLarge)
                    .foregroundStyle(rm.accentText)
                }
                .listRowBackground(rm.settingsRowBackground)
            }
        }
        .settingsList(rm)
        .environment(\.editMode, .constant(.active))
        .animation(.default, value: order)
        .navigationTitle("Onglets")
        .navigationBarTitleDisplayMode(.large)
    }

    /// Enregistre l'ordre (nil : celui d'origine). Si l'onglet où l'on se trouve disparaît de la
    /// barre (les réglages s'ouvrent depuis Mix, qu'on peut retirer), sa pile passe sur Écouter :
    /// l'écran reste ouvert au lieu de disparaître avec son onglet.
    private func save(_ tabs: [AppTab]?) {
        let next = tabs ?? AppTab.defaults
        if !next.contains(nav.tab) {
            nav.paths[.home] = nav.paths[nav.tab] ?? NavigationPath()
            nav.paths[nav.tab] = nil
            nav.tab = .home
        }
        store.update { $0.bottomTabs = tabs?.map(\.rawValue) ?? [] }
    }
}

/// Une ligne d'onglet : icône d'accent, nom et description, ce qu'on veut à droite.
private struct TabRowLabel<Trailing: View>: View {
    var tab: AppTab
    var subtitle: String? = nil
    var dimmed = false
    @ViewBuilder var trailing: Trailing
    @Environment(\.palette) private var rm

    var body: some View {
        SettingRow(tab.label, subtitle: subtitle ?? tab.detail, subtitleLines: 1) {
            RowIcon(tab.icon, tint: rm.accentText)
        } trailing: {
            trailing
        }
        .opacity(dimmed ? 0.45 : 1)
    }
}

/// L'aperçu de la barre du bas : les onglets choisis dans une capsule de verre (Rechercher à
/// part, dans son rond, comme la vraie barre d'iOS 26) ; toucher un onglet y promène la pastille.
private struct TabBarPreview: View {
    var tabs: [AppTab]
    @Binding var selected: AppTab
    @Environment(\.palette) private var rm
    @Namespace private var pill

    var body: some View {
        let main = tabs.filter { $0 != .search }
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(main) { t in item(t) }
            }
            .padding(4)
            .glassEffect(.regular, in: .capsule)
            if tabs.contains(.search) {
                item(.search, compact: true)
                    .padding(4)
                    .glassEffect(.regular, in: .circle)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.pillSpring, value: selected)
        .animation(.pillSpring, value: tabs)
    }

    private func item(_ t: AppTab, compact: Bool = false) -> some View {
        let on = t == selected
        return Button { selected = t } label: {
            VStack(spacing: 2) {
                Image(systemName: t.icon)
                    .font(.system(size: 18, weight: .medium))
                    .frame(height: 22)
                if !compact {
                    Text(t.label)
                        .font(.rm(.text, size: 10, weight: .semibold, relativeTo: .caption2))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .foregroundStyle(on ? rm.accentText : rm.label)
            .frame(maxWidth: compact ? 46 : .infinity, minHeight: 46)
            .padding(.horizontal, compact ? 0 : 4)
            .background {
                if on {
                    (compact ? AnyShape(Circle()) : AnyShape(Capsule()))
                        .fill(rm.label.opacity(0.08))
                        .matchedGeometryEffect(id: "pill", in: pill)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(t.label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
