import Foundation

/// 站点级别的用户设置，写 UserDefaults。
/// 目前只有一条：覆盖站点的起始地址。学校哪天把教务系统搬了域名或者上了 HTTPS，
/// 在 App 里改一下就行，不用重新发版。
enum SiteSettings {
    private static let urlPrefix = "site.url."

    static func overrideURL(for siteID: String) -> String? {
        guard let raw = UserDefaults.standard.string(forKey: urlPrefix + siteID) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func setOverrideURL(_ raw: String?, for siteID: String) {
        let key = urlPrefix + siteID
        guard let raw else {
            UserDefaults.standard.removeObject(forKey: key)
            return
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(trimmed, forKey: key)
        }
    }

    /// 覆盖值只有能被解析成带 scheme 和 host 的 URL 才算数，否则退回默认。
    static func resolvedURL(siteID: String, fallback: URL) -> URL {
        guard let raw = overrideURL(for: siteID),
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host?.isEmpty == false else {
            return fallback
        }
        return url
    }
}
