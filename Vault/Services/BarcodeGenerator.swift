import Foundation
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// Generates barcode and QR code images using CoreImage filters.
enum BarcodeGenerator {

    private static let context = CIContext()

    /// Whether `data` fits the format. Cheap enough to check while typing, since nothing is drawn.
    static func canGenerate(from data: String, format: BarcodeFormat) -> Bool {
        generateCIImage(from: data, format: format) != nil
    }

    /// Generates a barcode/QR image from the given data string and format.
    /// - Parameters:
    ///   - data: The string to encode.
    ///   - format: The barcode format to generate.
    ///   - size: The largest size to draw, in pixels.
    /// - Returns: A rendered `UIImage`, or `nil` if the data doesn't fit the format.
    static func generate(from data: String, format: BarcodeFormat, size: CGSize = CGSize(width: 1200, height: 1200)) -> UIImage? {
        guard let ciImage = generateCIImage(from: data, format: format) else { return nil }

        // Whole multiples keep every bar the same width, which scanners rely on
        let scale = max(1, min(size.width / ciImage.extent.width, size.height / ciImage.extent.height).rounded(.down))
        let scaledImage = ciImage.samplingNearest().transformed(by: CGAffineTransform(scaleX: scale, y: scale))

        guard let cgImage = context.createCGImage(scaledImage, from: scaledImage.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    // MARK: - EAN-13

    /// The 95 black (1) and white (0) bars of an EAN-13 code, or `nil` if `data` isn't a valid one.
    /// A 12-digit UPC code is an EAN-13 starting with 0.
    static func ean13Bars(_ data: String) -> String? {
        let digits = (data.count == 12 ? "0" + data : data).compactMap { $0.isASCII ? $0.wholeNumberValue : nil }
        guard digits.count == 13, [12, 13].contains(data.count) else { return nil }
        let sum = digits.dropLast().enumerated().reduce(0) { $0 + $1.element * ($1.offset % 2 == 0 ? 1 : 3) }
        guard (10 - sum % 10) % 10 == digits[12] else { return nil }

        let left = ["0001101", "0011001", "0010011", "0111101", "0100011", "0110001", "0101111", "0111011", "0110111", "0001011"]
        let inverted: (String) -> String = { String($0.map { $0 == "0" ? "1" : "0" }) }
        // The first digit isn't drawn; it decides which of the next six use the mirrored pattern
        let mirrored = ["000000", "001011", "001101", "001110", "010011", "011001", "011100", "010101", "010110", "011010"]
        let leftHalf = zip(digits[1...6], mirrored[digits[0]]).map { digit, isMirrored in
            isMirrored == "1" ? String(inverted(left[digit]).reversed()) : left[digit]
        }
        let rightHalf = digits[7...12].map { inverted(left[$0]) }
        return "101" + leftHalf.joined() + "01010" + rightHalf.joined() + "101"
    }

    private static func ean13Image(_ data: String) -> CIImage? {
        guard let bars = ean13Bars(data) else { return nil }
        let quietZone = String(repeating: "0", count: 11)
        let row = (quietZone + bars + quietZone).map { $0 == "1" ? UInt8(0) : UInt8(255) }
        let height = 50
        let pixels = Data((0..<height).flatMap { _ in row })
        return CIImage(
            bitmapData: pixels, bytesPerRow: row.count, size: CGSize(width: row.count, height: height),
            format: .L8, colorSpace: CGColorSpaceCreateDeviceGray()
        )
    }

    // MARK: - CoreImage filter generation

    private static func generateCIImage(from data: String, format: BarcodeFormat) -> CIImage? {
        guard let messageData = data.data(using: .utf8) else { return nil }

        switch format {
        case .qr:
            let filter = CIFilter.qrCodeGenerator()
            filter.message = messageData
            filter.correctionLevel = "M"
            return filter.outputImage

        case .ean13:
            return ean13Image(data)

        case .code128:
            let filter = CIFilter.code128BarcodeGenerator()
            filter.message = messageData
            filter.quietSpace = 7
            return filter.outputImage

        case .pdf417:
            let filter = CIFilter.pdf417BarcodeGenerator()
            filter.message = messageData
            return filter.outputImage

        case .aztec:
            let filter = CIFilter.aztecCodeGenerator()
            filter.message = messageData
            filter.correctionLevel = 23
            return filter.outputImage
        }
    }
}
