import CommonCrypto
import CryptoKit
import Foundation
import Security

enum SyncScope: String, CaseIterable, Codable, Identifiable {
    case manualCourses = "manual_courses"
    case reminders = "reminders"
    case prefs = "prefs"
    case eduSnapshot = "edu_snapshot"

    var id: String { rawValue }

    var schemaVersion: Int { 1 }
}

struct SyncEnvelope: Codable, Equatable {
    let scope: String?
    let rev: Int?
    let currentRev: Int?
    let cipher: String
    let kdf: String
    let iterations: Int
    let salt: String
    let iv: String
    let payload: String
    let schemaVersion: Int?
    let payloadSha256: String?
    let updatedAtMillis: Int64?
}

struct SyncPutResponse: Codable {
    let scope: String
    let rev: Int
    let globalRev: Int
    let salt: String
    let payloadSha256: String
    let updatedAtMillis: Int64
}

struct SyncMetaScopeInfo: Codable {
    let rev: Int
    let sha256: String?
    let sizeBytes: Int?
    let updatedByDeviceId: String?
    let updatedAtMillis: Int64?
}

struct SyncMetaResponse: Codable {
    let vaultId: String
    let exists: Bool
    let globalRev: Int
    let kdfSalt: String?
    let scopes: [String: SyncMetaScopeInfo]
}

enum SyncCryptoError: LocalizedError {
    case invalidSecret
    case invalidSalt
    case invalidIV
    case invalidPayload
    case keyDerivationFailed(Int32)
    case encryptionFailed
    case decryptionFailed

    var errorDescription: String? {
        switch self {
        case .invalidSecret: return "同步密钥无效"
        case .invalidSalt: return "KDF Salt 格式无效"
        case .invalidIV: return "AES-GCM IV 格式无效"
        case .invalidPayload: return "密文格式无效"
        case .keyDerivationFailed(let code): return "PBKDF2 密钥派生失败 (\(code))"
        case .encryptionFailed: return "数据加密失败"
        case .decryptionFailed: return "解密失败，请核对同步密钥是否一致"
        }
    }
}

enum SyncCrypto {
    static let cipherName = "aes-256-gcm-v1"
    static let kdfName = "pbkdf2-hmac-sha256"
    static let defaultIterations = 200_000

    static func normalizeSecret(_ secret: String) -> String {
        secret.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func deriveVaultId(secret: String) -> String {
        let normalized = normalizeSecret(secret)
        let digest = SHA256.hash(data: Data(("ecut:vault:" + normalized).utf8))
        return String(hexString(digest).prefix(32))
    }

    static func deriveAuthToken(secret: String) -> String {
        let normalized = normalizeSecret(secret)
        let digest = SHA256.hash(data: Data(("ecut:auth:" + normalized).utf8))
        return hexString(digest)
    }

    static func aadData(vaultId: String, scope: SyncScope, schemaVersion: Int) -> Data {
        Data("ecut_sync_v2|\(vaultId)|\(scope.rawValue)|\(schemaVersion)".utf8)
    }

    static func generateRandomSaltBase64() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
    }

    static func generateSyncSecret() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789abcdefghijkmnopqrstuvwxyz")
        var randomBytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, randomBytes.count, &randomBytes)
        var groups: [String] = []
        for g in 0..<4 {
            var chars: [Character] = []
            for i in 0..<6 {
                let idx = Int(randomBytes[g * 6 + i]) % alphabet.count
                chars.append(alphabet[idx])
            }
            groups.append(String(chars))
        }
        return "ecut-" + groups.joined(separator: "-")
    }

    static func deriveEncryptionKey(secret: String, saltData: Data, iterations: Int) throws -> SymmetricKey {
        let normalized = normalizeSecret(secret)
        guard !normalized.isEmpty else { throw SyncCryptoError.invalidSecret }
        guard saltData.count >= 16 else { throw SyncCryptoError.invalidSalt }

        let passwordData = Data(normalized.utf8)
        var derivedBytes = [UInt8](repeating: 0, count: 32)
        let status = passwordData.withUnsafeBytes { pwdPtr in
            saltData.withUnsafeBytes { saltPtr in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    pwdPtr.bindMemory(to: Int8.self).baseAddress,
                    passwordData.count,
                    saltPtr.bindMemory(to: UInt8.self).baseAddress,
                    saltData.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    UInt32(max(iterations, defaultIterations)),
                    &derivedBytes,
                    derivedBytes.count
                )
            }
        }
        guard status == kCCSuccess else {
            throw SyncCryptoError.keyDerivationFailed(status)
        }
        return SymmetricKey(data: Data(derivedBytes))
    }

    static func encrypt(
        plaintext: Data,
        secret: String,
        saltBase64: String,
        vaultId: String,
        scope: SyncScope,
        schemaVersion: Int = 1,
        iterations: Int = defaultIterations
    ) throws -> SyncEnvelope {
        guard let saltData = Data(base64Encoded: saltBase64), saltData.count >= 16 else {
            throw SyncCryptoError.invalidSalt
        }
        let key = try deriveEncryptionKey(secret: secret, saltData: saltData, iterations: iterations)
        let nonce = AES.GCM.Nonce()
        let aad = aadData(vaultId: vaultId, scope: scope, schemaVersion: schemaVersion)

        let sealed: AES.GCM.SealedBox
        do {
            sealed = try AES.GCM.seal(plaintext, using: key, nonce: nonce, authenticating: aad)
        } catch {
            throw SyncCryptoError.encryptionFailed
        }

        var combinedCipherAndTag = Data()
        combinedCipherAndTag.reserveCapacity(sealed.ciphertext.count + sealed.tag.count)
        combinedCipherAndTag.append(sealed.ciphertext)
        combinedCipherAndTag.append(sealed.tag)

        return SyncEnvelope(
            scope: scope.rawValue,
            rev: nil,
            currentRev: nil,
            cipher: cipherName,
            kdf: kdfName,
            iterations: iterations,
            salt: saltBase64,
            iv: Data(nonce).base64EncodedString(),
            payload: combinedCipherAndTag.base64EncodedString(),
            schemaVersion: schemaVersion,
            payloadSha256: nil,
            updatedAtMillis: nil
        )
    }

    static func decrypt(
        envelope: SyncEnvelope,
        secret: String,
        vaultId: String,
        scope: SyncScope
    ) throws -> Data {
        guard let saltData = Data(base64Encoded: envelope.salt), saltData.count >= 16 else {
            throw SyncCryptoError.invalidSalt
        }
        guard let ivData = Data(base64Encoded: envelope.iv), ivData.count == 12 else {
            throw SyncCryptoError.invalidIV
        }
        guard let combined = Data(base64Encoded: envelope.payload), combined.count >= 16 else {
            throw SyncCryptoError.invalidPayload
        }

        let key = try deriveEncryptionKey(secret: secret, saltData: saltData, iterations: envelope.iterations)
        let nonce = try AES.GCM.Nonce(data: ivData)
        let ciphertext = combined.prefix(combined.count - 16)
        let tag = combined.suffix(16)
        let schemaVer = envelope.schemaVersion ?? scope.schemaVersion
        let aad = aadData(vaultId: vaultId, scope: scope, schemaVersion: schemaVer)

        do {
            let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag)
            return try AES.GCM.open(box, using: key, authenticating: aad)
        } catch {
            throw SyncCryptoError.decryptionFailed
        }
    }

    private static func hexString(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}

