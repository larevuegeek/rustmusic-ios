import CarPlay
import UIKit

/// La scène CarPlay (déclarée dans Info.plist) : l'interface vit le temps de la connexion à la
/// voiture. L'app peut être lancée par la voiture seule, sans fenêtre sur l'iPhone : tout passe par
/// `AppContainer.shared`, le même lecteur et les mêmes données que l'app.
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var controller: CarPlayController?

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        controller = CarPlayController(interface: interfaceController)
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        controller?.disconnect()
        controller = nil
    }
}
