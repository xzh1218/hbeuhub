import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: SiteStore
    @ObservedObject private var router = DeepLinkRouter.shared
    @State private var selection: String = SiteConfig.all.first?.id ?? "wash"
    @State private var appeared = false

    private var currentSite: SiteConfig {
        store.sites.first { $0.id == selection } ?? store.sites[0]
    }

    var body: some View {
        Group {
            if #available(iOS 18.0, *) {
                modernTabs
            } else {
                legacyTabs
            }
        }
        .tint(currentSite.tint)
        .opacity(appeared ? 1 : 0)
        .onAppear {
            withAnimation(Motion.page) { appeared = true }
        }
        .onOpenURL { url in
            if let target = store.route(url) {
                withAnimation(Motion.page) { selection = target }
            }
        }
        .onChange(of: router.pendingSite) { _, site in
            guard let site else { return }
            withAnimation(Motion.page) { selection = site }
            router.pendingSite = nil
        }
    }

    /// iOS 18 起的结构化 Tab。iPad 上自动折叠成侧边栏。
    @available(iOS 18.0, *)
    private var modernTabs: some View {
        TabView(selection: $selection) {
            ForEach(store.sites) { site in
                Tab(value: site.id) {
                    SiteScreen(model: store.model(site))
                } label: {
                    Label(site.tabTitle, systemImage: site.symbol)
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .sensoryFeedback(.selection, trigger: selection)
    }

    /// iOS 17 的写法，接口一致。
    private var legacyTabs: some View {
        TabView(selection: $selection) {
            ForEach(store.sites) { site in
                SiteScreen(model: store.model(site))
                    .tabItem { Label(site.tabTitle, systemImage: site.symbol) }
                    .tag(site.id)
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

#Preview {
    RootView()
        .environmentObject(SiteStore())
}
