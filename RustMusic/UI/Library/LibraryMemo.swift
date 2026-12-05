import Foundation

/// Une valeur dérivée (tri, groupes) calculée une fois pour des entrées données : relue telle
/// quelle tant que `key` ne change pas, au lieu d'être recalculée à chaque `body`. À garder dans
/// un `@State`.
///
/// Pourquoi pas un `@State` mis à jour dans `onChange` : la valeur serait d'abord périmée pendant
/// un rendu (la liste sauterait d'un tri à l'autre). Ici elle suit ses entrées dans le même rendu.
/// La classe n'est pas observée : la remplir pendant `body` ne relance pas de rendu. Comparer la
/// clé reste bon marché, un tableau inchangé partageant son stockage (égalité immédiate).
final class LibraryMemo<Value> {
    private var key: [AnyHashable]?
    private var value: Value?

    func callAsFunction(_ key: [AnyHashable], _ make: () -> Value) -> Value {
        if let value, self.key == key { return value }
        let v = make()
        self.key = key
        value = v
        return v
    }
}
