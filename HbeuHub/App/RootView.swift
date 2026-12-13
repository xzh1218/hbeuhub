import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: SiteStore
    @State private var selection: String = SiteConfig.all.first?.id ?? "wash"

    var body: some View {
        TabView(selection: $selection) {
            ForEach(store.sites) { site in
                SiteScreen(model: store.model(site))
                    .tabItem { Label(site.tabTitle, systemImage: site.symbol) }
                    .tag(site.id)
            }
        }
        .onOpenURL { url in
            if let target = store.route(url) {
                selection = target
            }
        }
    }
}

#Preview {
    RootView()
        .environmentObject(SiteStore())
}
