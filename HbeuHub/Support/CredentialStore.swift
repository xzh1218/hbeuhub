import Foundation
import Security

struct Credential {
    let username: String
    let password: String
}

/// 登录凭据存钥匙串，按站点分条。不碰 UserDefaults，明文密码不进 plist。
enum CredentialStore {
    private static let service = "com.hbeuhub.credential"

    static func save(_ credential: Credential, for siteID: String) -> Bool {
        guard !credential.username.isEmpty else { return false }
        let payload = ["u": credential.username, "p": credential.password]
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return false }

        delete(for: siteID)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: siteID,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func load(for siteID: String) -> Credential? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: siteID,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String],
              let username = dict["u"], let password = dict["p"] else {
            return nil
        }
        return Credential(username: username, password: password)
    }

    static func hasCredential(for siteID: String) -> Bool {
        load(for: siteID) != nil
    }

    @discardableResult
    static func delete(for siteID: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: siteID
        ]
        return SecItemDelete(query as CFDictionary) == errSecSuccess
    }

    /// 删 App 前清干净，别在钥匙串里留孤儿。
    static func deleteAll(siteIDs: [String]) {
        for id in siteIDs { delete(for: id) }
    }
}
