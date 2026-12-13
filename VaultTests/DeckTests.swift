import SwiftData
import XCTest
@testable import Vault

final class FlipTurnTests: XCTestCase {
    func testDraggingLeftTurnsTheShortWay() {
        let angle = FlipTurn.angle(start: 0, translation: -200, width: 340)
        XCTAssertEqual(FlipTurn.restingAngle(start: 0, angle: angle, velocity: 0), -180)
    }

    func testSmallDragSpringsBack() {
        XCTAssertEqual(FlipTurn.restingAngle(start: 0, angle: 40, velocity: 0), 0)
    }

    func testFlickFlipsAtMostOnce() {
        XCTAssertEqual(FlipTurn.restingAngle(start: 0, angle: 30, velocity: 800), 180)
        XCTAssertEqual(FlipTurn.restingAngle(start: 180, angle: 250, velocity: 9000), 360)
    }

    func testFacingSide() {
        XCTAssertFalse(FlipTurn.isBack(0))
        XCTAssertTrue(FlipTurn.isBack(-180))
        XCTAssertFalse(FlipTurn.isBack(360))
    }
}

final class DeckOrderTests: XCTestCase {
    func testMoveShiftsTheCardsBetween() {
        var order = ["a", "b", "c", "d"]
        order.move("a", toPlaceOf: "c")
        XCTAssertEqual(order, ["b", "c", "a", "d"])
        order.move("d", toPlaceOf: "b")
        XCTAssertEqual(order, ["d", "b", "c", "a"])
    }

    func testCardsThatWereNeverMovedAreNewestFirst() {
        let old = CardItem(displayName: "old"), new = CardItem(displayName: "new"), moved = CardItem(displayName: "moved")
        old.createdAt = Date(timeIntervalSince1970: 1)
        new.createdAt = Date(timeIntervalSince1970: 2)
        moved.sortIndex = -1
        XCTAssertEqual([old, new, moved].sorted(by: CardItem.deckOrder).map(\.displayName), ["moved", "new", "old"])
    }

    func testPaymentNumberIsCopiedWithoutSpaces() {
        XCTAssertEqual(CardItem(type: .creditDebit, cardNumber: "4532 0151 1283 0366").copyableNumber, "4532015112830366")
        XCTAssertEqual(CardItem(type: .id, cardNumber: "AB 123").copyableNumber, "AB 123")
    }
}
