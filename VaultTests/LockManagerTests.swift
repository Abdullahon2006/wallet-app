import XCTest
@testable import Vault

@MainActor
final class LockManagerTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "LockManagerTests"

    override func setUp() async throws {
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
    }

    private func makeManager(passcode: Bool, biometrics: Bool) -> LockManager {
        LockManager(hasPasscode: { passcode }, isBiometricAvailable: { biometrics }, defaults: defaults)
    }

    func testBackgroundingDoesNotLockWhenNothingCanUnlock() {
        let manager = makeManager(passcode: false, biometrics: false)
        manager.appDidEnterBackground()
        XCTAssertFalse(manager.isLocked)
    }

    func testBackgroundingLocksWhenPasscodeIsSet() {
        let manager = makeManager(passcode: true, biometrics: false)
        manager.unlock()
        manager.appDidEnterBackground()
        XCTAssertTrue(manager.isLocked)
    }

    func testBackgroundingLocksWhenOnlyBiometricsAreAvailable() {
        let manager = makeManager(passcode: false, biometrics: true)
        manager.unlock()
        manager.appDidEnterBackground()
        XCTAssertTrue(manager.isLocked)
    }

    func testBiometricSwitchOffDisablesBiometricUnlock() {
        defaults.set(false, forKey: "useBiometrics")
        XCTAssertFalse(makeManager(passcode: true, biometrics: true).isBiometricUnlockEnabled)
    }

    func testBiometricUnlockIsOnByDefault() {
        XCTAssertTrue(makeManager(passcode: true, biometrics: true).isBiometricUnlockEnabled)
    }

    func testBiometricSwitchOffIsIgnoredWithoutPasscodeToAvoidLockout() {
        defaults.set(false, forKey: "useBiometrics")
        XCTAssertTrue(makeManager(passcode: false, biometrics: true).isBiometricUnlockEnabled)
    }

    func testSavedSettingsAreAppliedAtLaunch() {
        defaults.set(true, forKey: "sensitiveMode")
        defaults.set(300.0, forKey: "autoLockInterval")
        let manager = makeManager(passcode: true, biometrics: false)
        XCTAssertTrue(manager.isSensitiveModeEnabled)
        XCTAssertEqual(manager.autoLockInterval, 300)
    }
}
