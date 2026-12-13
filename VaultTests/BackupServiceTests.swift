import SwiftData
import XCTest
@testable import Vault

@MainActor
final class BackupServiceTests: XCTestCase {
    private var containers: [ModelContainer] = []

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: CardItem.self, Vault.Category.self,
            configurations: ModelConfiguration(UUID().uuidString, isStoredInMemoryOnly: true)
        )
        containers.append(container)
        return container.mainContext
    }

    private func export(_ context: ModelContext) throws -> Data {
        try BackupService.shared.exportBackup(modelContext: context, passphrase: "pass")
    }

    @discardableResult
    private func restore(_ data: Data, into context: ModelContext) throws -> BackupService.ImportSummary {
        try BackupService.shared.importBackup(data: data, passphrase: "pass", modelContext: context)
    }

    private func cards(_ context: ModelContext) throws -> [CardItem] {
        try context.fetch(FetchDescriptor<CardItem>())
    }

    func testRoundTripKeepsEveryField() throws {
        let source = try makeContext()
        let category = Vault.Category(name: "Travel")
        source.insert(category)
        source.insert(CardItem(
            type: .passport, displayName: "Passport", frontImageData: Data([1]), backImageData: Data([2]),
            cardNumber: "A1", expiryDate: "01/30", cardholderName: "Alex", secondaryField: "GBR", notes: "note",
            barcodeData: "xyz", barcodeFormat: .aztec, colorHex: "#112233", iconName: "star", category: category
        ))

        let target = try makeContext()
        try restore(export(source), into: target)

        let card = try XCTUnwrap(cards(target).first)
        XCTAssertEqual(card.secondaryField, "GBR")
        XCTAssertEqual(card.cardType, .passport)
        XCTAssertEqual(card.displayName, "Passport")
        XCTAssertEqual(card.frontImageData, Data([1]))
        XCTAssertEqual(card.backImageData, Data([2]))
        XCTAssertEqual(card.cardNumber, "A1")
        XCTAssertEqual(card.expiryDate, "01/30")
        XCTAssertEqual(card.cardholderName, "Alex")
        XCTAssertEqual(card.notes, "note")
        XCTAssertEqual(card.barcodeData, "xyz")
        XCTAssertEqual(card.barcodeFormat, .aztec)
        XCTAssertEqual(card.colorHex, "#112233")
        XCTAssertEqual(card.iconName, "star")
        XCTAssertEqual(card.category?.name, "Travel")
    }

    func testBackupWithoutSecondaryFieldStillDecodes() throws {
        let json = """
        {"id":"\(UUID().uuidString)","typeRawValue":"id","displayName":"Old","colorHex":"#112233",
         "iconName":"star","createdAt":0,"updatedAt":0}
        """
        let dto = try JSONDecoder().decode(BackupService.CardItemDTO.self, from: Data(json.utf8))
        XCTAssertEqual(dto.displayName, "Old")
    }

    func testEmptyVaultRoundTrips() throws {
        let summary = try restore(export(makeContext()), into: makeContext())
        XCTAssertEqual(summary.cardsImported, 0)
    }

    func testImportingTwiceDoesNotDuplicate() throws {
        let source = try makeContext()
        let category = Vault.Category(name: "Travel")
        source.insert(category)
        source.insert(CardItem(displayName: "Card", category: category))
        let data = try export(source)

        let target = try makeContext()
        try restore(data, into: target)
        let second = try restore(data, into: target)

        XCTAssertEqual(try cards(target).count, 1)
        XCTAssertEqual(try target.fetch(FetchDescriptor<Vault.Category>()).count, 1)
        XCTAssertEqual(second.cardsImported, 0)
    }

    func testImportKeepsCardEditedAfterTheBackup() throws {
        let context = try makeContext()
        let card = CardItem(displayName: "Before")
        context.insert(card)
        let data = try export(context)
        card.displayName = "Edited later"
        card.updatedAt = card.updatedAt.addingTimeInterval(60)

        try restore(data, into: context)

        XCTAssertEqual(try cards(context).map(\.displayName), ["Edited later"])
    }

    func testImportUpdatesCardWhenBackupIsNewer() throws {
        let context = try makeContext()
        let card = CardItem(displayName: "Newer")
        context.insert(card)
        let data = try export(context)
        card.displayName = "Stale"
        card.updatedAt = card.updatedAt.addingTimeInterval(-60)

        try restore(data, into: context)

        XCTAssertEqual(try cards(context).map(\.displayName), ["Newer"])
    }
}
