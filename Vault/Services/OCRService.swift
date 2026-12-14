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
            var lines = recognizeText(in: photo)
            if let turn = turnToUpright(lines), let upright = CardPhoto.rotated(photo, turn) {
                photo = upright
                lines = readsText ? recognizeText(in: upright) : []
            }

            guard let data = CardPhoto.encoded(photo) else { return nil }
            // The uncropped photo can hold a barcode printed outside the detected edges
            var fields = fields(from: readsText ? rows(of: lines) : [], barcode: detectBarcode(in: photo) ?? detectBarcode(in: image))
            // A barcode on the back says nothing about the kind of card
            if !readsText { fields.type = nil }
            return Result(photo: data, uncropped: cropped == nil ? nil : CardPhoto.encoded(image), fields: fields)
        }.value
    }

    // MARK: - Vision

    /// A piece of text and where it is, measured from the bottom left corner of the photo.
    struct Fragment {
        var text: String
        var box: CGRect
        /// From the start of the text to its end: points right for upright text, up or down on a sideways photo.
        var direction = CGVector(dx: 1, dy: 0)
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
        let width = CGFloat(image.width), height = CGFloat(image.height)
        return (request.results ?? []).compactMap { found in
            found.topCandidates(1).first.map {
                Fragment(text: $0.string, box: found.boundingBox, direction: CGVector(
                    dx: (found.topRight.x - found.topLeft.x) * width, dy: (found.topRight.y - found.topLeft.y) * height
                ))
            }
        }
    }

    /// How to turn a photo so that its text runs left to right, or `nil` to leave it.
    /// Only when the text clearly agrees: some upright cards have a vertical logo or serial number.
    static func turnToUpright(_ fragments: [Fragment]) -> CGImagePropertyOrientation? {
        let total = fragments.reduce(0) { $0 + abs($1.direction.dx) + abs($1.direction.dy) }
        let dx = fragments.reduce(0) { $0 + $1.direction.dx } / max(total, 1)
        let dy = fragments.reduce(0) { $0 + $1.direction.dy } / max(total, 1)
        guard fragments.count > 1 else { return nil }
        if dy > 0.7 { return .right }
        if dy < -0.7 { return .left }
        return dx < -0.7 ? .down : nil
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
    ///   - rows: The text on the card, top to bottom.
    ///   - monthFirst: How to read a date like 03/04/2031 when nothing else on the card settles it.
    static func fields(
        from rows: [String], barcode: (data: String, format: BarcodeFormat)? = nil, today: Date = Date(),
        monthFirst: Bool = Locale.current.region?.identifier == "US"
    ) -> ScannedFields {
        var fields = ScannedFields()
        fields.barcodeData = barcode?.data
        fields.barcodeFormat = barcode?.format

        let text = rows.joined(separator: "\n").uppercased()
        func mentions(_ words: String...) -> Bool { words.contains { text.contains($0) } }

        if mentions("PASSPORT", "PASPORT") {
            fields.type = .passport
        } else if mentions("DRIVER", "DRIVING", "LICENSE", "LICENCE", "IDENTITY", "IDENTIFICATION", "GUVOHNOMA") {
            fields.type = .id
        } else if let found = paymentNumber(in: rows) {
            fields.type = .creditDebit
            fields.number = found.number
            // The bank's name is above the number, the holder's below it
            fields.holder = holderName(in: Array(rows[(found.lastRow + 1)...]))
        } else if mentions("GIFT") {
            fields.type = .giftCard
        } else if barcode != nil || mentions("REWARD", "LOYALTY", "BONUS") {
            fields.type = .loyalty
        } else if mentions("MEMBER") {
            fields.type = .membership
        }

        if fields.type == .passport || fields.type == .id {
            fields.number = firstMatch(#"\b[A-Z]{1,2}\s?\d{6,9}\b"#, in: text)?.filter { !$0.isWhitespace }
            fields.holder = holderName(in: rows)
            let dates = fullDates(in: text, monthFirst: monthFirst)
            if let last = dates.last, last.date > today { fields.expiry = last.text }
            if fields.type == .id, let first = dates.first, first.date < today { fields.birthDate = first.text }
        } else {
            if fields.number == nil, let found = longestNumber(in: rows) {
                fields.number = found.number
                // Possibly a payment card with a misread digit, so the bank's name above is no holder either
                if fields.type == nil { fields.holder = holderName(in: Array(rows[(found.row + 1)...])) }
            }
            if let type = fields.type, type != .creditDebit {
                // The first row is usually the shop's or club's name
                fields.holder = holderName(in: Array(rows.dropFirst()))
            }
            fields.expiry = monthAndYear(in: text)
        }
        return fields
    }

    /// A 13–19 digit number that passes the payment card checksum, even when it is split over several rows.
    private static func paymentNumber(in rows: [String]) -> (number: String, lastRow: Int)? {
        let found = rows.map(digitRuns)
        for (row, runs) in found.enumerated() {
            if let number = runs.first(where: { (13...19).contains($0.count) && passesLuhn($0) }) { return (number, row) }
        }

        // Otherwise it may be split over rows that hold nothing but digits
        var candidates: [(number: String, lastRow: Int)] = []
        // The shortest piece of a split number has three digits, which rules out a year or a stray digit above it
        for start in found.indices where found[start].first.map({ $0.count >= 3 }) == true {
            var joined = ""
            for row in start..<min(start + 5, found.count) {
                let length = rows[row].filter { !$0.isWhitespace && $0 != "-" }.count
                guard found[row].count == 1, found[row][0].count == length else { break }
                joined += found[row][0]
                if (13...19).contains(joined.count), passesLuhn(joined) { candidates.append((joined, row)) }
            }
        }
        // Another number beside it can pass the checksum by chance, so prefer the usual length
        return candidates.first { $0.number.count == 16 } ?? candidates.first
    }

    /// The numbers in a row, with the spaces and dashes inside them removed: "4532 0151 DEBIT 12" gives 45320151 and 12.
    private static func digitRuns(in row: String) -> [String] {
        // Embossed digits are often read as letters
        let lookalikes: [Character: Character] = ["O": "0", "o": "0", "D": "0", "I": "1", "l": "1", "S": "5", "B": "8"]
        var runs = [""]
        for word in row.split(whereSeparator: { $0.isWhitespace || $0 == "-" }) {
            let corrected = word.map { lookalikes[$0] ?? $0 }
            if word.filter(\.isASCIIDigit).count * 2 >= word.count, corrected.allSatisfy(\.isASCIIDigit) {
                runs[runs.count - 1] += String(corrected)
            } else {
                runs.append("")
            }
        }
        return runs.filter { !$0.isEmpty }
    }

    private static func longestNumber(in rows: [String]) -> (number: String, row: Int)? {
        rows.enumerated().flatMap { row, text in digitRuns(in: text).map { (number: $0, row: row) } }
            .filter { (8...19).contains($0.number.count) }
            .max { $0.number.count < $1.number.count }
    }

    /// The latest MM/YY on the card, since some also print the date they became valid.
    private static func monthAndYear(in text: String) -> String? {
        matches(#"(?<![\d/.\-])(0[1-9]|1[0-2])\s*[/\-]\s*(20\d{2}|\d{2})(?![\d/.\-])"#, in: text)
            .map { $0.filter(\.isASCIIDigit) }
            .map { (month: String($0.prefix(2)), year: String($0.suffix(2))) }
            .max { ($0.year, $0.month) < ($1.year, $1.month) }
            .map { "\($0.month)/\($0.year)" }
    }

    /// Full dates, earliest first, written day first as the form expects.
    private static func fullDates(in text: String, monthFirst: Bool) -> [(text: String, date: Date)] {
        let numeric = captures(#"(?<!\d)(\d{2})[./\- ](\d{2})[./\- ](\d{4})(?!\d)"#, in: text)
        // One date that only works one way round settles it for the whole card
        let hasMonthFirst = numeric.contains { Int($0[1]) ?? 0 > 12 }
        let hasDayFirst = numeric.contains { Int($0[0]) ?? 0 > 12 }
        let isMonthFirst = hasMonthFirst != hasDayFirst ? hasMonthFirst : monthFirst

        let months = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
        let named = captures(#"(?<!\d)(\d{2}) ?([A-Z]{3})[A-Z]*(?: ?/ ?[A-Z]+)? ?(\d{4})(?!\d)"#, in: text).compactMap { parts in
            months.firstIndex(of: parts[1]).map { [parts[0], String(format: "%02d", $0 + 1), parts[2]] }
        }
        let iso = captures(#"(?<!\d)(\d{4})-(\d{2})-(\d{2})(?!\d)"#, in: text).map { [$0[2], $0[1], $0[0]] }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "dd/MM/yyyy"
        formatter.isLenient = false
        return (numeric.map { isMonthFirst ? [$0[1], $0[0], $0[2]] : $0 } + named + iso)
            .map { $0.joined(separator: "/") }
            .compactMap { text in formatter.date(from: text).map { (text, $0) } }
            .sorted { $0.date < $1.date }
    }

    /// The last row that looks like a person's name: two to four capitalised words, besides any card wording.
    private static func holderName(in rows: [String]) -> String? {
        let cardWords: Set<String> = [
            "VISA", "MASTERCARD", "AMERICAN", "EXPRESS", "DISCOVER", "MAESTRO", "UNIONPAY", "HUMO", "UZCARD",
            "VALID", "THRU", "FROM", "GOOD", "EXP", "EXPIRES", "EXPIRY", "END", "MONTH", "YEAR", "UNTIL",
            "DEBIT", "CREDIT", "CARD", "BANK", "PLATINUM", "GOLD", "SIGNATURE", "INFINITE", "BUSINESS", "WORLD", "ELITE",
            "MEMBER", "SINCE", "REWARDS", "CLUB", "GIFT", "LOYALTY", "DRIVER", "DRIVING", "LICENSE", "LICENCE",
            "IDENTITY", "PASSPORT", "REPUBLIC", "STATES", "UNITED", "KINGDOM", "NATIONAL", "DATE", "BIRTH", "NAME", "NAMES",
            "SURNAME", "GIVEN", "AUTHORIZED", "CUSTOMER", "SERVICE", "ELECTRONIC", "USE", "ONLY", "OF", "THE"
        ]
        for row in rows.reversed() {
            let words = row.split(separator: " ").map(String.init)
                .filter { !$0.contains(where: \.isNumber) && !cardWords.contains($0.uppercased()) }
            let areNames = words.allSatisfy { $0.range(of: #"^\p{Lu}[\p{L}'’.\-]*$"#, options: .regularExpression) != nil }
            if areNames, (2...4).contains(words.count), words.contains(where: { $0.count > 2 }) {
                return words.joined(separator: " ")
            }
        }
        return nil
    }

    /// The text of each group, for every match.
    private static func captures(_ pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (1..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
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
