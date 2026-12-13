import Foundation

/// Slows down passcode guessing: after five wrong attempts, each further one adds a longer wait.
/// The count is stored, so relaunching the app doesn't reset it.
struct PasscodeThrottle {
    private static let freeAttempts = 4
    private static let delays: [TimeInterval] = [30, 60, 300, 900]
    private static let countKey = "passcodeFailureCount"
    private static let lockedUntilKey = "passcodeLockedUntil"

    var defaults: UserDefaults = .standard
    var now: () -> Date = Date.init

    /// When the next attempt is allowed, or `nil` if it is allowed now.
    var lockedUntil: Date? {
        guard let date = defaults.object(forKey: Self.lockedUntilKey) as? Date, date > now() else { return nil }
        return date
    }

    func recordFailure() {
        let count = defaults.integer(forKey: Self.countKey) + 1
        defaults.set(count, forKey: Self.countKey)
        if count > Self.freeAttempts {
            let delay = Self.delays[min(count - Self.freeAttempts, Self.delays.count) - 1]
            defaults.set(now().addingTimeInterval(delay), forKey: Self.lockedUntilKey)
        }
    }

    func recordSuccess() {
        defaults.removeObject(forKey: Self.countKey)
        defaults.removeObject(forKey: Self.lockedUntilKey)
    }
}
