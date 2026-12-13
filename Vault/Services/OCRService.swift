import CoreGraphics
import Foundation
import Vision

/// What could be read from a photo of a card. Everything is optional, and meant to be checked by the user.
struct ScannedFields: Equatable, Sendable {
    var type: CardType?
    var number: String?
    var expiry: String?
    var holder: String?
    var birthDate: String?
    var barcodeData: String?
    var barcodeFormat: BarcodeFormat?

    var isEmpty: Bool { self == ScannedFields() }
}

/// Reads cards on the device using Apple's Vision framework. No network calls.
enum OCRService {

    /// A photo ready to store, with the text and barcode found on it.
    struct Result: Sendable {
        var photo: Data
        /// The photo before cropping, if it was cropped.
        var uncropped: Data?
        var fields: ScannedFields
    }

    /// Prepares a photo and reads it. Runs off the main thread.
    /// - Parameters:
    ///   - findsCard: Whether to look for the card inside a larger photo. The document camera has already done so.
    ///   - readsText: Off for the back of a card, whose text usually includes the security code.
    static func process(_ image: CGImage, findsCard: Bool, readsText: Bool) async -> Result? {
        await Task.detached(priority: .userInitiated) {
            let cropped = findsCard ? CardPhoto.croppedToCard(image) : nil
            var photo = cropped ?? image
            var lines = readsText ? recognizeText(in: photo) : []

            // A card photographed sideways reads best once it is turned
            if photo.height > photo.width {
                let upright = readsText ? lines : recognizeText(in: photo)
                var bestScore = score(upright)
                for orientation in [CGImagePropertyOrientation.left, .right] {
                    guard let turned = CardPhoto.rotated(photo, orientation) else { continue }
                    let turnedLines = recognizeText(in: turned)
                    if score(turnedLines) > bestScore * 1.3 {
                        bestScore = score(turnedLines)
                        photo = turned
                        if readsText { lines = turnedLines }
                    }
                }
            }

            guard let data = CardPhoto.encoded(photo) else { return nil }
            return Result(
                photo: data,
                uncropped: cropped == nil ? nil : CardPhoto.encoded(image),
                // The uncropped photo can hold a barcode printed outside the detected edges
                fields: fields(from: lines.map(\.text), rows: rows(of: lines), barcode: detectBarcode(in: photo) ?? detectBarcode(in: image))
            )
        }.value
    }

    // MARK: - Vision

    /// A piece of text and where it is, measured from the bottom left corner of the photo.
    struct Fragment {
        var text: String
        var confidence: Float = 1
        var box: CGRect
    }

