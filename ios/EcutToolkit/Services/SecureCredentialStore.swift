import Foundation
import Security

/// Keychain-backed credential vault for optional local "Remember Password"
/// on ECUT Unified Auth (CAS / aTrust).
final class SecureCredentialStore {
    struct SavedCredentials: Equatable {
        let username: String
        let password: String
        let rememberEnabled: Bool

        static let empty = SavedCredentials(username: "", password: "", rememberEnabled: false)
    }

    private let service = "com.aistudio.ecuttoolkit.credentials"
    private let accountUsername = "ecut_username"
    private let accountPassword = "ecut_password"
    private let rememberKey = "ecut_remember_enabled"

    func load() -> SavedCredentials {
        let remember = UserDefaults.standard.bool(forKey: rememberKey)
        guard remember else { return .empty }
        let user = readKeychain(account: accountUsername) ?? ""
        let pass = readKeychain(account: accountPassword) ?? ""
        return SavedCredentials(username: user, password: pass, rememberEnabled: true)
    }

    func save(username: String, password: String, rememberEnabled: BooleanLike) {
        let trimmedUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard rememberEnabled, !(trimmedUser.isEmpty && password.isEmpty) else {
            clear()
            return
        }
        UserDefaults.standard.set(true, forKey: rememberKey)
        writeKeychain(account: accountUsername, value: trimmedUser)
        writeKeychain(account: accountPassword, value: password)
    }

    func clear() {
        UserDefaults.standard.set(false, forKey: rememberKey)
        deleteKeychain(account: accountUsername)
        deleteKeychain(account: accountPassword)
    }

    typealias BooleanLike = Bool

    private func writeKeychain(account: String, value: String) {
        guard let data = value.data(using: .utf8) else { return }
        deleteKeychain(account: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    private func readKeychain(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func deleteKeychain(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
