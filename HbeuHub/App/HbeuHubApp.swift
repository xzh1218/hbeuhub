import SwiftUI

@main
struct HbeuHubApp: App {
    @StateObject private var store = SiteStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
        }
    }
}
