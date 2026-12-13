import XCTest
@testable import Vault

final class BackupFileTests: XCTestCase {
    func testReadsNameAndContents() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).vaultbackup")
        try Data([1, 2, 3]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let file = try BackupFile(contentsOf: url)

        XCTAssertEqual(file.name, url.lastPathComponent)
        XCTAssertEqual(file.data, Data([1, 2, 3]))
    }
}
