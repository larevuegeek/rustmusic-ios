import Foundation

/// Les erreurs de l'API et du réseau.
nonisolated enum ApiError: Error, LocalizedError, Sendable {
    /// Un refus de l'API, avec le message du serveur.
    case server(String)
    /// Une réponse HTTP en erreur, sans message du serveur.
    case http(Int)
    /// Serveur injoignable (réseau coupé, délai dépassé…).
    case unreachable
    /// Aucun serveur configuré, adresse invalide.
    case invalid(String)

    var errorDescription: String? { readable }

    var readable: String {
        switch self {
        case .server(let m): m
        case .http(let code):
            switch code {
            case 401: String(localized: "Session expirée, reconnectez-vous")
            case 403: String(localized: "Accès refusé")
            case 404: String(localized: "Introuvable", comment: "Erreur HTTP 404")
            case 503: String(localized: "Serveur occupé, réessayez dans un instant")
            default: String(localized: "Erreur du serveur (\(code))", comment: "Le code d'erreur HTTP")
            }
        case .unreachable: String(localized: "Serveur injoignable. Vérifiez votre connexion.")
        case .invalid(let m): m
        }
    }

    var httpCode: Int? {
        if case .http(let c) = self { return c }
        return nil
    }
}

nonisolated extension Error {
    /// Message lisible pour une erreur réseau ou de l'API.
    var readable: String {
        if let e = self as? ApiError { return e.readable }
        // Normalement jamais montrée ; sinon, pas le texte anglais du système
        if isCancellation { return String(localized: "Chargement interrompu") }
        if self is URLError { return ApiError.unreachable.readable }
        if self is DecodingError { return String(localized: "Réponse inattendue du serveur") }
        return (self as NSError).localizedDescription
    }

    /// Une coupure réseau (et pas un refus du serveur).
    var isNetwork: Bool {
        if let e = self as? ApiError, case .unreachable = e { return true }
        return self is URLError
    }

    /// Une tâche annulée (écran quitté, recherche remplacée) : jamais affichée comme une erreur.
    var isCancellation: Bool {
        if self is CancellationError { return true }
        if let u = self as? URLError, u.code == .cancelled { return true }
        return false
    }
}

nonisolated extension Envelope {
    /// Pour les écritures dont on n'attend rien : le serveur répond souvent `data: null` quand tout
    /// va bien. Une requête refusée lève le premier message du serveur, sinon `fallback`.
    func requireValid(_ fallback: String = String(localized: "Requête refusée")) throws {
        if !valid { throw ApiError.server(errors.values.first ?? fallback) }
    }

    /// Les données d'une réponse acceptée ; une réponse refusée ou vide lève une erreur.
    func unwrap() throws -> T {
        try requireValid()
        guard let data else { throw ApiError.server(String(localized: "Réponse vide", comment: "Erreur : le serveur n'a renvoyé aucune donnée")) }
        return data
    }
}
