import SwiftUI
import XCTest
@testable import Vault

@MainActor
final class TextSizeTests: XCTestCase {
    private func card(_ type: CardType) -> some View {
        CardVisualView(
            type: type, displayName: "Everyday", cardNumber: "4532123456789012",
            cardholderName: "Alex Morgan", expiryDate: "12/29", secondaryField: "1990-01-01", colorHex: "#4338CA"
        )
        .frame(width: 340)
    }

    private func render(_ view: some View, at size: DynamicTypeSize) throws -> UIImage {
        try XCTUnwrap(ImageRenderer(content: view.environment(\.dynamicTypeSize, size)).uiImage)
    }

    private func height(_ view: some View, at size: DynamicTypeSize) throws -> CGFloat {
        try render(view, at: size).size.height
    }

    /// Compares pixels with a small tolerance, since two renders of the same view can differ by a rounding step.
    private func looksTheSame(_ a: UIImage, _ b: UIImage) throws -> Bool {
        let (a, b) = (try pixels(a), try pixels(b))
        return a.count == b.count && zip(a, b).allSatisfy { abs(Int($0) - Int($1)) <= 2 }
    }

    private func pixels(_ image: UIImage) throws -> [UInt8] {
        let source = try XCTUnwrap(image.cgImage)
        var bytes = [UInt8](repeating: 0, count: source.width * source.height * 4)
        let context = CGContext(
            data: &bytes, width: source.width, height: source.height, bitsPerComponent: 8, bytesPerRow: source.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        try XCTUnwrap(context).draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
        return bytes
    }

    func testScaledFontMatchesFixedSizeAtDefaultTextSize() throws {
        XCTAssertEqual(
            try height(Text("8").scaledFont(size: 28), at: .large),
            try height(Text("8").font(.system(size: 28)), at: .large)
        )
    }

    func testScaledFontGrowsWithTextSize() throws {
        let digit = Text("8").scaledFont(size: 28)
        XCTAssertGreaterThan(try height(digit, at: .accessibility1), try height(digit, at: .large) * 1.4)
    }

    func testEveryCardFaceRespondsToTextSizeAndKeepsItsShape() throws {
        for type in CardType.allCases {
            let normal = try render(card(type), at: .large)
            let large = try render(card(type), at: .accessibility1)
            XCTAssertFalse(try looksTheSame(normal, large), "\(type)")
            XCTAssertEqual(normal.size, large.size, "\(type)")
        }
    }

    func testCardTextStopsGrowingWhereTheFaceIsFull() throws {
        for type in CardType.allCases {
            let largest = try render(card(type), at: .accessibility5)
            XCTAssertTrue(try looksTheSame(largest, render(card(type), at: .accessibility1)), "\(type)")
        }
    }
}
