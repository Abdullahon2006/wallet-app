import SwiftUI

/// A photorealistic, high-fidelity card visualization supporting distinct layouts and materials
/// for every card type (Credit/Debit, ID, Loyalty, Passport, Membership, Transit, Gift Card).
struct CardVisualView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var type: CardType
    var displayName: String
    var cardNumber: String?
    var cardholderName: String?
    var expiryDate: String?
    var secondaryField: String?
    var colorHex: String
    var frontImageData: Data?
    var categoryColor: Color?
    var isSensitive: Bool = false
    /// Sample text in empty fields, for the preview shown while filling in a card.
    var showsPlaceholders: Bool = false

    var baseColor: Color {
        Color(hex: colorHex) ?? type.defaultColor
    }

    var body: some View {
        Group {
            if let frontImageData {
                // A photo already shows the real card, so nothing is drawn over it
                StoredPhoto(data: frontImageData) { image in
                    if let image {
                        CardPhotoView(image: image, hiddenBehind: isSensitive ? title : nil)
                    } else {
                        CardGradient(color: baseColor)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(title), photo")
            } else {
                // Backgrounds, unlike a ZStack, can't push the text around when the artwork is larger than the card
                face
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background { glossOverlay }
                    .background { backgroundPattern }
                    .background { CardGradient(color: baseColor) }
            }
        }
        .cardShape(shadow: baseColor)
    }

    private var face: some View {
        VStack(spacing: 0) {
            switch type {
            case .creditDebit:
                creditDebitFace
            case .id:
                idCardFace
            case .passport:
                passportFace
            case .loyalty:
                loyaltyFace
            case .membership:
                membershipFace
            case .giftCard:
                giftCardFace
            case .custom:
                customFace
            }
        }
        .padding(18)
        .modifier(ShrinkEnlargedText())
        // The face has a fixed shape, so its text grows only as far as fits.
        .dynamicTypeSize(.large ... .accessibility1)
    }

    // MARK: - Backgrounds & Overlays

    @ViewBuilder
    private var backgroundPattern: some View {
        switch type {
        case .creditDebit:
            // Curved metallic wave ripples
            GeometryReader { geo in
                Circle()
                    .stroke(Color.white.opacity(0.06), lineWidth: 50)
                    .frame(width: geo.size.width * 1.2, height: geo.size.width * 1.2)
                    .offset(x: geo.size.width * 0.35, y: -geo.size.height * 0.4)
                Circle()
                    .stroke(Color.white.opacity(0.04), lineWidth: 30)
                    .frame(width: geo.size.width * 0.9, height: geo.size.width * 0.9)
                    .offset(x: -geo.size.width * 0.25, y: geo.size.height * 0.4)
            }

        case .id:
            // Guilloche micro security mesh
            VStack(spacing: 6) {
                ForEach(0..<12, id: \.self) { _ in
                    Rectangle()
                        .fill(Color.white.opacity(0.025))
                        .frame(height: 1)
                }
            }
            .rotationEffect(.degrees(-15))

        case .passport:
            // Leather / deep texture with gold corner flourishes
            ZStack {
                Color.black.opacity(0.15)
                Rectangle()
                    .stroke(Color(hex: "#F59E0B")!.opacity(0.2), lineWidth: 1)
                    .padding(8)
            }

        case .loyalty, .membership:
            // Bold geometric accent
            Circle()
                .fill(Color.white.opacity(0.05))
                .frame(width: 260, height: 260)
                .offset(x: 130, y: -40)

        case .giftCard, .custom:
            // Diagonal beam
            LinearGradient(
                colors: [.white.opacity(0.08), .clear],
                startPoint: .topTrailing,
                endPoint: .bottomLeading
            )
        }
    }

    private var glossOverlay: some View {
        LinearGradient(
            colors: [
                .white.opacity(0.18),
                .white.opacity(0.03),
                .clear,
                .white.opacity(0.06)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .allowsHitTesting(false)
    }

    // MARK: - 1. Credit / Debit Face

    private var creditDebitFace: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header: Bank / Card Name & Contactless + Category
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .scaledFont(size: 15, weight: .bold, design: .rounded)
                        .foregroundStyle(.white)
                        .tracking(1.0)
                        .lineLimit(1)

                    Text("DEBIT / CREDIT")
                        .scaledFont(size: 8, weight: .semibold)
                        .foregroundStyle(.white.opacity(0.55))
                        .tracking(1.2)
                }

                Spacer()

                HStack(spacing: 8) {
                    if let catColor = categoryColor {
                        Circle()
                            .fill(catColor)
                            .frame(width: 8, height: 8)
                    }

                    Image(systemName: "wave.3.right")
                        .scaledFont(size: 14, weight: .semibold)
                        .foregroundStyle(.white.opacity(0.75))
                }
            }

            Spacer()

            // EMV Smart Chip
            EMVChipView(size: 34, isGold: true)
                .padding(.bottom, 6)

            // Card Number (embossed feel)
            if let number = formattedCardNumber {
                Text(number)
                    .scaledFont(size: 16, weight: .semibold, design: .monospaced)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.5), radius: 1, x: 0, y: 1)
                    .tracking(2.0)
                    .lineLimit(1)
            }

            Spacer()

            // Footer: Cardholder, Valid Thru, Network
            HStack(alignment: .bottom) {
                if let holder = shownHolder(placeholder: "Name on card") {
                    VStack(alignment: .leading, spacing: 2) {
                        if showsObviousCaptions {
                            Text("CARDHOLDER")
                                .scaledFont(size: 7, weight: .bold)
                                .foregroundStyle(.white.opacity(0.5))
                                .tracking(1.0)
                        }

                        Text(holder.uppercased())
                            .scaledFont(size: 11, weight: .bold, design: .rounded)
                            .foregroundStyle(.white)
                            .tracking(0.8)
                            .lineLimit(1)
                    }
                }

                Spacer()

                if let exp = expiryDate, !exp.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        if showsObviousCaptions {
                            Text("VALID THRU")
                                .scaledFont(size: 7, weight: .bold)
                                .foregroundStyle(.white.opacity(0.5))
                                .tracking(0.8)
                        }

                        Text(exp)
                            .scaledFont(size: 11, weight: .semibold, design: .monospaced)
                            .foregroundStyle(.white)
                    }
                    .padding(.trailing, 10)
                }

                CardNetworkBadge(network: CardNetwork.detect(from: cardNumber))
            }
        }
    }

    // MARK: - 2. ID / Driver's License Face

    private var idCardFace: some View {
        VStack(alignment: .leading, spacing: 8) {
            // State / Authority Header Bar
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "person.text.rectangle.fill")
                        .font(.caption)
                    Text(title)
                        .scaledFont(size: 12, weight: .black, design: .rounded)
                        .tracking(1.0)
                }
                .foregroundStyle(.white)

                Spacer()
            }
            .padding(.bottom, 2)

            Divider()
                .background(.white.opacity(0.2))

            // Body: Photo slot & Info Grid
            HStack(alignment: .top, spacing: 14) {
                // Photo slot / Avatar
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(.white.opacity(0.12))
                        .frame(width: 58, height: 72)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(.white.opacity(0.3), lineWidth: 1)
                        )

                    VStack(spacing: 4) {
                        Image(systemName: "person.fill")
                            .scaledFont(size: 30)
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }

                // Field Details
                VStack(alignment: .leading, spacing: 5) {
                    if let number = shownNumber(placeholder: "AB1234567") {
                        VStack(alignment: .leading, spacing: 1) {
                            if showsObviousCaptions {
                                Text("ID NO.")
                                    .scaledFont(size: 7, weight: .bold)
                                    .foregroundStyle(.white.opacity(0.5))
                            }
                            Text(number)
                                .scaledFont(size: 12, weight: .bold, design: .monospaced)
                                .foregroundStyle(.white)
                        }
                    }

                    if let holder = shownHolder(placeholder: "Full name") {
                        VStack(alignment: .leading, spacing: 1) {
                            if showsObviousCaptions {
                                Text("NAME")
                                    .scaledFont(size: 7, weight: .bold)
                                    .foregroundStyle(.white.opacity(0.5))
                            }
                            Text(holder.uppercased())
                                .scaledFont(size: 11, weight: .bold)
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                    }

                    HStack(spacing: 12) {
                        if let dob = shownSecondary {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("DOB")
                                    .scaledFont(size: 7, weight: .bold)
                                    .foregroundStyle(.white.opacity(0.5))
                                Text(dob)
                                    .scaledFont(size: 9, weight: .semibold, design: .monospaced)
                                    .foregroundStyle(.white)
                            }
                        }

                        if let exp = expiryDate, !exp.isEmpty {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("EXP")
                                    .scaledFont(size: 7, weight: .bold)
                                    .foregroundStyle(.white.opacity(0.5))
                                Text(exp)
                                    .scaledFont(size: 9, weight: .semibold, design: .monospaced)
                                    .foregroundStyle(Color(hex: "#F87171")!)
                            }
                        }
                    }
                }

                Spacer()
            }

            Spacer()
        }
    }

    // MARK: - 3. Passport Face

    private var passportFace: some View {
        VStack(spacing: 6) {
            // Gold Seal Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("PASSPORT")
                        .scaledFont(size: 14, weight: .black, design: .serif)
                        .foregroundStyle(Color(hex: "#FDE047")!)
                        .tracking(3.0)

                    if title != "PASSPORT" {
                        Text(title)
                            .scaledFont(size: 8, weight: .bold)
                            .foregroundStyle(.white.opacity(0.8))
                            .tracking(1.0)
                    }
                }

                Spacer()

                Image(systemName: "globe")
                    .font(.title2)
                    .foregroundStyle(Color(hex: "#FDE047")!.opacity(0.85))
            }

            Spacer()

            // Main info section
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    if let holder = shownHolder(placeholder: "Full name") {
                        Text(holder.uppercased())
                            .scaledFont(size: 13, weight: .bold, design: .serif)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }

                    HStack(spacing: 14) {
                        if let number = shownNumber(placeholder: "AB1234567") {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("PASSPORT NO.")
                                    .scaledFont(size: 7, weight: .bold)
                                    .foregroundStyle(Color(hex: "#FDE047")!.opacity(0.6))
                                Text(number)
                                    .scaledFont(size: 11, weight: .bold, design: .monospaced)
                                    .foregroundStyle(.white)
                            }
                        }

                        if let exp = expiryDate, !exp.isEmpty {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("EXPIRY")
                                    .scaledFont(size: 7, weight: .bold)
                                    .foregroundStyle(Color(hex: "#FDE047")!.opacity(0.6))
                                Text(exp)
                                    .scaledFont(size: 10, weight: .semibold, design: .monospaced)
                                    .foregroundStyle(.white)
                            }
                        }

                        if let nat = shownSecondary {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("NATIONALITY")
                                    .scaledFont(size: 7, weight: .bold)
                                    .foregroundStyle(Color(hex: "#FDE047")!.opacity(0.6))
                                Text(nat.uppercased())
                                    .scaledFont(size: 10, weight: .semibold)
                                    .foregroundStyle(.white)
                            }
                        }
                    }
                }

                Spacer()
            }
        }
    }

    // MARK: - 4. Loyalty / Rewards Face

    private var loyaltyFace: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .scaledFont(size: 15, weight: .bold, design: .rounded)
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    if let tier = shownSecondary {
                        HStack(spacing: 4) {
                            Image(systemName: "star.fill")
                                .scaledFont(size: 8)
                            Text(tier.uppercased())
                                .scaledFont(size: 8, weight: .heavy)
                        }
                        .foregroundStyle(.white.opacity(0.85))
                    }
                }

                Spacer()

                Image(systemName: type.iconName)
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.7))
            }

            Spacer()

            if let holder = shownHolder(placeholder: "Member name") {
                Text(holder)
                    .scaledFont(size: 14, weight: .semibold)
                    .foregroundStyle(.white)
            }

            HStack(alignment: .bottom) {
                if let number = shownNumber(placeholder: "98201 02819") {
                    Text(number)
                        .scaledFont(size: 13, weight: .medium, design: .monospaced)
                        .foregroundStyle(.white.opacity(0.9))
                }

                Spacer()

                if let exp = expiryDate, !exp.isEmpty {
                    Text("EXP: \(exp)")
                        .scaledFont(size: 9, weight: .bold, design: .monospaced)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
    }

    // MARK: - 5. Membership Face

    private var membershipFace: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .scaledFont(size: 14, weight: .bold, design: .rounded)
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    if let tier = shownSecondary {
                        Text(tier.uppercased())
                            .scaledFont(size: 8, weight: .heavy)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }

                Spacer()

                Image(systemName: "person.crop.rectangle.fill")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.75))
            }

            Spacer()

            if let holder = shownHolder(placeholder: "Member name") {
                Text(holder)
                    .scaledFont(size: 14, weight: .bold)
                    .foregroundStyle(.white)
            }

            HStack(alignment: .bottom) {
                if let number = shownNumber(placeholder: "MEM-00000") {
                    Text(number)
                        .scaledFont(size: 12, weight: .medium, design: .monospaced)
                        .foregroundStyle(.white.opacity(0.85))
                }

                Spacer()

                if let exp = expiryDate, !exp.isEmpty {
                    Text("VALID: \(exp)")
                        .scaledFont(size: 9, weight: .semibold, design: .monospaced)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
    }

    // MARK: - 6. Gift Card Face

    private var giftCardFace: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .scaledFont(size: 15, weight: .bold, design: .rounded)
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text("PREPAID VOUCHER")
                        .scaledFont(size: 8, weight: .bold)
                        .foregroundStyle(.white.opacity(0.55))
                }

                Spacer()

                Image(systemName: "gift.fill")
                    .font(.title2)
                    .foregroundStyle(Color(hex: "#FDE047")!)
            }

            Spacer()

            if let number = shownNumber(placeholder: "XXXX-XXXX-XXXX") {
                Text(number)
                    .scaledFont(size: 14, weight: .bold, design: .monospaced)
                    .foregroundStyle(.white)
                    .tracking(1.5)
            }

            Spacer()

            HStack {
                if let holder = cardholderName, !holder.isEmpty {
                    Text(holder)
                        .scaledFont(size: 10, weight: .medium)
                        .foregroundStyle(.white.opacity(0.75))
                }

                Spacer()

                if let pin = shownSecondary {
                    Text("PIN: \(pin)")
                        .scaledFont(size: 10, weight: .bold, design: .monospaced)
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
        }
    }

    // MARK: - 7. Custom / Transit Face

    private var customFace: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .scaledFont(size: 14, weight: .bold, design: .rounded)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: type.iconName)
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.8))
            }

            Spacer()

            HStack {
                if let sec = shownSecondary {
                    Text(sec)
                        .scaledFont(size: 11, weight: .heavy, design: .rounded)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.white.opacity(0.15), in: Capsule())
                }
                Spacer()
            }

            Spacer()

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 1) {
                    if let number = shownNumber(placeholder: "0000 0000 0000") {
                        Text(number)
                            .scaledFont(size: 12, weight: .bold, design: .monospaced)
                            .foregroundStyle(.white)
                    }

                    if let holder = cardholderName, !holder.isEmpty {
                        Text(holder)
                            .scaledFont(size: 10, weight: .medium)
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }

                Spacer()

                if let exp = expiryDate, !exp.isEmpty {
                    Text(exp)
                        .scaledFont(size: 10, weight: .semibold, design: .monospaced)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
    }

    // MARK: - Helper Formatting

    /// At the largest text sizes, captions whose value speaks for itself make way for that value.
    private var showsObviousCaptions: Bool {
        !dynamicTypeSize.isAccessibilitySize
    }

    private var title: String {
        (displayName.isEmpty ? type.displayName : displayName).uppercased()
    }

    private func shownHolder(placeholder: String) -> String? {
        guard let cardholderName, !cardholderName.isEmpty else { return showsPlaceholders ? placeholder : nil }
        return cardholderName
    }

    /// The number as it should appear on the card, or `nil` to leave it out.
    func shownNumber(placeholder: String) -> String? {
        guard let cardNumber, !cardNumber.isEmpty else { return showsPlaceholders ? placeholder : nil }
        guard isSensitive else { return cardNumber }
        return cardNumber.count > 4 ? "•••• \(cardNumber.suffix(4))" : "••••"
    }

    /// The type-specific field as it should appear on the card, or `nil` if empty.
    var shownSecondary: String? {
        guard let secondaryField, !secondaryField.isEmpty else { return nil }
        return isSensitive && type.isSecondaryFieldSensitive ? "••••" : secondaryField
    }

    private var formattedCardNumber: String? {
        guard let number = cardNumber, !number.isEmpty else {
            return showsPlaceholders ? "••••  ••••  ••••  ••••" : nil
        }
        if isSensitive {
            let digits = number.filter { $0.isNumber }
            let last4 = digits.suffix(4)
            return "••••  ••••  ••••  \(last4)"
        }
        return CardTypeConfig.formatNumber(number, for: type)
    }
}

/// Keeps enlarged text on one line by shrinking it, though never below its default size.
private struct ShrinkEnlargedText: ViewModifier {
    // Based on 100 because scaled values are rounded to whole pixels.
    @ScaledMetric private var percent: CGFloat = 100

    func body(content: Content) -> some View {
        content
            .lineLimit(percent > 100 ? 1 : nil)
            .minimumScaleFactor(100 / max(percent, 100))
    }
}