    private static func recognizeText(in image: CGImage) -> [Fragment] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Language correction "fixes" names and numbers into dictionary words
        request.usesLanguageCorrection = false
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
        } catch {
            print("[OCR] Text recognition failed: \(error.localizedDescription)")
        }
        return (request.results ?? []).compactMap { found in
            found.topCandidates(1).first.map { Fragment(text: $0.string, confidence: $0.confidence, box: found.boundingBox) }
        }
    }

    private static func score(_ lines: [Fragment]) -> Float {
        lines.reduce(0) { $0 + Float($1.text.count) * $1.confidence }
    }

    private static func detectBarcode(in image: CGImage) -> (data: String, format: BarcodeFormat)? {
        let request = VNDetectBarcodesRequest()
        try? VNImageRequestHandler(cgImage: image).perform([request])
        guard let found = request.results?.first(where: { $0.payloadStringValue?.isEmpty == false }),
              let payload = found.payloadStringValue else { return nil }
        switch found.symbology {
        case .qr:     return (payload, .qr)
        case .pdf417: return (payload, .pdf417)
        case .aztec:  return (payload, .aztec)
        case .ean13:  return (payload, .ean13)
        // Formats Vault can't draw are shown as Code 128, which carries the same data
        default:      return (payload, .code128)
        }
    }

    // MARK: - Field extraction

    /// Joins text printed side by side, top to bottom. A widely spaced card number is often found in pieces, out of order.
    static func rows(of fragments: [Fragment]) -> [String] {
        var rows: [[Fragment]] = []
        for fragment in fragments.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let neighbour = rows.last?.last,
               abs(neighbour.box.midY - fragment.box.midY) < min(neighbour.box.height, fragment.box.height) / 2 {
                rows[rows.count - 1].append(fragment)
            } else {
                rows.append([fragment])
            }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") }
    }

    /// - Parameters:
    ///   - lines: The text as it was found.
    ///   - rows: The same text with neighbouring pieces joined.
    static func fields(
        from lines: [String], rows: [String]? = nil, barcode: (data: String, format: BarcodeFormat)? = nil, today: Date = Date()
    ) -> ScannedFields {
        let rows = rows ?? lines
        var fields = ScannedFields()
        fields.barcodeData = barcode?.data
        fields.barcodeFormat = barcode?.format
        fields.holder = holderName(in: lines) ?? holderName(in: rows)

        let text = rows.joined(separator: "\n").uppercased()
        func mentions(_ words: String...) -> Bool { words.contains { text.contains($0) } }

        if mentions("PASSPORT", "PASPORT") {
            fields.type = .passport
        } else if mentions("DRIVER", "DRIVING", "LICENSE", "LICENCE", "IDENTITY", "IDENTIFICATION", "GUVOHNOMA") {
            fields.type = .id
        } else if let number = paymentNumber(in: rows) {
            fields.type = .creditDebit
            fields.number = number
        } else if mentions("GIFT") {
            fields.type = .giftCard
        } else if barcode != nil || mentions("REWARD", "LOYALTY", "BONUS") {
            fields.type = .loyalty
        } else if mentions("MEMBER") {
            fields.type = .membership
        }

        if fields.type == .passport || fields.type == .id {
            fields.number = firstMatch(#"\b[A-Z]{1,2}\s?\d{6,9}\b"#, in: text)?.filter { !$0.isWhitespace }
            let dates = fullDates(in: text)
            if let last = dates.last, last.date > today { fields.expiry = last.text }
            if fields.type == .id, let first = dates.first, first.date < today { fields.birthDate = first.text }
        } else {
            fields.number = fields.number ?? longestNumber(in: rows)
            fields.expiry = monthAndYear(in: text)
        }
        return fields
    }

    /// A 13–19 digit number that passes the payment card checksum, even when it is split over several lines.
    private static func paymentNumber(in lines: [String]) -> String? {
        let numbers = lines.map(digitsCorrectingLookalikes)
        for start in numbers.indices {
            var joined = ""
            for part in numbers[start...].prefix(5) {
                guard !part.isEmpty else { break }
                joined += part
                if (13...19).contains(joined.count), passesLuhn(joined) { return joined }
            }
        }
        return nil
    }

    /// The digits of a line that is a number, or "" for any other line. Embossed digits are often read as letters.
    private static func digitsCorrectingLookalikes(_ line: String) -> String {
        let lookalikes: [Character: Character] = ["O": "0", "o": "0", "D": "0", "I": "1", "l": "1", "S": "5", "B": "8"]
        let characters = line.filter { !$0.isWhitespace && $0 != "-" }
        let digitCount = characters.filter(\.isASCIIDigit).count
        guard digitCount >= 3, digitCount * 4 >= characters.count * 3 else { return "" }
        let corrected = characters.map { lookalikes[$0] ?? $0 }
        return corrected.allSatisfy(\.isASCIIDigit) ? String(corrected) : ""
    }

    private static func longestNumber(in lines: [String]) -> String? {
        lines.map(digitsCorrectingLookalikes).filter { (8...19).contains($0.count) }.max { $0.count < $1.count }
    }

    /// The latest MM/YY on the card, since some also print the date they became valid.
    private static func monthAndYear(in text: String) -> String? {
        matches(#"(?<![\d/.\-])(0[1-9]|1[0-2])\s*[/\-]\s*(20\d{2}|\d{2})(?![\d/.\-])"#, in: text)
            .map { $0.filter(\.isASCIIDigit) }
            .map { (month: String($0.prefix(2)), year: String($0.suffix(2))) }
            .max { ($0.year, $0.month) < ($1.year, $1.month) }
            .map { "\($0.month)/\($0.year)" }
    }

    /// Day-month-year dates, earliest first.
    private static func fullDates(in text: String) -> [(text: String, date: Date)] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "dd/MM/yyyy"
        formatter.isLenient = false
        return matches(#"(?<!\d)\d{2}[./\- ]\d{2}[./\- ]\d{4}(?!\d)"#, in: text)
            .map { $0.replacingOccurrences(of: #"[.\- ]"#, with: "/", options: .regularExpression) }
            .compactMap { text in formatter.date(from: text).map { (text, $0) } }
            .sorted { $0.date < $1.date }
    }

    /// The last line that looks like a person's name: two or more capitalised words that aren't card wording.
    private static func holderName(in lines: [String]) -> String? {
        let cardWords: Set<String> = [
            "VISA", "MASTERCARD", "AMERICAN", "EXPRESS", "DISCOVER", "MAESTRO", "UNIONPAY", "HUMO", "UZCARD",
            "VALID", "THRU", "FROM", "GOOD", "EXPIRES", "EXPIRY", "END", "MONTH", "YEAR", "UNTIL",
            "DEBIT", "CREDIT", "CARD", "BANK", "PLATINUM", "GOLD", "SIGNATURE", "INFINITE", "BUSINESS", "WORLD", "ELITE",
            "MEMBER", "SINCE", "REWARDS", "CLUB", "GIFT", "LOYALTY", "DRIVER", "DRIVING", "LICENSE", "LICENCE",
            "IDENTITY", "PASSPORT", "REPUBLIC", "STATES", "UNITED", "KINGDOM", "NATIONAL", "DATE", "BIRTH", "NAME", "OF", "THE"
        ]
        return lines.reversed().map { $0.trimmingCharacters(in: .whitespaces) }.first { line in
            guard line.range(of: #"^[A-Z][A-Z'.\-]*( [A-Z][A-Z'.\-]*){1,3}$"#, options: .regularExpression) != nil else {
                return false
            }
            let words = line.split(separator: " ").map(String.init)
            return words.contains { $0.count > 2 } && cardWords.isDisjoint(with: words)
        }
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        matches(pattern, in: text).first
    }

    /// The checksum every payment card number satisfies.
    static func passesLuhn(_ number: String) -> Bool {
        let digits = number.compactMap(\.wholeNumberValue)
        guard digits.count >= 13 else { return false }
        let sum = digits.reversed().enumerated().reduce(0) { sum, item in
            let value = item.offset % 2 == 1 ? item.element * 2 : item.element
            return sum + (value > 9 ? value - 9 : value)
        }
        return sum % 10 == 0
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
