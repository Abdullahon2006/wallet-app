import Foundation

/// The contents of the card form: what the user is typing, before it is saved.
struct CardDraft: Equatable {
    var type: CardType = .creditDebit {
        didSet {
            // Follow the type's colour until the user picks their own
            if colorHex == oldValue.defaultColor.toHex() { colorHex = type.defaultColor.toHex() }
        }
    }
    var name = ""
    var number = ""
    var holder = ""
    var expiry = ""
    var secondary = ""
    var notes = ""
    var colorHex = CardType.creditDebit.defaultColor.toHex()
    var category: Category?
    var frontPhoto: Data?
    var backPhoto: Data?
    var hasBarcode = false
    var barcodeData = ""
    var barcodeFormat: BarcodeFormat = .qr

    init() {}

    init(_ card: CardItem) {
        type = card.cardType
        name = card.displayName
        number = card.cardNumber ?? ""
        holder = card.cardholderName ?? ""
        expiry = card.expiryDate ?? ""
        secondary = card.secondaryField ?? ""
        notes = card.notes ?? ""
        colorHex = card.colorHex
        category = card.category
        frontPhoto = card.frontImageData
        backPhoto = card.backImageData
        hasBarcode = card.barcodeData != nil
        barcodeData = card.barcodeData ?? ""
        barcodeFormat = card.barcodeFormat ?? .qr
    }

    func write(to card: CardItem) {
        card.cardType = type
        card.iconName = type.iconName
        card.displayName = CardTypeConfig.resolvedName(name, for: type)
        card.cardNumber = number.trimmedOrNil
        card.cardholderName = holder.trimmedOrNil
        card.expiryDate = expiry.trimmedOrNil
        card.secondaryField = secondary.trimmedOrNil
        card.notes = notes.trimmedOrNil
        card.colorHex = colorHex
        card.category = category
        card.frontImageData = frontPhoto
        card.backImageData = backPhoto
        card.barcodeData = hasBarcode ? barcodeData.trimmedOrNil : nil
        card.barcodeFormat = card.barcodeData == nil ? nil : barcodeFormat
        card.updatedAt = Date()
    }

    /// Adds what a scan found, without touching anything already filled in.
    mutating func fill(from scan: ScannedFields) {
        // Only while the type is still the one the form starts with, so a choice the user made stays
        let isUntouched = type == CardDraft().type
            && [name, number, holder, expiry, secondary].allSatisfy(\.isEmpty)
        if let scannedType = scan.type, isUntouched { type = scannedType }
        if number.isEmpty, let value = scan.number { number = CardTypeConfig.formatNumber(value, for: type) }
        if holder.isEmpty, let value = scan.holder { holder = value }
        if expiry.isEmpty, let value = scan.expiry { expiry = value }
        if secondary.isEmpty, type == .id, let value = scan.birthDate { secondary = value }
        if !hasBarcode, let data = scan.barcodeData, let format = scan.barcodeFormat {
            hasBarcode = true
            barcodeData = data
            barcodeFormat = format
        }
    }

    /// Whether a complete card number has a typing or scanning mistake in it.
    var numberLooksWrong: Bool {
        let digits = number.filter(\.isNumber)
        return type == .creditDebit && digits.count >= 15 && !OCRService.passesLuhn(digits)
    }
}

private extension String {
    var trimmedOrNil: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
