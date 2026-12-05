import SwiftUI

// MARK: - État d'un chargement

/// Où en est un chargement : en cours, chargé (`refreshing` : relu en arrière-plan, l'écran garde
/// son contenu), ou en échec avec un message lisible.
enum LoadState<Value> {
    case loading
    case loaded(Value, refreshing: Bool)
    case failed(String)

    /// La valeur chargée, s'il y en a une (même pendant qu'elle est relue).
    var value: Value? {
        if case .loaded(let v, _) = self { return v }
        return nil
    }
}

/// Un chargement d'écran, gardé par la vue dans un `@State` : il survit au retour arrière (la page
/// sous la pile garde ses données, comme le ViewModel Android), se recharge seul quand le serveur
/// revient, et ne montre jamais les données d'une autre bibliothèque.
///
/// ```swift
/// @State private var albums = Loader<[Album]>()
/// …
/// RootScaffold("Albums") {
///     LoadView(albums) { list in ForEach(list) { … } }
/// }
/// .load(albums) { try await repository.albums() }
/// ```
@Observable
final class Loader<Value> {
    private(set) var state: LoadState<Value> = .loading

    @ObservationIgnored private var block: (() async throws -> Value)?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored fileprivate var key: LoadKey?
    @ObservationIgnored fileprivate var version: AnyHashable?

    init() {}

    /// Déjà chargé (aperçus, données passées par l'écran précédent).
    init(value: Value) { state = .loaded(value, refreshing: false) }

    /// La valeur chargée, s'il y en a une (même pendant qu'elle est relue).
    var value: Value? { state.value }

    var isLoading: Bool {
        if case .loading = state { return true }
        return false
    }

    /// Relu en arrière-plan (« tirer pour actualiser », nouvelle version).
    var isRefreshing: Bool {
        if case .loaded(_, let r) = state { return r }
        return false
    }

    /// Le message d'un échec.
    var error: String? {
        if case .failed(let m) = state { return m }
        return nil
    }

    /// Relance le chargement. `silent` : sans indicateur (un écran en échec le reste jusqu'au
    /// résultat, un écran chargé garde son contenu). Un échec pendant une relecture garde
    /// l'ancien contenu plutôt qu'un écran d'erreur.
    func reload(silent: Bool = false) {
        guard let block else { return }
        job?.cancel()
        let previous = state
        switch previous {
        case .loaded(let v, _): state = .loaded(v, refreshing: !silent)
        case .failed where silent: break
        default: state = .loading
        }
        generation += 1
        let round = generation
        job = Task { [weak self] in
            do {
                let value = try await block()
                guard let self, round == self.generation else { return }
                self.state = .loaded(value, refreshing: false)
                self.job = nil
            } catch {
                guard let self, round == self.generation else { return }
                self.job = nil
                if case .loaded(let v, _) = previous {
                    self.state = .loaded(v, refreshing: false)
                } else if error.isCancellation || Task.isCancelled {
                    self.state = .loading
                } else {
                    self.state = .failed(error.readable)
                }
            }
        }
    }

    /// Pour `.refreshable` : relit et attend la fin (l'indicateur du système tourne pendant ce temps).
    func refresh() async {
        reload(silent: true)
        await job?.value
    }

    /// Remplace la valeur sans relire (mise à jour locale : titre retiré, playlist renommée…).
    func set(_ value: Value) {
        job?.cancel()
        generation += 1
        state = .loaded(value, refreshing: false)
    }

    /// Modifie la valeur chargée sur place (sans effet tant que rien n'est chargé).
    func update(_ transform: (inout Value) -> Void) {
        guard var v = value else { return }
        transform(&v)
        state = .loaded(v, refreshing: isRefreshing)
    }

    /// Appelé par `.load(...)` à l'apparition de la vue et quand ses clés changent.
    fileprivate func start(key: LoadKey, version: AnyHashable?, block: @escaping () async throws -> Value) {
        self.block = block
        if key != self.key {
            // Autre profil, autre bibliothèque, autre `id` : on repart de zéro, sans jamais montrer l'ancien
            self.key = key
            self.version = version
            job?.cancel()
            state = .loading
            reload()
        } else if version != self.version {
            // Nouvelle version (playlist renommée, mix créé…) : relire sans vider l'écran
            self.version = version
            reload(silent: true)
        } else if case .loading = state, job == nil {
            reload()
        }
    }
}

fileprivate struct LoadKey: Hashable {
    var scope: String
    var id: AnyHashable?
}

private struct LoadTrigger: Hashable {
    var key: LoadKey
    var version: AnyHashable?
}

