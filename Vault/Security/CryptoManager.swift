import CommonCrypto
import CryptoKit
import Foundation

/// Handles AES-256-GCM encryption/decryption for backup files.
/// Derives keys from user-supplied passphrases with PBKDF2, which is slow on purpose to resist guessing.
enum CryptoManager {
    /// Marks files that use PBKDF2. Older files have no header and use HKDF.
    private static let header = Data("VLT2".utf8)
    private static let pbkdf2Rounds: UInt32 = 600_000

    /// Encrypts data with AES-256-GCM using a passphrase-derived key.
    /// - Parameters:
    ///   - data: The plaintext data to encrypt.
    ///   - passphrase: User-supplied passphrase for key derivation.
    /// - Returns: Combined data: header (4 bytes) + salt (32 bytes) + nonce (12 bytes) + ciphertext + tag.
    static func encrypt(_ data: Data, passphrase: String) throws -> Data {
        let salt = generateSalt()
        let key = try deriveKey(from: passphrase, salt: salt)
        let nonce = AES.GCM.Nonce()
        let sealedBox = try AES.GCM.seal(data, using: key, nonce: nonce)

        guard let combined = sealedBox.combined else {
            throw CryptoError.encryptionFailed
        }

        // Prepend salt so we can re-derive the key on import
        return header + salt + combined
    }

    /// Decrypts data that was encrypted with `encrypt(_:passphrase:)`.
    /// - Parameters:
    ///   - data: The encrypted data (header + salt + nonce + ciphertext + tag).
    ///   - passphrase: The passphrase used during encryption.
    /// - Returns: The decrypted plaintext data.
    static func decrypt(_ data: Data, passphrase: String) throws -> Data {
        let isLegacy = !data.starts(with: header)
        let body = isLegacy ? data : data.dropFirst(header.count)
        guard body.count > 32 else {
            throw CryptoError.invalidData
        }

        let salt = Data(body.prefix(32))
        let sealedData = body.dropFirst(32)

        let key = isLegacy ? deriveLegacyKey(from: passphrase, salt: salt) : try deriveKey(from: passphrase, salt: salt)
        let sealedBox = try AES.GCM.SealedBox(combined: sealedData)
        return try AES.GCM.open(sealedBox, using: key)
    }

    // MARK: - Key derivation

    private static func deriveKey(from passphrase: String, salt: Data) throws -> SymmetricKey {
        var derived = [UInt8](repeating: 0, count: kCCKeySizeAES256)
        let status = CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2),
            passphrase, passphrase.utf8.count,
            Array(salt), salt.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
            pbkdf2Rounds,
            &derived, derived.count
        )
        guard status == kCCSuccess else { throw CryptoError.encryptionFailed }
        return SymmetricKey(data: derived)
    }

    /// Only for opening backups made before PBKDF2 was introduced.
    private static func deriveLegacyKey(from passphrase: String, salt: Data) -> SymmetricKey {
        let inputKey = SymmetricKey(data: Data(passphrase.utf8))
        let derived = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: inputKey,
            salt: salt,
            info: Data("com.vault.backup".utf8),
            outputByteCount: 32
        )
        return derived
    }

    private static func generateSalt(length: Int = 32) -> Data {
        var salt = Data(count: length)
        _ = salt.withUnsafeMutableBytes {
            SecRandomCopyBytes(kSecRandomDefault, length, $0.baseAddress!)
        }
        return salt
    }

    // MARK: - Errors

    enum CryptoError: LocalizedError {
        case encryptionFailed
        case invalidData

        var errorDescription: String? {
            switch self {
            case .encryptionFailed: return "Encryption failed."
            case .invalidData:      return "Invalid encrypted data."
            }
        }
    }
}
