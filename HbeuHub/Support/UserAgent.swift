import Foundation

/// 留给以后要伪造 UA 的场景。现在三个站点都不需要：
/// - 正方教务的 broswer() 只看 UA 里有没有 AppleWebKit，WKWebView 默认 UA 就带
/// - washpayer 走 H5 支付，UA 里带 MicroMessenger 反而会走错分支
enum UserAgent {
    static let mobileSafari: String = {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "Mozilla/5.0 (iPhone; CPU iPhone OS \(v.majorVersion)_\(v.minorVersion) like Mac OS X) "
            + "AppleWebKit/605.1.15 (KHTML, like Gecko) "
            + "Version/\(v.majorVersion).0 Mobile/15E148 Safari/604.1"
    }()
}
