import Foundation

/// Decides when to ask for an App Store rating: after two weeks and 20 panel openings, once per
/// app version. The system shows the prompt itself, and may choose not to.
/// Counted only on this Mac, in real time (not the store's simulated clock).
enum ReviewPrompt {
    private static let minimumAge: TimeInterval = 14 * 24 * 60 * 60
    private static let minimumOpens = 20

    private enum Key {
        static let firstOpen = "reviewFirstOpen"
        static let openCount = "reviewOpenCount"
        static let askedVersion = "reviewAskedVersion"
    }

    private static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    static func recordOpen() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Key.firstOpen) == nil {
            defaults.set(Date(), forKey: Key.firstOpen)
        }
        defaults.set(defaults.integer(forKey: Key.openCount) + 1, forKey: Key.openCount)
    }

    static var isDue: Bool {
        let defaults = UserDefaults.standard
        guard let firstOpen = defaults.object(forKey: Key.firstOpen) as? Date else { return false }
        return Date().timeIntervalSince(firstOpen) >= minimumAge
            && defaults.integer(forKey: Key.openCount) >= minimumOpens
            && defaults.string(forKey: Key.askedVersion) != currentVersion
    }

    static func markAsked() {
        UserDefaults.standard.set(currentVersion, forKey: Key.askedVersion)
    }
}
