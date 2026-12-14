import Foundation
import SwiftData
import Compression
import UniformTypeIdentifiers

/// Handles encrypted export and import of the entire vault.
///
/// Export pipeline:  SwiftData → Codable structs → JSON → compressed → AES-256-GCM encrypted → .vaultbackup file
/// Import pipeline:  .vaultbackup file → decrypt → decompress → JSON → Codable structs → SwiftData
final class BackupService: @unchecked Sendable {
    static let shared = BackupService()
    private init() {}

    /// The custom UTType for vault backup files.
    static let backupUTType = UTType(exportedAs: "com.vault.backup", conformingTo: .data)

    // MARK: - Codable transfer objects

    struct BackupPayload: Codable {
        let version: Int
        let exportedAt: Date
        let categories: [CategoryDTO]
        let cards: [CardItemDTO]
    }

    struct CategoryDTO: Codable {
        let id: UUID
        let name: String
        let colorHex: String
        let iconName: String
        let createdAt: Date
    }

    struct CardItemDTO: Codable {
        let id: UUID
        let typeRawValue: String
        let displayName: String
        let frontImageData: Data?
        let backImageData: Data?
        let cardNumber: String?
        let expiryDate: String?
        let cardholderName: String?
        /// Missing from version 1 backups.
        let secondaryField: String?
        let notes: String?
        let barcodeData: String?
        let barcodeFormatRawValue: String?
        let colorHex: String
        let iconName: String
        let categoryId: UUID?
        let createdAt: Date
        let updatedAt: Date
        /// Missing from backups made before cards could be rearranged.
        let sortIndex: Int?
    }

    // MARK: - Export

    /// Exports all data from the model context as an encrypted `.vaultbackup` file.
    /// - Parameters:
    ///   - modelContext: The SwiftData model context to read from.
    ///   - passphrase: The passphrase to encrypt the backup with.
    /// - Returns: The encrypted backup data.
    func exportBackup(modelContext: ModelContext, passphrase: String) throws -> Data {
        // Fetch all data
        let categories = try modelContext.fetch(FetchDescriptor<Category>())
        let cards = try modelContext.fetch(FetchDescriptor<CardItem>())

        // Convert to DTOs
        let categoryDTOs = categories.map { cat in
            CategoryDTO(
                id: cat.id,
                name: cat.name,
                colorHex: cat.colorHex,
                iconName: cat.iconName,
                createdAt: cat.createdAt
            )
        }

        let cardDTOs = cards.map { card in
            CardItemDTO(
                id: card.id,
                typeRawValue: card.typeRawValue,
                displayName: card.displayName,
                frontImageData: card.frontImageData,
                backImageData: card.backImageData,
                cardNumber: card.cardNumber,
                expiryDate: card.expiryDate,
                cardholderName: card.cardholderName,
                secondaryField: card.secondaryField,
                notes: card.notes,
                barcodeData: card.barcodeData,
                barcodeFormatRawValue: card.barcodeFormatRawValue,
                colorHex: card.colorHex,
                iconName: card.iconName,
                categoryId: card.category?.id,
                createdAt: card.createdAt,
                updatedAt: card.updatedAt,
                sortIndex: card.sortIndex
            )
        }

        let payload = BackupPayload(
            version: 2,
            exportedAt: Date(),
            categories: categoryDTOs,
            cards: cardDTOs
        )

        // Serialize → compress → encrypt
        let jsonData = try JSONEncoder().encode(payload)
        let compressed = try compress(jsonData)
        let encrypted = try CryptoManager.encrypt(compressed, passphrase: passphrase)

        return encrypted
    }

    // MARK: - Import

