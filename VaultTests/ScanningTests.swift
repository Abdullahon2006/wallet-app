import SwiftUI
import XCTest
@testable import Vault

final class ScannedFieldsTests: XCTestCase {
    private let today = Date(timeIntervalSince1970: 1_790_000_000) // September 2026

    private func fields(_ lines: String...) -> ScannedFields {
        OCRService.fields(from: lines, today: today, monthFirst: false)
    }

    func testPaymentCard() {
        let result = fields("MY BANK", "4532 0151 1283 0366", "VALID THRU 09/29", "ALEX MORGAN", "VISA")
        XCTAssertEqual(result.type, .creditDebit)
        XCTAssertEqual(result.number, "4532015112830366")
        XCTAssertEqual(result.expiry, "09/29")
        XCTAssertEqual(result.holder, "ALEX MORGAN")
    }

    func testNumberSplitOverLinesOnVerticalCards() {
        XCTAssertEqual(fields("VISA", "4532", "0151", "1283", "0366").number, "4532015112830366")
    }

    func testNumberFoundInPiecesOutOfOrderIsJoined() {
        func piece(_ text: String, x: Double, y: Double) -> OCRService.Fragment {
            .init(text: text, box: CGRect(x: x, y: y, width: 0.2, height: 0.09))
        }
        // What Vision really returned for a straight, sharp photo
        let rows = OCRService.rows(of: [
            piece("5425", x: 0.06, y: 0.49), piece("- 2334", x: 0.23, y: 0.48), piece("VALID THRU 01/30", x: 0.06, y: 0.31),
            piece("SAM TAYLOR", x: 0.06, y: 0.17), piece("3010 9903", x: 0.49, y: 0.5)
        ])
        XCTAssertEqual(rows, ["5425 - 2334 3010 9903", "VALID THRU 01/30", "SAM TAYLOR"])
        XCTAssertEqual(OCRService.fields(from: rows).number, "5425233430109903")
    }

    func testDigitsReadAsLettersAreCorrected() {
        XCTAssertEqual(fields("4532 O151 I283 0366").number, "4532015112830366")
    }

    func testLaterOfTwoDatesIsTheExpiry() {
        XCTAssertEqual(fields("VALID FROM 09/24", "UNTIL END 09/2029").expiry, "09/29")
    }

    func testBirthDateIsNotMistakenForAnExpiry() {
        let result = fields("DRIVING LICENCE", "15.04.1992", "20.06.2031", "AB1234567")
        XCTAssertEqual(result.type, .id)
        XCTAssertEqual(result.birthDate, "15/04/1992")
        XCTAssertEqual(result.expiry, "20/06/2031")
        XCTAssertEqual(result.number, "AB1234567")
        XCTAssertNil(fields("15/04/1992").expiry)
    }

    func testOtherTextBesideTheNumberIsIgnored() {
        XCTAssertEqual(fields("4532 0151 1283 0366 DEBIT").number, "4532015112830366")
        XCTAssertEqual(fields("CARD NO 4532 0151 1283 0366 09/29").number, "4532015112830366")
    }

    func testOtherNumbersAreNotGluedToTheCardNumber() {
        // Each of these passes the checksum together with the number after it
        XCTAssertEqual(fields("MEMBER SINCE 26", "4532 0151 1283 0366").number, "4532015112830366")
        XCTAssertEqual(fields("0", "4532 0151 1283 0366").number, "4532015112830366")
        XCTAssertEqual(fields("26 DEBIT 4532 0151 1283 0366").number, "4532015112830366")
        XCTAssertEqual(fields("0", "4532", "0151", "1283", "0366").number, "4532015112830366")
    }

    func testSplitFifteenDigitNumberIgnoresTheRowAbove() {
        for above in ["0", "24", "MEMBER SINCE 24", "MEMBER SINCE 2024"] {
            XCTAssertEqual(fields(above, "3782", "822463", "10005").number, "378282246310005", above)
        }
    }

    func testMemberNameIsReadButNotTheShopName() {
        let result = fields("COFFEE SHOP", "REWARDS", "ALEX MORGAN", "9820 1028")
        XCTAssertEqual(result.type, .loyalty)
        XCTAssertEqual(result.holder, "ALEX MORGAN")
        XCTAssertNil(fields("COFFEE SHOP", "REWARDS").holder)
    }

    func testHolderIsReadWhenADigitWasMisread() {
        let result = fields("WELLS FARGO", "4532 0151 1283 0367", "ALEX MORGAN")
        XCTAssertEqual(result.number, "4532015112830367")
        XCTAssertEqual(result.holder, "ALEX MORGAN")
    }

