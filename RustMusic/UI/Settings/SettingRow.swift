import SwiftUI

/// Une ligne de réglage : icône d'accent (ou `leading`), titre, sous-titre, et ce qu'on met à droite.
/// `subtitleLines` : lignes du sous-titre au plus (nil : sans limite).
///
/// Posée dans une `List` groupée native : les marges, le fond de carte et les traits sont ceux
/// d'iOS ; une ligne touchable se fait en l'enveloppant dans un `Button` (ou un `NavigationLink`).
struct SettingRow<Leading: View, Trailing: View>: View {
    var title: String
    var subtitle: String?
    var subtitleLines: Int?
    var titleColor: Color?
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    @Environment(\.palette) private var rm

    init(
        _ title: String, subtitle: String? = nil, subtitleLines: Int? = 2, titleColor: Color? = nil,
        @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.subtitleLines = subtitleLines
        self.titleColor = titleColor
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 14) {
            leading
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .rmStyle(.bodyLarge)
                    .foregroundStyle(titleColor ?? rm.label)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .rmStyle(.bodySmall)
                        .foregroundStyle(rm.secondary)
                        .lineLimit(subtitleLines)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

extension SettingRow where Leading == SettingIcon {
    /// Avec une icône d'accent (symbole SF), ou sans rien à gauche si `icon` est nil.
    init(
        _ title: String, subtitle: String? = nil, icon: String?, subtitleLines: Int? = 2, titleColor: Color? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.init(title, subtitle: subtitle, subtitleLines: subtitleLines, titleColor: titleColor, leading: { SettingIcon(icon, tint: titleColor) }, trailing: trailing)
    }
}

extension SettingRow where Leading == SettingIcon, Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil, icon: String?, subtitleLines: Int? = 2, titleColor: Color? = nil) {
        self.init(title, subtitle: subtitle, icon: icon, subtitleLines: subtitleLines, titleColor: titleColor) { EmptyView() }
    }
}

/// L'icône d'une ligne de réglage (rien si `symbol` est nil).
struct SettingIcon: View {
    var symbol: String?
    var tint: Color?

    init(_ symbol: String?, tint: Color? = nil) {
        self.symbol = symbol
        self.tint = tint
    }

    var body: some View {
        if let symbol { RowIcon(symbol, tint: tint) }
    }
}

/// Une rubrique des réglages : la section groupée native, titrée comme les `GroupHeader` de
/// l'app, avec une note discrète dessous (ce que fait le réglage, en une ou deux phrases).
struct SettingsSection<Content: View>: View {
    var title: String?
    var note: String?
    @ViewBuilder var content: Content
    @Environment(\.palette) private var rm

    init(_ title: String? = nil, note: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.note = note
        self.content = content()
    }

    var body: some View {
        Section {
            content
        } header: {
            if let title { GroupLabel(title) }
        } footer: {
            if let note {
                Text(note)
                    .rmStyle(.bodySmall)
                    .foregroundStyle(rm.tertiary)
            }
        }
        .textCase(nil)
        .listRowBackground(rm.settingsRowBackground)
        .listRowSeparatorTint(rm.separator)
    }
}

extension Palette {
    /// Le fond des cartes de réglages : le voile de verre des `Grouped` en sombre, la surface en clair.
    var settingsRowBackground: Color { isDark ? Color.white.opacity(0.055) : surface }
}

extension View {
    /// Une `List` de réglages : groupée, sur le fond de l'app, aux polices RustMusic.
    func settingsList(_ rm: Palette) -> some View {
        listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(rm.background.ignoresSafeArea())
            .tint(rm.accent)
    }
}

/// Un chevron discret, à droite d'une ligne qui ouvre un menu de choix.
struct SettingsMenuChevron: View {
    @Environment(\.palette) private var rm

    var body: some View {
        Image(systemName: "chevron.up.chevron.down")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(rm.secondary)
    }
}
