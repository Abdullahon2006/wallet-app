import Foundation

/// Keeps the card database and its companion files encrypted while the device is locked, and out of device backups.
enum StoreProtection {
    /// Covers everything in `directory`: the database, its write-ahead log and externally stored card images.
    /// New files inherit the directory's protection level.
    static func apply(to directory: URL) throws {
        var directory = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)

        let manager = FileManager.default
        let contents = manager.enumerator(at: directory, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        for url in [directory] + contents where manager.fileExists(atPath: url.path) {
            try manager.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        }
    }
}
