import XCTest
@testable import Vault

final class KeychainManagerTests: XCTestCase {
    /// Separate from the app's entries, so running tests never removes a real passcode.
    private let service = "com.vault.tests"

    func testSetPasscodeReportsFailureWhenKeychainRejectsIt() {
        // errSecNotAvailable is what the keychain can return with no device passcode.
        let keychain = KeychainManager(service: service, addItem: { _ in errSecNotAvailable })
        XCTAssertFalse(keychain.setPasscode("123456"))
    }

    func testSetPasscodeReportsSuccessWhenKeychainAcceptsIt() {
        let keychain = KeychainManager(service: service, addItem: { _ in errSecSuccess })
        XCTAssertTrue(keychain.setPasscode("123456"))
    }
}
