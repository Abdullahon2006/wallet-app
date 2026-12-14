import SwiftUI

/// A single card rendered as a premium physical card in the wallet deck view.
struct CardRowView: View {
    let card: CardItem
    /// Shows the card even in Sensitive Mode.
    var isRevealed: Bool = false
    @State private var lockManager = LockManager.shared

    var body: some View {
        CardVisualView(
            type: card.cardType,
            displayName: card.displayName,
            cardNumber: card.cardNumber,
            cardholderName: card.cardholderName,
            expiryDate: card.expiryDate,
            secondaryField: card.secondaryField,
            colorHex: card.colorHex,
            frontImageData: card.frontImageData,
            categoryColor: card.category?.color,
            isSensitive: lockManager.isSensitiveModeEnabled && !isRevealed
        )
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