final class SyncCredentialStore {
    static let defaultEndpointUrl = "https://sync.course.ysqgd.top"

    private let service = "com.aistudio.ecuttoolkit.sync"
    private let accountSecret = "ecut_sync_secret"

    private let enabledKey = "ecut_cloud_sync_enabled"
    private let endpointKey = "ecut_cloud_sync_endpoint"
    private let saltKey = "ecut_cloud_sync_kdf_salt"
    private let lastSyncMillisKey = "ecut_cloud_sync_last_millis"
    private let lastSyncStatusKey = "ecut_cloud_sync_last_status"
    private let globalRevKey = "ecut_cloud_sync_global_rev"

    var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    var endpointUrl: String {
        get {
            let raw = UserDefaults.standard.string(forKey: endpointKey)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return raw.isEmpty ? Self.defaultEndpointUrl : raw
        }
        set {
            let cleaned = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            UserDefaults.standard.set(cleaned.isEmpty ? Self.defaultEndpointUrl : cleaned, forKey: endpointKey)
        }
    }

    var kdfSaltBase64: String? {
        get { UserDefaults.standard.string(forKey: saltKey) }
        set { UserDefaults.standard.set(newValue, forKey: saltKey) }
    }

    var lastSyncMillis: Int64 {
        get { Int64(UserDefaults.standard.integer(forKey: lastSyncMillisKey)) }
        set { UserDefaults.standard.set(Int(truncatingIfNeeded: newValue), forKey: lastSyncMillisKey) }
    }

    var lastSyncStatusText: String {
        get { UserDefaults.standard.string(forKey: lastSyncStatusKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: lastSyncStatusKey) }
    }

    var globalRev: Int {
        get { UserDefaults.standard.integer(forKey: globalRevKey) }
        set { UserDefaults.standard.set(newValue, forKey: globalRevKey) }
    }

    func scopeRev(_ scope: SyncScope) -> Int {
        UserDefaults.standard.integer(forKey: "ecut_cloud_sync_rev_\(scope.rawValue)")
    }

    func setScopeRev(_ scope: SyncScope, rev: Int) {
        UserDefaults.standard.set(rev, forKey: "ecut_cloud_sync_rev_\(scope.rawValue)")
    }

    func isScopeDirty(_ scope: SyncScope) -> Bool {
        UserDefaults.standard.bool(forKey: "ecut_cloud_sync_dirty_\(scope.rawValue)")
    }

    func setScopeDirty(_ scope: SyncScope, dirty: Bool) {
        UserDefaults.standard.set(dirty, forKey: "ecut_cloud_sync_dirty_\(scope.rawValue)")
    }

    func resetSyncCursors() {
        kdfSaltBase64 = nil
        globalRev = 0
        for scope in SyncScope.allCases {
            setScopeRev(scope, rev: 0)
            setScopeDirty(scope, dirty: false)
        }
    }

    func loadSecret() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountSecret,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    func saveSecret(_ secret: String) {
        let normalized = SyncCrypto.normalizeSecret(secret)
        deleteSecret()
        guard !normalized.isEmpty, let data = normalized.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountSecret,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    func deleteSecret() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountSecret
        ]
        SecItemDelete(query as CFDictionary)
    }
}
