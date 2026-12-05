import Foundation

// Deux petits outils du `Repository` pour ne pas refaire une requête déjà en cours : à
// l'ouverture, l'accueil, la bibliothèque, l'onglet Mix et CarPlay demandent souvent la même
// liste au même moment (des milliers d'albums sur une grosse bibliothèque).

/// Une valeur chargée une fois par portée (serveur, profil, bibliothèque…), puis gardée. Les
/// demandes faites pendant le chargement attendent le même ; abandonner l'attente (écran quitté)
/// n'annule pas le chargement partagé.
final class CachedLoad<Value: Sendable> {
    private var cached: (scope: String, value: Value)?
    private var loading: (scope: String, task: Task<Value, Error>)?

    /// La valeur gardée pour `scope`, sinon chargée par `load`. `force` : relue même si elle est
    /// gardée (un chargement déjà en cours pour cette portée suffit).
    func value(scope: String, force: Bool = false, _ load: @escaping @MainActor () async throws -> Value) async throws -> Value {
        if !force, let cached, cached.scope == scope { return cached.value }
        if let loading, loading.scope == scope { return try await loading.task.value }
        let task = Task { try await load() }
        loading = (scope, task)
        defer { if loading?.task == task { loading = nil } }
        let value = try await task.value
        // Pas gardée si `clear()` est passé entre-temps (déconnexion, autre profil)
        if loading?.task == task { cached = (scope, value) }
        return value
    }

    /// Oublie la valeur et abandonne le chargement en cours.
    func clear() {
        cached = nil
        loading?.task.cancel()
        loading = nil
    }
}

/// Une requête par clé à la fois : qui demande la même chose pendant qu'elle part attend la
/// même réponse.
final class InFlight<Value: Sendable> {
    private var running: [String: Task<Value, Error>] = [:]

    func run(_ key: String, _ work: @escaping @MainActor () async throws -> Value) async throws -> Value {
        if let task = running[key] { return try await task.value }
        let task = Task { try await work() }
        running[key] = task
        defer { if running[key] == task { running[key] = nil } }
        return try await task.value
    }

    /// Les demandes suivantes repartent au serveur ; celles en cours vont à leur terme pour qui
    /// les attend déjà.
    func forget() {
        running.removeAll()
    }

    /// Comme `forget()`, pour la seule clé `key`.
    func forget(_ key: String) {
        running[key] = nil
    }

    /// Abandonne les requêtes en cours (qui les attend reçoit une annulation).
    func cancelAll() {
        running.values.forEach { $0.cancel() }
        running.removeAll()
    }
}
