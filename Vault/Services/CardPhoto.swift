import CoreImage
import ImageIO
import UIKit
import Vision

/// Loads, crops and caches photos of cards.
enum CardPhoto {
    /// A card's width divided by its height.
    static let cardAspect: CGFloat = 1.586

    /// Enough detail for a full-width card on the sharpest iPhone screen.
    private static let displayPixels: CGFloat = 1250
    private static let storedPixels: CGFloat = 1800

    // MARK: - Display

    // NSCache is documented as thread-safe
    nonisolated(unsafe) private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 60
        return cache
    }()

    /// The photo if it has been decoded already.
    static func cachedImage(for data: Data) -> UIImage? {
        cache.object(forKey: cacheKey(data))
    }

    /// The photo at screen size, decoded only once so that scrolling and dragging stay smooth.
    static func image(from data: Data) -> UIImage? {
        let key = cacheKey(data)
        if let cached = cache.object(forKey: key) { return cached }
        guard let decoded = downsampled(data, maxPixels: displayPixels) else { return nil }
        let image = UIImage(cgImage: decoded)
        cache.setObject(image, forKey: key)
        return image
    }

    /// Samples the file instead of hashing megabytes each time a card is drawn.
    static func cacheKey(_ data: Data) -> NSString {
        guard !data.isEmpty else { return "" }
        var hasher = Hasher()
        data.withUnsafeBytes { bytes in
            for part in 0..<4 {
                let start = bytes.count * part / 4
                hasher.combine(bytes: UnsafeRawBufferPointer(rebasing: bytes[start..<min(start + 1024, bytes.count)]))
            }
            hasher.combine(bytes: UnsafeRawBufferPointer(rebasing: bytes.suffix(1024)))
        }
        return "\(data.count)-\(hasher.finalize())" as NSString
    }

    // MARK: - Import

    /// Decodes a photo the right way up and no larger than needed.
    static func downsampled(_ data: Data, maxPixels: CGFloat = storedPixels) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels
        ] as CFDictionary)
    }

    static func downsampled(_ image: UIImage) -> CGImage? {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let scale = min(1, storedPixels / max(pixels.width, pixels.height, 1))
        let size = CGSize(width: (pixels.width * scale).rounded(), height: (pixels.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format)
            .image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }.cgImage
    }

    static func encoded(_ image: CGImage) -> Data? {
        UIImage(cgImage: image).jpegData(compressionQuality: 0.85)
    }

    /// Finds the card in a photo and straightens it, or returns `nil` if there is nothing to crop.
    static func croppedToCard(_ image: CGImage) -> CGImage? {
        let width = CGFloat(image.width), height = CGFloat(image.height)
        // Already the shape of a card
        guard abs(width / height - cardAspect) > 0.1 else { return nil }

        let request = VNDetectRectanglesRequest()
        request.minimumAspectRatio = 0.55
        request.maximumAspectRatio = 0.75
        request.minimumSize = 0.35
        request.minimumConfidence = 0.7
        request.quadratureTolerance = 25
        request.maximumObservations = 1
        try? VNImageRequestHandler(cgImage: image).perform([request])
        guard let card = request.results?.first,
              card.boundingBox.width * card.boundingBox.height > 0.15 else { return nil }

        func corner(_ point: CGPoint) -> CIVector { CIVector(x: point.x * width, y: point.y * height) }
        let straightened = CIImage(cgImage: image).applyingFilter("CIPerspectiveCorrection", parameters: [
            "inputTopLeft": corner(card.topLeft), "inputTopRight": corner(card.topRight),
            "inputBottomLeft": corner(card.bottomLeft), "inputBottomRight": corner(card.bottomRight)
        ])
        return CIContext().createCGImage(straightened, from: straightened.extent)
    }

    static func rotated(_ image: CGImage, _ orientation: CGImagePropertyOrientation) -> CGImage? {
        let turned = CIImage(cgImage: image).oriented(orientation)
        return CIContext().createCGImage(turned, from: turned.extent)
    }
}