/// Lance et tient à jour un `Loader` (voir `View.load`).
private struct LoadModifier<Value>: ViewModifier {
    let loader: Loader<Value>
    let id: AnyHashable?
    let version: AnyHashable?
    let library: Bool
    let block: () async throws -> Value

    @Environment(SessionStore.self) private var store
    @Environment(Reachability.self) private var reach

    func body(content: Content) -> some View {
        // Le profil et la bibliothèque seuls (pas toute la session) : un réglage changé ailleurs
        // ne redessine pas chaque écran chargé
        let s = store.scope
        let scope = library ? "\(s.profilId ?? 0):\(s.libraryId ?? 0)" : "\(s.profilId ?? 0)"
        let key = LoadKey(scope: scope, id: id)
        content
            .task(id: LoadTrigger(key: key, version: version)) {
                loader.start(key: key, version: version, block: block)
            }
            // Retour du réseau ou du serveur : un écran en erreur se recharge seul ; un écran servi
            // depuis le cache hors ligne se remet à jour sans indicateur
            .onChange(of: reach.reconnections) {
                loader.reload(silent: loader.value != nil)
            }
    }
}

extension View {
    /// Charge `loader` avec `block` à l'apparition de la vue.
    ///
    /// - `id` : ce qui désigne le contenu (dossier ouvert, recherche…). Quand il change, l'écran
    ///   repart de « chargement ». Mettez-y toute donnée que lit `block`.
    /// - `version` : une donnée modifiée ailleurs (`repository.playlistsVersion`…). Quand elle
    ///   change, on relit sans vider l'écran (la liste garde sa position).
    /// - `library` : faux si le contenu ne dépend que du profil (playlists, favoris, page qui porte
    ///   sa propre bibliothèque) ; sinon changer de bibliothèque recharge.
    func load<Value>(
        _ loader: Loader<Value>,
        id: AnyHashable? = nil,
        version: AnyHashable? = nil,
        library: Bool = true,
        _ block: @escaping () async throws -> Value
    ) -> some View {
        modifier(LoadModifier(loader: loader, id: id, version: version, library: library, block: block))
    }
}

// MARK: - Affichage d'un chargement

/// Le contenu d'un chargement : progression, erreur avec « Réessayer », ou `content`.
/// Fonctionne dans une pile paresseuse (`RootScaffold`, `DetailScaffold`) comme ailleurs.
struct LoadView<Value, Content: View>: View {
    let loader: Loader<Value>
    @ViewBuilder let content: (Value) -> Content

    init(_ loader: Loader<Value>, @ViewBuilder content: @escaping (Value) -> Content) {
        self.loader = loader
        self.content = content
    }

    var body: some View {
        switch loader.state {
        case .loading: CenteredProgress()
        case .failed(let message): ErrorState(message) { loader.reload() }
        case .loaded(let value, _): content(value)
        }
    }
}

/// Indicateur d'attente centré, avec de l'air autour (début d'une liste).
struct CenteredProgress: View {
    @Environment(\.palette) private var rm

    var body: some View {
        ProgressView()
            .controlSize(.large)
            .tint(rm.accent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 80)
    }
}

/// « Oups » : le message d'une erreur et le bouton « Réessayer ».
struct ErrorState: View {
    var message: String
    var onRetry: () -> Void
    @Environment(\.palette) private var rm

    init(_ message: String, onRetry: @escaping () -> Void) {
        self.message = message
        self.onRetry = onRetry
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Oups").rmStyle(.titleLarge)
            Text(message)
                .rmStyle(.bodyMedium)
                .foregroundStyle(rm.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 6)
            Button(action: onRetry) {
                Label("Réessayer", systemImage: "arrow.clockwise")
                    .rmStyle(.titleSmall)
                    .foregroundStyle(rm.label)
                    .padding(.horizontal, 18)
                    .frame(height: 50)
                    .overlay(Capsule().strokeBorder(rm.borderStrong, lineWidth: 1))
                    .contentShape(Capsule())
            }
            .buttonStyle(PressableStyle())
            .padding(.top, 16)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
        .padding(.vertical, 72)
    }
}

/// Une liste vide : grande icône (symbole SF), titre et explication.
struct EmptyState: View {
    var title: String
    var message: String
    var icon: String
    @Environment(\.palette) private var rm

    init(_ title: String, message: String, icon: String) {
        self.title = title
        self.message = message
        self.icon = icon
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: icon)
                .font(.system(size: 44, weight: .regular))
                .foregroundStyle(rm.tertiary)
                .frame(height: 52)
            Text(title)
                .rmStyle(.titleLarge)
                .multilineTextAlignment(.center)
                .padding(.top, 14)
            Text(message)
                .rmStyle(.bodyMedium)
                .foregroundStyle(rm.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
        .padding(.vertical, 80)
    }
}
