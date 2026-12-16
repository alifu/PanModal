//
//  SceneDelegate.swift
//  PanModal
//
//  Created for the UIScene lifecycle, which is required by the iOS 27 SDK.
//

import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = UINavigationController(rootViewController: SampleViewController())
        window.makeKeyAndVisible()
        self.window = window
    }
}
