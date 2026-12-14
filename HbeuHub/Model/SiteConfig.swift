import Foundation

/// 一个入口站点的全部配置。三站各自独立：独立 WKWebsiteDataStore、独立 WKWebView、独立 URL scheme 策略。
struct SiteConfig: Identifiable, Hashable {
    let id: String
    let title: String
    let tabTitle: String
    /// 出厂地址。用户在 App 里改过就用 SiteSettings 里的覆盖值，这里不动。
    let defaultURL: URL
    let symbol: String
    /// 站点主色，`#RRGGBB`。三站各一色，Tab 选中态和进度条都跟着它走。
    let accentHex: String
    /// 每个站点一个固定 UUID，WKWebsiteDataStore 靠它把 cookie / localStorage 分仓落盘。
    /// 改这个值等于给该站点换一套全新登录态，别随手动。
    let dataStoreID: UUID
    /// 判定“这个页面属于本站”的域名后缀，用于回跳和分享。
    let hosts: [String]
    /// nil = 用 WebKit 默认 UA。正方教务只认 UA 里有没有 AppleWebKit，不需要伪造。
    let userAgent: String?
    /// 内网站点用自签 HTTPS 证书时打开；公网站点务必保持 false。
    let trustAnyCertificate: Bool
    /// 只有依赖 jWeixin / ap.scan 扫码的站点才注入扫码 shim，避免污染其他页面的全局变量。
    let needsScannerBridge: Bool
    /// 登录页有固定字段 id 的站点才开自动填表。
    let supportsCredentialAutofill: Bool
    /// 首屏骨架上的说明文字。
    let blurb: String

    /// 每次读都取最新的覆盖值，改完地址立刻生效，不用重建 WebView。
    var startURL: URL {
        SiteSettings.resolvedURL(siteID: id, fallback: defaultURL)
    }

    var isURLCustomized: Bool {
        SiteSettings.overrideURL(for: id) != nil
    }

    /// 改过地址以后域名可能也变了，归属判断要把覆盖值带上。
    var effectiveHosts: [String] {
        var list = hosts
        if let overridden = SiteSettings.resolvedURL(siteID: id, fallback: defaultURL).host?.lowercased(),
           !list.contains(overridden) {
            list.append(overridden)
        }
        return list
    }

    var host: String { startURL.host ?? "" }

    func owns(_ url: URL?) -> Bool {
        guard let host = url?.host?.lowercased() else { return false }
        return effectiveHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}

extension SiteConfig {
    static let wash = SiteConfig(
        id: "wash",
        title: "洗衣房",
        tabTitle: "洗衣",
        defaultURL: URL(string: "https://www.washpayer.com/user/index.html#/pages/device/selectPort?marketing=1")!,
        symbol: "washer.fill",
        accentHex: "#2F7CF6",
        dataStoreID: UUID(uuidString: "6F1D2C00-0000-4000-A000-000000000001")!,
        hosts: ["washpayer.com"],
        userAgent: nil,
        trustAnyCertificate: false,
        needsScannerBridge: true,
        supportsCredentialAutofill: false,
        blurb: "扫码开机，看剩余时间"
    )

    static let jwglxt = SiteConfig(
        id: "jwglxt",
        title: "教务系统",
        tabTitle: "教务",
        defaultURL: URL(string: "http://jwgl.hbeu.edu.cn/jwglxt/xtgl/login_slogin.html")!,
        symbol: "graduationcap.fill",
        accentHex: "#1F9D6B",
        dataStoreID: UUID(uuidString: "6F1D2C00-0000-4000-A000-000000000002")!,
        hosts: ["hbeu.edu.cn", "219.138.200.19"],
        userAgent: nil,
        trustAnyCertificate: false,
        needsScannerBridge: false,
        supportsCredentialAutofill: true,
        blurb: "课表、成绩、考试安排"
    )

    static let plat = SiteConfig(
        id: "plat",
        title: "慧新E校",
        tabTitle: "校园",
        defaultURL: URL(string: "https://hghxyx.hbeu.edu.cn/plat/shouyeUser")!,
        symbol: "building.columns.fill",
        accentHex: "#7C5CE0",
        dataStoreID: UUID(uuidString: "6F1D2C00-0000-4000-A000-000000000003")!,
        hosts: ["hbeu.edu.cn"],
        userAgent: nil,
        trustAnyCertificate: false,
        needsScannerBridge: false,
        supportsCredentialAutofill: false,
        blurb: "校园服务与一卡通"
    )

    static let all: [SiteConfig] = [.wash, .jwglxt, .plat]
}
