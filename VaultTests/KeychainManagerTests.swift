import XCTest
@testable import Vault

final class KeychainManagerTests: XCTestCase {
    func testSetPasscodeReportsFailureWhenKeychainRejectsIt() {
        // errSecNotAvailable is what the keychain can return with no device passcode.
        let keychain = KeychainManager(addItem: { _ in errSecNotAvailable })
        XCTAssertFalse(keychain.setPasscode("123456"))
    }

    func testSetPasscodeReportsSuccessWhenKeychainAcceptsIt() {
        let keychain = KeychainManager(addItem: { _ in errSecSuccess })
        XCTAssertTrue(keychain.setPasscode("123456"))
    }
}
