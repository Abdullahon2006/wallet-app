import CryptoKit
import XCTest
@testable import Vault

final class CryptoManagerTests: XCTestCase {
    private let plaintext = Data("cards".utf8)

    func testNewBackupsUseTheStrongerFormat() throws {
        let encrypted = try CryptoManager.encrypt(plaintext, passphrase: "pass")
        XCTAssertEqual(encrypted.prefix(4), Data("VLT2".utf8))
        XCTAssertEqual(try CryptoManager.decrypt(encrypted, passphrase: "pass"), plaintext)
    }

    func testWrongPassphraseFails() throws {
        let encrypted = try CryptoManager.encrypt(plaintext, passphrase: "pass")
        XCTAssertThrowsError(try CryptoManager.decrypt(encrypted, passphrase: "nope"))
    }

    func testBackupsFromTheOldFormatStillOpen() throws {
        let salt = Data(repeating: 7, count: 32)
        let key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data("pass".utf8)), salt: salt,
            info: Data("com.vault.backup".utf8), outputByteCount: 32
        )
        let old = salt + (try XCTUnwrap(AES.GCM.seal(plaintext, using: key).combined))
        XCTAssertEqual(try CryptoManager.decrypt(old, passphrase: "pass"), plaintext)
    }
}

final class PasscodeThrottleTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "PasscodeThrottleTests"
    private let start = Date(timeIntervalSince1970: 1_000_000)

    override func setUp() {
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
    }

    private func throttle(after seconds: TimeInterval = 0) -> PasscodeThrottle {
        PasscodeThrottle(defaults: defaults, now: { self.start.addingTimeInterval(seconds) })
    }

    func testFirstFourFailuresHaveNoDelay() {
        for _ in 1...4 { throttle().recordFailure() }
        XCTAssertNil(throttle().lockedUntil)
    }

    func testFifthFailureLocksForThirtySecondsEvenAfterRelaunch() {
        for _ in 1...5 { throttle().recordFailure() }
        XCTAssertEqual(throttle(after: 29).lockedUntil, start.addingTimeInterval(30))
        XCTAssertNil(throttle(after: 30).lockedUntil)
    }

    func testFurtherFailuresWaitLonger() {
        for _ in 1...6 { throttle().recordFailure() }
        XCTAssertEqual(throttle().lockedUntil, start.addingTimeInterval(60))
    }

    func testSuccessResetsTheCount() {
        for _ in 1...4 { throttle().recordFailure() }
        throttle().recordSuccess()
        throttle().recordFailure()
        XCTAssertNil(throttle().lockedUntil)
    }
}

final class StoreProtectionTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: directory.appendingPathComponent(".default_SUPPORT/_EXTERNAL_DATA"), withIntermediateDirectories: true
        )
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    func testDirectoryIsExcludedFromDeviceBackups() throws {
        try StoreProtection.apply(to: directory)
        let fresh = URL(fileURLWithPath: directory.path)
        XCTAssertEqual(try fresh.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    }

    func testEveryStoreFileIsFullyProtected() throws {
        let files = ["default.store", "default.store-wal", ".default_SUPPORT/_EXTERNAL_DATA/image"]
            .map { directory.appendingPathComponent($0) }
        for file in files {
            try Data([1]).write(to: file, options: .completeFileProtectionUntilFirstUserAuthentication)
        }
        let before = try FileManager.default.attributesOfItem(atPath: files[0].path)[.protectionKey]
        try XCTSkipIf(before == nil, "File protection isn't reported here")

        try StoreProtection.apply(to: directory)

        for file in files {
            let level = try FileManager.default.attributesOfItem(atPath: file.path)[.protectionKey] as? FileProtectionType
            XCTAssertEqual(level, .complete, file.lastPathComponent)
        }
    }
}

@MainActor
final class SensitiveModeTests: XCTestCase {
    private func face(_ type: CardType, number: String? = "ABC1234567", secondary: String? = "4819", sensitive: Bool) -> CardVisualView {
        CardVisualView(type: type, displayName: "", cardNumber: number, secondaryField: secondary, colorHex: "#112233", isSensitive: sensitive)
    }

    func testNumbersAreMaskedOnEveryCardType() {
        for type in CardType.allCases {
            XCTAssertEqual(face(type, sensitive: true).shownNumber(placeholder: ""), "•••• 4567", type.rawValue)
        }
    }

    func testShortNumbersAreFullyMasked() {
        XCTAssertEqual(face(.id, number: "1234", sensitive: true).shownNumber(placeholder: ""), "••••")
    }

    func testPinsAndBirthDatesAreMasked() {
        XCTAssertEqual(face(.giftCard, sensitive: true).shownSecondary, "••••")
        XCTAssertEqual(face(.id, sensitive: true).shownSecondary, "••••")
    }

    func testTierIsNotMasked() {
        XCTAssertEqual(face(.loyalty, secondary: "Gold", sensitive: true).shownSecondary, "Gold")
    }

    func testNothingIsMaskedWhenSensitiveModeIsOff() {
        XCTAssertEqual(face(.giftCard, sensitive: false).shownNumber(placeholder: ""), "ABC1234567")
        XCTAssertEqual(face(.giftCard, sensitive: false).shownSecondary, "4819")
    }
}
