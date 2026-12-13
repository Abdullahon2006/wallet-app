import SwiftUI

extension View {
    /// Gives a view the outline, edge highlight and shadow of a physical card.
    func cardShape(shadow: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        // The empty view sets the size, so oversized artwork can't stretch the card
        return Color.clear
            .aspectRatio(CardPhoto.cardAspect, contentMode: .fit)
            .overlay { self }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.45), .white.opacity(0.15), .clear, .white.opacity(0.2)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            }
            // A plain shape behind the card is far cheaper to blur than the card itself
            .background {
                shape.fill(shadow).shadow(color: .black.opacity(0.4), radius: 10, y: 6)
            }
    }
}

struct CardGradient: View {
    let color: Color

    var body: some View {
        LinearGradient(
            colors: [color, color.opacity(0.82), Color(red: 0.05, green: 0.05, blue: 0.1)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .background(Color(red: 0.05, green: 0.05, blue: 0.1))
    }
}

/// A photo filling a card. Photos of another shape, such as a passport page, are shown whole over a blurred copy.
struct CardPhotoView: View {
    let image: UIImage
    /// When set, the photo is blurred beyond reading and this name is shown instead.
    var hiddenBehind: String?

    var body: some View {
        let aspect = image.size.width / image.size.height
        let isCardShaped = abs(aspect / CardPhoto.cardAspect - 1) < 0.15

        Color.black.overlay {
            filling(blur: hiddenBehind != nil ? 24 : (isCardShaped ? 0 : 20))
        }
        .overlay {
            if let hiddenBehind {
                VStack(spacing: 8) {
                    Image(systemName: "eye.slash.fill")
                        .font(.title3)
                    Text(hiddenBehind)
                        .font(.headline)
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black.opacity(0.35))
            } else if !isCardShaped {
                Image(uiImage: image).resizable().scaledToFit()
            }
        }
        .clipped()
    }

    @ViewBuilder
    private func filling(blur: CGFloat) -> some View {
        let photo = Image(uiImage: image).resizable().scaledToFill()
        if blur > 0 { photo.blur(radius: blur, opaque: true) } else { photo }
    }
}

/// The back of a card: its photo if there is one, otherwise a plain back with the security code.
struct CardBackView: View {
    let card: CardItem
    let isSensitive: Bool

    var body: some View {
        Group {
            if let image = CardPhoto.image(from: card.backImageData) {
                CardPhotoView(image: image, hiddenBehind: isSensitive ? "BACK" : nil)
            } else {
                ZStack {
                    CardGradient(color: card.color)
                    VStack(alignment: .leading, spacing: 16) {
                        Rectangle()
                            .fill(.black.opacity(0.75))
                            .frame(height: 44)

                        if let secondary = card.secondaryField, !secondary.isEmpty {
                            HStack {
                                Text(CardTypeConfig.config(for: card.cardType).secondaryLabel)
                                Spacer()
                                Text(isSensitive && card.cardType.isSecondaryFieldSensitive ? "•••" : secondary)
                                    .fontDesign(.monospaced)
                                    .fontWeight(.semibold)
                            }
                            .font(.footnote)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .foregroundStyle(.black)
                            .padding(10)
                            .background(.white.opacity(0.9), in: RoundedRectangle(cornerRadius: 4))
                            .padding(.horizontal, 18)
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(.top, 24)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
            }
        }
        .cardShape(shadow: card.color)
    }
}
