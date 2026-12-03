import Foundation

/// When Burrow asks a parent for an App Store rating: in the parent area,
/// once Burrow has been in use for a week, and at most once per version.
///
/// The parent area sits behind the parental gate, so a child never sees the
/// request. iOS has the last word on whether the request shows at all (at
/// most three times a year, and never if the parent turned it off), so this
/// only decides when asking is reasonable.
enum ReviewPrompt {
    static let waitingPeriod: TimeInterval = 7 * 24 * 60 * 60

    static func shouldAsk(firstUsedAt: Date?, lastAskedVersion: String?, currentVersion: String, now: Date) -> Bool {
        guard let firstUsedAt, lastAskedVersion != currentVersion else { return false }
        return now.timeIntervalSince(firstUsedAt) >= waitingPeriod
    }
}

/// Keeps the two dates `ReviewPrompt` needs in the app's own user defaults.
/// Nothing leaves the device.
struct ReviewPromptStore {
    private static let firstUsedKey = "reviewPrompt.firstUsedAt"
    private static let lastAskedVersionKey = "reviewPrompt.lastAskedVersion"

    var defaults: UserDefaults = .standard
    var currentVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    /// Called at every launch; only the first one is kept. A parent updating
    /// from an earlier version starts counting from that update.
    func recordUse(now: Date = .now) {
        guard defaults.object(forKey: Self.firstUsedKey) == nil else { return }
        defaults.set(now, forKey: Self.firstUsedKey)
    }

    func shouldAsk(now: Date = .now) -> Bool {
        ReviewPrompt.shouldAsk(
            firstUsedAt: defaults.object(forKey: Self.firstUsedKey) as? Date,
            lastAskedVersion: defaults.string(forKey: Self.lastAskedVersionKey),
            currentVersion: currentVersion,
            now: now
        )
    }

    func recordAsked() {
        defaults.set(currentVersion, forKey: Self.lastAskedVersionKey)
    }
}
