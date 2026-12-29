import UIKit

@objc(MeloXExternalDisplaySceneDelegate)
@MainActor
final class ExternalDisplaySceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        if #available(iOS 27.0, *) { return }
        guard ExternalDisplayLyricsCoordinator.isExternalDisplayRole(session.role),
              let windowScene = scene as? UIWindowScene else {
            return
        }
        ExternalDisplayLyricsCoordinator.shared.sceneDidConnect(windowScene, delegate: self)
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        if #available(iOS 27.0, *) { return }
        guard let windowScene = scene as? UIWindowScene,
              ExternalDisplayLyricsCoordinator.isExternalDisplayRole(windowScene.session.role) else {
            return
        }
        ExternalDisplayLyricsCoordinator.shared.sceneDidConnect(windowScene, delegate: self)
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        if #available(iOS 27.0, *) { return }
        guard let windowScene = scene as? UIWindowScene,
              ExternalDisplayLyricsCoordinator.isExternalDisplayRole(windowScene.session.role) else {
            return
        }
        ExternalDisplayLyricsCoordinator.shared.sceneDidConnect(windowScene, delegate: self)
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        if #available(iOS 27.0, *) { return }
        window = nil
        guard let windowScene = scene as? UIWindowScene else { return }
        ExternalDisplayLyricsCoordinator.shared.sceneDidDisconnect(windowScene)
    }
}
