import Foundation
import Security
import CryptoKit

/// Manages all Keychain interactions for Vault.
/// Stores a salted passcode hash — never the raw passcode.
final class KeychainManager: @unchecked Sendable {
    static let shared = KeychainManager()
    private let addItem: (CFDictionary) -> OSStatus

    init(
        service: String = "com.vault.keychain",
        addItem: @escaping (CFDictionary) -> OSStatus = { SecItemAdd($0, nil) }
    ) {
        self.service = service
        self.addItem = addItem
    }

    // MARK: - Keychain keys
    private let passcodeHashAccount  = "com.vault.passcode-hash"
    private let passcodeSaltAccount  = "com.vault.passcode-salt"
    private let service: String

    // MARK: - Passcode (salted HKDF hash)

    /// Whether a passcode has been configured.
    var hasPasscode: Bool {
        readData(account: passcodeHashAccount) != nil
    }

    /// Stores a passcode as a salted HKDF-SHA256 hash. Never stores the raw passcode.
    /// - Returns: `false` if the Keychain refused it, e.g. because the device has no passcode.
    func setPasscode(_ passcode: String) -> Bool {
        let salt = generateSalt()
        let hash = deriveKey(from: passcode, salt: salt)
        guard saveData(salt, account: passcodeSaltAccount),
              saveData(hash, account: passcodeHashAccount) else {
            removePasscode()
            return false
        }
        return true
    }

    /// Verifies a passcode against the stored hash.
    func verifyPasscode(_ passcode: String) -> Bool {
        guard let storedSalt = readData(account: passcodeSaltAccount),
              let storedHash = readData(account: passcodeHashAccount) else {
            return false
        }
        let candidateHash = deriveKey(from: passcode, salt: storedSalt)
        return candidateHash == storedHash
    }

    /// Removes the stored passcode (used when changing / disabling passcode).
    func removePasscode() {
        deleteData(account: passcodeHashAccount)
        deleteData(account: passcodeSaltAccount)
    }

    // MARK: - Key derivation (CryptoKit HKDF)

    private func deriveKey(from passcode: String, salt: Data, keyLength: Int = 32) -> Data {
        let inputKey = SymmetricKey(data: Data(passcode.utf8))
        let derived = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: inputKey,
            salt: salt,
            info: Data("com.vault.passcode".utf8),
            outputByteCount: keyLength
        )
        return derived.withUnsafeBytes { Data($0) }
    }

    private func generateSalt(length: Int = 32) -> Data {
        var salt = Data(count: length)
        let result = salt.withUnsafeMutableBytes {
            SecRandomCopyBytes(kSecRandomDefault, length, $0.baseAddress!)
        }
        guard result == errSecSuccess else {
            fatalError("Failed to generate random salt")
        }
        return salt
    }

    // MARK: - Low-level Keychain CRUD

    @discardableResult
    private func saveData(_ data: Data, account: String) -> Bool {
        // Delete any existing item first
        deleteData(account: account)

        let query: [String: Any] = [
            kSecClass as String:                kSecClassGenericPassword,
            kSecAttrService as String:          service,
            kSecAttrAccount as String:          account,
            kSecValueData as String:            data,
            kSecAttrAccessible as String:       kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
        ]
        let status = addItem(query as CFDictionary)
        guard status == errSecSuccess else {
            print("[KeychainManager] Save failed for \(account): \(status)")
            return false
        }
        return true
    }

    private func readData(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String:                kSecClassGenericPassword,
            kSecAttrService as String:          service,
            kSecAttrAccount as String:          account,
            kSecReturnData as String:           true,
            kSecMatchLimit as String:           kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    private func deleteData(account: String) {
        let query: [String: Any] = [
            kSecClass as String:                kSecClassGenericPassword,
            kSecAttrService as String:          service,
            kSecAttrAccount as String:          account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