    func testUprightCardWithSomeVerticalTextIsNotTurned() {
        func text(_ dx: Double, _ dy: Double) -> OCRService.Fragment {
            .init(text: "", box: .zero, direction: CGVector(dx: dx, dy: dy))
        }
        XCTAssertNil(OCRService.turnToUpright([text(300, 0), text(200, 0), text(0, 800)]))
        XCTAssertNil(OCRService.turnToUpright([text(0, 90)]))
        XCTAssertNil(OCRService.turnToUpright([]))
        XCTAssertEqual(OCRService.turnToUpright([text(0, 300), text(5, 800)]), .right)
    }

    func testBankIsNotTakenForTheHolder() {
        XCTAssertNil(fields("WELLS FARGO", "4532 0151 1283 0366", "VALID THRU 09/29").holder)
        XCTAssertEqual(fields("CHASE SAPPHIRE", "4532 0151 1283 0366", "ALEX MORGAN VISA").holder, "ALEX MORGAN")
    }

    func testMixedCaseAndAccentedNames() {
        XCTAssertEqual(fields("4532 0151 1283 0366", "Alex O'Neil").holder, "Alex O'Neil")
        XCTAssertEqual(fields("4532 0151 1283 0366", "JOSÉ GARCÍA").holder, "JOSÉ GARCÍA")
    }

    func testDateOrderIsWorkedOutFromTheCard() {
        let american = fields("DRIVER LICENSE", "DOB 04/15/1992", "EXP 06/05/2031")
        XCTAssertEqual(american.birthDate, "15/04/1992")
        XCTAssertEqual(american.expiry, "05/06/2031")
        XCTAssertEqual(fields("PASSPORT", "20 JUN / JUIN 2031").expiry, "20/06/2031")
        XCTAssertEqual(fields("IDENTITY CARD", "2031-06-20").expiry, "20/06/2031")
    }

    func testCardWordingIsNotAName() {
        XCTAssertNil(fields("WORLD ELITE", "GOOD THRU", "AMERICAN EXPRESS", "DEBIT").holder)
    }

    func testBarcodeMakesItALoyaltyCard() {
        let result = OCRService.fields(from: ["COFFEE SHOP"], barcode: ("5901234123457", .ean13), today: today)
        XCTAssertEqual(result.type, .loyalty)
        XCTAssertEqual(result.barcodeData, "5901234123457")
    }

    func testNothingReadableIsEmpty() {
        XCTAssertTrue(fields("~", "x").isEmpty)
    }
}

final class CardDraftTests: XCTestCase {
    func testScanFillsOnlyEmptyFields() {
        var draft = CardDraft()
        draft.holder = "Typed Name"
        draft.fill(from: ScannedFields(number: "4532015112830366", holder: "SCANNED NAME"))
        XCTAssertEqual(draft.holder, "Typed Name")
        XCTAssertEqual(draft.number, "4532 0151 1283 0366")
    }

    func testScanKeepsATypeTheUserChose() {
        var draft = CardDraft()
        draft.type = .membership
        draft.fill(from: ScannedFields(type: .loyalty, barcodeData: "123", barcodeFormat: .code128))
        XCTAssertEqual(draft.type, .membership)
        XCTAssertEqual(draft.barcodeData, "123")
    }

    func testEditingWithoutChangesIsNotAChange() {
        let card = CardItem(type: .loyalty, displayName: "Shop", barcodeData: "123", barcodeFormat: .code128)
        XCTAssertEqual(CardDraft(card), CardDraft(card))
        let copy = CardItem()
        CardDraft(card).write(to: copy)
        XCTAssertEqual(CardDraft(copy), CardDraft(card))
    }

    func testWrongDigitIsPointedOut() {
        var draft = CardDraft()
        draft.number = "4532 0151 1283 0366"
        XCTAssertFalse(draft.numberLooksWrong)
        draft.number = "4532 0151 1283 0367"
        XCTAssertTrue(draft.numberLooksWrong)
    }

    func testExpiryIsFormattedWhileTyping() {
        XCTAssertEqual(["1", "12", "122", "1229", "12/299", "12/2029", "12/"].map(CardTypeConfig.formatExpiry),
                       ["1", "12", "12/2", "12/29", "12/29", "12/29", "12/"])
    }
}

