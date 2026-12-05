import SwiftUI

// MARK: - Écran

/// Ce que l'éditeur lit du serveur une fois : le vocabulaire des règles (et son menu des champs,
/// rangé une fois pour toutes) et la couleur du mix modifié.
private struct EditorData {
    var vocab: SmartVocabulary
    var fieldGroups: [MixFieldGroup]
    var color: String?

    init(vocab: SmartVocabulary, color: String?) {
        self.vocab = vocab
        fieldGroups = vocab.fieldGroups
        self.color = color
    }
}

/// Créer ou modifier un de vos mix : un nom, des ingrédients (champ, opérateur, valeur), « tous »
/// ou « au moins un », la taille du tirage. Le nombre de titres qui suivent les ingrédients et un
/// aperçu se mettent à jour pendant la saisie.
struct MixEditorScreen: View {
    var id: Int64?

    @Environment(Repository.self) private var repository
    @Environment(Player.self) private var player
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm

    @State private var data: EditorData?
    @State private var loadError: String?
    @State private var attempt = 0
    /// La saisie ; le serveur ne la remplit qu'une fois.
    @State private var draft = MixDraft()
    @State private var filled = false
    @State private var count: Int64?
    @State private var preview: [Track] = []
    @State private var checking = false
    @State private var problem: String?
    @State private var saving = false

    private var title: String { id == nil ? String(localized: "Nouveau mix") : String(localized: "Modifier le mix") }