    /// Imports a `.vaultbackup` file into the given model context.
    /// - Parameters:
    ///   - data: The encrypted backup data.
    ///   - passphrase: The passphrase used during export.
    ///   - modelContext: The SwiftData model context to insert into.
    /// - Returns: A summary of what was imported.
    ///
    /// Records already in the vault are matched by ID. A card is only overwritten when the backup's copy is newer.
    @discardableResult
    func importBackup(data: Data, passphrase: String, modelContext: ModelContext) throws -> ImportSummary {
        // Decrypt → decompress → deserialize
        let decrypted = try CryptoManager.decrypt(data, passphrase: passphrase)
        let decompressed = try decompress(decrypted)
        let payload = try JSONDecoder().decode(BackupPayload.self, from: decompressed)

        // Insert categories first (cards reference them)
        var categoryMap = Dictionary(
            try modelContext.fetch(FetchDescriptor<Category>()).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var categoriesImported = 0
        for dto in payload.categories where categoryMap[dto.id] == nil {
            let category = Category(name: dto.name, colorHex: dto.colorHex, iconName: dto.iconName)
            category.id = dto.id
            category.createdAt = dto.createdAt
            modelContext.insert(category)
            categoryMap[dto.id] = category
            categoriesImported += 1
        }

        // Insert or update cards
        var existingCards = Dictionary(
            try modelContext.fetch(FetchDescriptor<CardItem>()).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var cardsImported = 0
        for dto in payload.cards {
            let card: CardItem
            if let existing = existingCards[dto.id] {
                guard dto.updatedAt > existing.updatedAt else { continue }
                card = existing
            } else {
                card = CardItem()
                card.id = dto.id
                modelContext.insert(card)
                existingCards[dto.id] = card
            }

            card.cardType = CardType(rawValue: dto.typeRawValue) ?? .custom
            card.displayName = dto.displayName
            card.frontImageData = dto.frontImageData
            card.backImageData = dto.backImageData
            card.cardNumber = dto.cardNumber
            card.expiryDate = dto.expiryDate
            card.cardholderName = dto.cardholderName
            if payload.version >= 2 {
                card.secondaryField = dto.secondaryField
            }
            card.notes = dto.notes
            card.barcodeData = dto.barcodeData
            card.barcodeFormat = dto.barcodeFormatRawValue.flatMap { BarcodeFormat(rawValue: $0) }
            card.colorHex = dto.colorHex
            card.iconName = dto.iconName
            card.category = dto.categoryId.flatMap { categoryMap[$0] }
            card.createdAt = dto.createdAt
            card.updatedAt = dto.updatedAt
            card.sortIndex = dto.sortIndex ?? card.sortIndex
            cardsImported += 1
        }

        try modelContext.save()

        return ImportSummary(
            categoriesImported: categoriesImported,
            cardsImported: cardsImported,
            cardsSkipped: payload.cards.count - cardsImported,
            exportedAt: payload.exportedAt
        )
    }

    struct ImportSummary {
        let categoriesImported: Int
        let cardsImported: Int
        let cardsSkipped: Int
        let exportedAt: Date
    }

    // MARK: - Compression (using Apple's Compression framework)

    private func compress(_ data: Data) throws -> Data {
        // Small or already-compressed data can grow slightly, so leave some headroom
        let bufferSize = data.count + 4096
        var destinationBuffer = Data(count: bufferSize)

        let compressedSize = destinationBuffer.withUnsafeMutableBytes { destPtr in
            data.withUnsafeBytes { srcPtr in
                compression_encode_buffer(
                    destPtr.baseAddress!.assumingMemoryBound(to: UInt8.self),
                    bufferSize,
                    srcPtr.baseAddress!.assumingMemoryBound(to: UInt8.self),
                    data.count,
                    nil,
                    COMPRESSION_LZFSE
                )
            }
        }

        guard compressedSize > 0 else {
            throw BackupError.compressionFailed
        }

        // Prepend original size (8 bytes) for decompression
        var originalSize = UInt64(data.count)
        let sizeData = Data(bytes: &originalSize, count: 8)
        return sizeData + destinationBuffer.prefix(compressedSize)
    }

    private func decompress(_ data: Data) throws -> Data {
        guard data.count > 8 else {
            throw BackupError.invalidBackupFile
        }

        let sizeData = data.prefix(8)
        let compressedData = data.dropFirst(8)

        let originalSize = sizeData.withUnsafeBytes { $0.load(as: UInt64.self) }
        let bufferSize = Int(originalSize)

        var destinationBuffer = Data(count: bufferSize)

        let decompressedSize = destinationBuffer.withUnsafeMutableBytes { destPtr in
            compressedData.withUnsafeBytes { srcPtr in
                compression_decode_buffer(
                    destPtr.baseAddress!.assumingMemoryBound(to: UInt8.self),
                    bufferSize,
                    srcPtr.baseAddress!.assumingMemoryBound(to: UInt8.self),
                    compressedData.count,
                    nil,
                    COMPRESSION_LZFSE
                )
            }
        }

        guard decompressedSize > 0 else {
            throw BackupError.decompressionFailed
        }

        return destinationBuffer.prefix(decompressedSize)
    }

    // MARK: - Errors

    enum BackupError: LocalizedError {
        case compressionFailed
        case decompressionFailed
        case invalidBackupFile

        var errorDescription: String? {
            switch self {
            case .compressionFailed:    return "Failed to compress backup data."
            case .decompressionFailed:  return "Failed to decompress backup data."
            case .invalidBackupFile:    return "The file is not a valid Vault backup."
            }
        }
    }
}

// MARK: - UTType extension for .vaultbackup files

extension UTType {
    static var vaultBackup: UTType {
        UTType(exportedAs: "com.vault.backup", conformingTo: .data)
    }
}
