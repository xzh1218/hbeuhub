import Foundation

/// WebKit 对 programmatic `setCookie` 写进去的 cookie 不保证落到 disk。
/// 实测：正方的 JSESSIONID（host-only、无 Expires）补了过期时间再 setCookie，
/// 接口不报错，但 `Library/WebKit/WebsiteDataStore/<UUID>/Cookies/` 一直是空的。
/// 而 washpayer 那份来自 HTTP 响应的 cookie 正常写盘。
///
/// 所以本地再存一份，冷启动时在第一次 load 之前恢复到 HTTPCookieStore。
/// JSESSIONID 属于凭证，放 UserDefaults 而不是 Keychain 是为了避开主线程阻塞，
/// 它在 App 沙盒内，其他 App 读不到。
enum CookieArchive {
    private static func storageKey(_ siteID: String) -> String { "cookie.archive.\(siteID)" }

    static func save(_ cookies: [HTTPCookie], for siteID: String) {
        let payload: [[String: Any]] = cookies.compactMap { cookie in
            guard let props = cookie.properties else { return nil }
            var flat: [String: Any] = [:]
            for (key, value) in props {
                flat[key.rawValue] = value
            }
            return flat.isEmpty ? nil : flat
        }
        guard !payload.isEmpty else { return }
        UserDefaults.standard.set(payload, forKey: storageKey(siteID))
    }

    static func load(for siteID: String) -> [HTTPCookie] {
        guard let raw = UserDefaults.standard.array(forKey: storageKey(siteID)) as? [[String: Any]] else {
            return []
        }
        return raw.compactMap { flat in
            var props: [HTTPCookiePropertyKey: Any] = [:]
            for (key, value) in flat {
                props[HTTPCookiePropertyKey(key)] = value
            }
            return HTTPCookie(properties: props)
        }
    }

    static func clear(for siteID: String) {
        UserDefaults.standard.removeObject(forKey: storageKey(siteID))
    }
}
