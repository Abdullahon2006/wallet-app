import XCTest
@testable import Vault

final class CardFormattingTests: XCTestCase {
    func testStoredSpacesAreNotGroupedAgain() {
        let card = CardItem(type: .creditDebit, cardNumber: "4532 1234 5678 8892")
        XCTAssertEqual(card.formattedNumber, "4532 1234 5678 8892")
    }

    func testUnspacedCardNumberIsGrouped() {
        let card = CardItem(type: .creditDebit, cardNumber: "4532123456788892")
        XCTAssertEqual(card.formattedNumber, "4532 1234 5678 8892")
    }

    func testIdentifiersAreShownAsEntered() {
        let card = CardItem(type: .id, cardNumber: "DL-9831048")
        XCTAssertEqual(card.formattedNumber, "DL-9831048")
    }

    func testBlankNameFallsBackToTypeName() {
        XCTAssertEqual(CardTypeConfig.resolvedName("  ", for: .creditDebit), "Credit / Debit")
    }

    func testEnteredNameIsTrimmedAndKept() {
        XCTAssertEqual(CardTypeConfig.resolvedName(" My Card ", for: .creditDebit), "My Card")
    }
}