final class CardPhotoTests: XCTestCase {
    private func photo(_ size: CGSize, _ draw: (CGContext) -> Void) -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { draw($0.cgContext) }.cgImage!
    }

    func testCardIsCroppedOutOfALargerPhoto() throws {
        let table = photo(CGSize(width: 1200, height: 1600)) { context in
            UIColor(white: 0.15, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1200, height: 1600))
            UIColor.white.setFill()
            context.fill(CGRect(x: 150, y: 500, width: 900, height: 567))
        }
        let card = try XCTUnwrap(CardPhoto.croppedToCard(table))
        XCTAssertEqual(Double(card.width) / Double(card.height), 1.586, accuracy: 0.06)
    }

    func testPhotoAlreadyShapedLikeACardIsLeftAlone() {
        XCTAssertNil(CardPhoto.croppedToCard(photo(CGSize(width: 1586, height: 1000)) { _ in }))
    }

    private func cardImage() -> CGImage {
        photo(CGSize(width: 1586, height: 1000)) { context in
            UIColor(red: 0.1, green: 0.1, blue: 0.4, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1586, height: 1000))
            for (text, y, size) in [("4532 0151 1283 0366", 480.0, 110.0), ("09/29", 680, 60), ("ALEX MORGAN", 820, 70)] {
                (text as NSString).draw(at: CGPoint(x: 100, y: y), withAttributes: [
                    .font: UIFont.monospacedSystemFont(ofSize: size, weight: .semibold), .foregroundColor: UIColor.white
                ])
            }
        }
    }

    func testSidewaysAndUpsideDownCardsAreTurnedUpright() async throws {
        for orientation in [CGImagePropertyOrientation.left, .right, .down] {
            let turned = try XCTUnwrap(CardPhoto.rotated(cardImage(), orientation))
            for readsText in [true, false] {
                let processed = await OCRService.process(turned, findsCard: false, readsText: readsText)
                let result = try XCTUnwrap(processed)
                let stored = try XCTUnwrap(CardPhoto.downsampled(result.photo))
                XCTAssertGreaterThan(stored.width, stored.height)
                XCTAssertEqual(result.fields.number, readsText ? "4532015112830366" : nil, "\(orientation.rawValue)")

                // Upright for certain: reading the stored photo again finds nothing to turn
                let again = await OCRService.process(stored, findsCard: false, readsText: true)
                XCTAssertEqual(again.flatMap { CardPhoto.downsampled($0.photo) }?.width, stored.width)
                XCTAssertEqual(again?.fields.holder, "ALEX MORGAN")
            }
        }
    }

    /// The whole path from a picked photo to filled-in fields.
    func testPhotoIsRead() async throws {
        let processed = await OCRService.process(cardImage(), findsCard: true, readsText: true)
        let result = try XCTUnwrap(processed)
        XCTAssertNil(result.uncropped)
        XCTAssertEqual(result.fields.number, "4532015112830366")
        XCTAssertEqual(result.fields.expiry, "09/29")
        XCTAssertEqual(result.fields.holder, "ALEX MORGAN")
    }
}

@MainActor
final class StoredPhotoTests: XCTestCase {
    private final class Recorder { var showsPhoto = false }

    private func view(_ data: Data, _ recorder: Recorder, redraw: Int) -> some View {
        StoredPhoto(data: data) { image in
            let _ = recorder.showsPhoto = image != nil
            Text("\(redraw)")
        }
    }

    private func waitForPhoto(_ recorder: Recorder) async throws {
        for _ in 0..<100 where !recorder.showsPhoto { try await Task.sleep(for: .milliseconds(20)) }
    }

    /// iOS empties the cache whenever it needs memory, also while a card is on screen.
    func testPhotoComesBackAfterTheCacheIsEmptied() async throws {
        let data = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 80, height: 50)).image { _ in }.pngData())
        XCTAssertNotNil(CardPhoto.image(from: data))

        let recorder = Recorder()
        let host = UIHostingController(rootView: view(data, recorder, redraw: 0))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(recorder.showsPhoto)

        CardPhoto.cache.removeAllObjects()
        host.rootView = view(data, recorder, redraw: 1)
        try await Task.sleep(for: .milliseconds(200))
        try await waitForPhoto(recorder)
        XCTAssertTrue(recorder.showsPhoto)
    }
}

final class BarcodeTests: XCTestCase {
    func testEAN13MatchesThePublishedExample() {
        // 4003994155486, the worked example in Wikipedia's EAN-13 article
        XCTAssertEqual(
            BarcodeGenerator.ean13Bars("4003994155486"),
            "101" + "0001101" + "0100111" + "0111101" + "0001011" + "0010111" + "0011101"
                + "01010" + "1100110" + "1001110" + "1001110" + "1011100" + "1001000" + "1010000" + "101"
        )
    }

    func testInvalidEAN13IsRejected() {
        XCTAssertNil(BarcodeGenerator.ean13Bars("4003994155487"))
        XCTAssertNil(BarcodeGenerator.ean13Bars("400399415548A"))
        XCTAssertNil(BarcodeGenerator.ean13Bars(""))
    }

    func testEveryFormatDraws() {
        for format in BarcodeFormat.allCases {
            XCTAssertNotNil(BarcodeGenerator.generate(from: "4003994155486", format: format), format.rawValue)
            XCTAssertTrue(BarcodeGenerator.canGenerate(from: "4003994155486", format: format), format.rawValue)
        }
    }
}
