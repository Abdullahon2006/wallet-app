import UIKit
import UniformTypeIdentifiers

enum Clipboard {
    /// Copies `text`. Private text stays off the user's other devices and is cleared after two minutes.
    @MainActor
    static func copy(_ text: String, isPrivate: Bool) {
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: text]],
            options: isPrivate ? [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)] : [:]
        )
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
