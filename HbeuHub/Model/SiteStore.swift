import SwiftUI

final class SiteStore: ObservableObject {
    let sites: [SiteConfig]
    private let models: [String: WebViewModel]

    init(sites: [SiteConfig] = SiteConfig.all) {
        self.sites = sites
        var built: [String: WebViewModel] = [:]
        for site in sites {
            built[site.id] = WebViewModel(site: site)
        }
        self.models = built
    }

    func model(_ site: SiteConfig) -> WebViewModel {
        guard let model = models[site.id] else {
            preconditionFailure("缺少站点模型: \(site.id)")
        }
        return model
    }

    /// 从 hbeuhub:// 回跳、或从微信/支付宝跳回来的链接，路由到归属站点。
    /// 返回应该切换到的 tab id，不需要切换就返回 nil。
    @discardableResult
    func route(_ url: URL) -> String? {
        if url.scheme?.lowercased() == AppScheme.name {
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let raw = components?.queryItems?.first(where: { $0.name == "url" })?.value
            if let raw, let target = URL(string: raw),
               let site = sites.first(where: { $0.owns(target) }) {
                model(site).open(target)
                return site.id
            }
            return sites.first?.id
        }

        if let site = sites.first(where: { $0.owns(url) }) {
            model(site).open(url)
            return site.id
        }
        return nil
    }
}

enum AppScheme {
    static let name = "hbeuhub"
}
