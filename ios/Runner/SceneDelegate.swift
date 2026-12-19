import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
    override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        var handled = false
        for context in URLContexts {
            if TingPlatformBridge.shared.handleIncomingURL(context.url) {
                handled = true
            }
        }
        if !handled {
            super.scene(scene, openURLContexts: URLContexts)
        }
    }

    override func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        super.scene(scene, willConnectTo: session, options: connectionOptions)
        for context in connectionOptions.urlContexts {
            TingPlatformBridge.shared.handleIncomingURL(context.url)
        }
    }
}
