import SwiftUI
import UIKit

/// 快捷操作的投递点。Info.plist 里的 UIApplicationShortcutItems 被点中后，
/// SceneDelegate 把目标站点写进这里，RootView 监听后切 tab。
final class DeepLinkRouter: ObservableObject {
    static let shared = DeepLinkRouter()

    @Published var pendingSite: String?

    private init() {}
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Default Configuration",
                                          sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    /// 冷启动时快捷操作从这里进来。
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        if let item = connectionOptions.shortcutItem {
            handle(item)
        }
    }

    /// App 已经在运行时点快捷操作。
    func windowScene(_ windowScene: UIWindowScene,
                     performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        handle(shortcutItem)
        completionHandler(true)
    }

    private func handle(_ item: UIApplicationShortcutItem) {
        guard item.type == "com.hbeuhub.shortcut",
              let site = item.userInfo?["site"] as? String else { return }
        DispatchQueue.main.async {
            DeepLinkRouter.shared.pendingSite = site
        }
    }
}