    var body: some View {
        let rules = data.map { draft.rules($0.vocab) }
        DetailScaffold(title, maxContentWidth: 760) {
            header
            if let data, let rules {
                form(data, rules: rules)
            } else if let loadError {
                ErrorState(loadError) {
                    self.loadError = nil
                    attempt += 1
                }
            } else {
                CenteredProgress()
            }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(id == nil ? String(localized: "Créer", comment: "Bouton : créer le mix") : String(localized: "Enregistrer"), systemImage: "checkmark") { save(rules) }
                    .disabled(rules == nil || saving)
            }
        }
        .task(id: attempt) { await load() }
        // Le compte et l'aperçu suivent la saisie (après une courte pause)
        .task(id: rules) { await check(rules) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            GroupLabel(String(localized: "VOTRE MIX", comment: "Étiquette en capitales d'un mix créé par l'utilisateur"))
            Text(title)
                .rmStyle(.displaySmall)
                .foregroundStyle(rm.label)
                .padding(.top, 4)
            Text("Chaque jour, RustMusic tire au hasard des titres qui suivent vos ingrédients.")
                .rmStyle(.bodyMedium)
                .foregroundStyle(rm.secondary)
                .padding(.top, 6)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    @ViewBuilder
    private func form(_ data: EditorData, rules: SmartRules) -> some View {
        let vocab = data.vocab
        Field(text: Binding(get: { draft.name }, set: { draft.name = $0; problem = nil }), label: String(localized: "Nom du mix"))
            .padding(.horizontal, 20)
            .padding(.top, 18)

        GroupHeader(String(localized: "Ingrédients", comment: "Les règles qui choisissent les titres d'un mix"))
        Grouped {
            ForEach($draft.ingredients) { $ing in
                if ing.id != draft.ingredients.first?.id { Separator(start: 16) }
                IngredientRow(
                    ing: $ing, vocab: vocab, fieldGroups: data.fieldGroups, removable: draft.ingredients.count > 1,
                    onPickField: { key in draft.pick(field: key, for: ing.id, vocab: vocab) },
                    onPickOp: { op in draft.pick(op: op, for: ing.id) },
                    onRemove: {
                        let gone = ing.id
                        withAnimation { draft.ingredients.removeAll { $0.id == gone } }
                    }
                )
            }
            Separator(start: 16)
            Button {
                withAnimation { draft.ingredients.append(Ingredient("genre", "contains")) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(rm.accent)
                        .frame(width: 22)
                    Text("Ajouter un ingrédient")
                        .rmStyle(.bodyLarge)
                        .foregroundStyle(rm.accentText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())
        }

        if draft.ingredients.count > 1 {
            VStack(alignment: .leading, spacing: 8) {
                Text("Les titres doivent suivre")
                    .rmStyle(.bodySmall)
                    .foregroundStyle(rm.secondary)
                    .padding(.leading, 4)
                Segmented(options: ["all", "any"], selection: $draft.match) { $0 == "all" ? String(localized: "Tous les ingrédients") : String(localized: "Au moins un", comment: "Les titres doivent suivre au moins un des ingrédients") }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
        }

        GroupHeader(String(localized: "Taille du tirage"))
        Segmented(options: draft.sizes, selection: $draft.size) { $0 == mixAllTracks ? String(localized: "Tous", comment: "Taille du tirage : tous les titres qui suivent les ingrédients") : String(localized: "\($0) titres") }
            .padding(.horizontal, 20)

        GroupHeader(String(localized: "Aperçu"))
        Grouped {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(mixPreviewHeadline(hasRules: !rules.rules.isEmpty, count: count))
                        .rmStyle(.bodyLarge)
                        .foregroundStyle(rm.label)
                    if let count, count > 0 {
                        Text(mixDrawLine(size: draft.size, count: count))
                            .rmStyle(.bodySmall)
                            .foregroundStyle(rm.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if checking { ProgressView().tint(rm.accent).controlSize(.small) }
            }
            .padding(16)
            ForEach(LibraryIndexedTrack.of(preview, prefix: "mp")) { t in
                TrackRow(t.track, divider: true) { player.play(preview, startIndex: t.index) }
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            if let problem {
                Text(problem)
                    .rmStyle(.bodySmall)
                    .foregroundStyle(rm.danger)
                    .padding(.leading, 4)
            }
            PrimaryButton(id == nil ? String(localized: "Créer le mix") : String(localized: "Enregistrer"), icon: "checkmark", busy: saving, wide: true) { save(rules) }
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 32)
    }

    private func load() async {
        do {
            let vocab = try await repository.smartVocabulary()
            var name = ""
            var color: String?
            var rules: SmartRules?
            if let id {
                async let mixes = repository.customMixes()
                async let r = repository.mixRules(id)
                let mix = (try await mixes).first { $0.id == id }
                name = mix?.name ?? ""
                color = mix?.color
                rules = try await r
            }
            data = EditorData(vocab: vocab, color: color)
            guard !filled else { return }
            filled = true
            draft = MixDraft(name: name, rules: rules)
        } catch {
            if !error.isCancellation { loadError = error.readable }
        }
    }

    private func check(_ rules: SmartRules?) async {
        guard let rules else { return }
        if rules.rules.isEmpty {
            count = nil
            preview = []
            problem = nil
            checking = false
            return
        }
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        checking = true
        // Une saisie plus récente a relancé la vérification : c'est elle qui tient l'indicateur
        // (et l'éteint, même si ses règles sont vides)
        defer { if !Task.isCancelled { checking = false } }
        do {
            async let n = repository.countRules(rules)
            async let p = repository.previewRules(rules)
            let (total, tracks) = try await (n, p)
            // Réponse arrivée juste après une nouvelle saisie : elle n'écrase pas la suivante
            guard !Task.isCancelled else { return }
            count = total
            preview = Array(tracks.prefix(5))
            problem = nil
        } catch {
            guard !error.isCancellation, !Task.isCancelled else { return }
            count = nil
            preview = []
            problem = error.readable
        }
    }

    private func save(_ rules: SmartRules?) {
        guard let rules, !saving else { return }
        if let p = draft.problem(rules) {
            problem = p
            return
        }
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        saving = true
        Task {
            do {
                try await repository.saveMix(id: id, name: name, color: data?.color ?? "#a855f7", rules: rules)
                nav.show(id == nil ? String(localized: "Mix « \(name) » créé") : String(localized: "Mix modifié"))
                nav.back()
            } catch {
                if !error.isCancellation { problem = error.readable }
            }
            saving = false
        }
    }
}

// MARK: - Ingrédients

/// Un ingrédient : le champ et l'opérateur en menus, puis la ou les valeurs.
private struct IngredientRow: View {
    @Binding var ing: Ingredient
    var vocab: SmartVocabulary
    var fieldGroups: [MixFieldGroup]
    var removable: Bool
    var onPickField: (String) -> Void
    var onPickOp: (SmartOperator) -> Void
    var onRemove: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        if let raw = ing.raw {
            HStack(spacing: 12) {
                Image(systemName: "square.3.layers.3d")
                    .font(.system(size: 18))
                    .foregroundStyle(rm.secondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Groupe de \(raw.rules?.count ?? 0) règles", comment: "Un groupe de règles créé sur l'application de bureau ; %lld : son nombre de règles")
                        .rmStyle(.bodyLarge)
                        .foregroundStyle(rm.label)
                    Text("Créé sur le bureau, gardé tel quel")
                        .rmStyle(.bodySmall)
                        .foregroundStyle(rm.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if removable { RemoveButton(action: onRemove) }
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .padding(.vertical, 14)
        } else {
            fields
        }
    }

    private var fields: some View {
        let field = vocab.field(ing.field)
        let ops = vocab.operators(ing.field)
        let op = ops.first { $0.key == ing.op }
        let arity = op?.arity ?? 1
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                FieldMenu(groups: fieldGroups, selected: ing.field, onPick: onPickField) {
                    MenuChip(text: field?.displayLabel ?? ing.field, accent: true)
                }
                ChoiceMenu(
                    field?.displayLabel ?? String(localized: "Condition", comment: "Menu de l'opérateur d'un ingrédient (contient, est, entre…)"), options: ops.map(\.displayLabel),
                    selected: ops.firstIndex { $0.key == ing.op } ?? 0,
                    onSelect: { onPickOp(ops[$0]) }
                ) {
                    MenuChip(text: op?.displayLabel ?? ing.op, accent: false)
                }
                Spacer(minLength: 0)
                if removable { RemoveButton(action: onRemove) }
            }
            if arity > 0 {
                let numeric = field?.kind == "number" || ["in_last", "not_in_last", "in_top_played"].contains(ing.op)
                let keyboard: UIKeyboardType = numeric ? .numbersAndPunctuation : .default
                Group {
                    if arity == 2 {
                        HStack(spacing: 10) {
                            Field(text: $ing.a, label: String(localized: "De", comment: "Borne basse d'un intervalle (de … à …)"), keyboard: keyboard)
                            Field(text: $ing.b, label: String(localized: "À", comment: "Borne haute d'un intervalle (de … à …)"), keyboard: keyboard)
                        }
                    } else {
                        Field(text: $ing.a, label: hint(field), keyboard: keyboard)
                    }
                }
                .padding(.trailing, 8)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 10)
    }

    private func hint(_ field: SmartField?) -> String {
        if ["in_last", "not_in_last"].contains(ing.op) { return String(localized: "Nombre de jours") }
        if ing.op == "in_top_played" { return String(localized: "Nombre de titres", comment: "Champ de saisie : un nombre de titres") }
        if field?.kind == "date" { return String(localized: "AAAA-MM-JJ", comment: "Format de date attendu par le serveur (année-mois-jour) : seules les lettres se traduisent") }
        return field?.displayLabel ?? String(localized: "Valeur", comment: "Champ de saisie de la valeur d'un ingrédient")
    }
}

/// Le choix du champ : les champs du serveur, rangés par thème, dans le menu natif.
private struct FieldMenu<MenuLabel: View>: View {
    var groups: [MixFieldGroup]
    var selected: String
    var onPick: (String) -> Void
    @ViewBuilder var label: MenuLabel

    var body: some View {
        Menu {
            ForEach(groups, id: \.title) { group in
                Section(group.title) {
                    ForEach(group.fields, id: \.key) { f in
                        Toggle(f.displayLabel, isOn: Binding(get: { f.key == selected }, set: { _ in onPick(f.key) }))
                    }
                }
            }
        } label: {
            label
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Ingrédient")
    }
}

/// Petit menu en pastille : le champ (couleur d'accent) ou l'opérateur.
private struct MenuChip: View {
    var text: String
    var accent: Bool
    @Environment(\.palette) private var rm

    var body: some View {
        HStack(spacing: 2) {
            Text(text)
                .rmStyle(.labelLarge)
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(accent ? rm.accentText : rm.soft)
            Image(systemName: "chevron.down")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(accent ? rm.accentText : rm.secondary)
        }
        .padding(.leading, 12)
        .padding(.trailing, 9)
        .frame(height: 34)
        .background(accent ? rm.accentSoft : rm.label.opacity(0.06), in: .capsule)
        .contentShape(.capsule)
    }
}

private struct RemoveButton: View {
    var action: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(rm.secondary)
                .frame(width: 36, height: 36)
                .contentShape(.circle)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Retirer l'ingrédient")
    }
}
