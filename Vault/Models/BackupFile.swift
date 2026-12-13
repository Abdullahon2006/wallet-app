import Foundation

/// A backup file chosen in the importer or opened from another app.
struct BackupFile {
    let name: String
    let data: Data

    init(contentsOf url: URL) throws {
        // Returns false for files already inside the app's sandbox, which are readable anyway.
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        data = try Data(contentsOf: url)
        name = url.lastPathComponent
    }
}
