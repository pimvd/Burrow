import Foundation
import Testing
@testable import Burrow

@Suite("Entitlement")
struct EntitlementTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var nextYear: Date { now.addingTimeInterval(365 * 86_400) }

    @Test("Nothing bought is the free version")
    func nothing() {
        let entitlement = Entitlement.resolve(hasLifetime: false, subscription: nil, legacyTrialStartedAt: nil, now: now)
        #expect(entitlement == .none)
        #expect(!entitlement.unlocksEverything)
    }

    @Test("Lifetime access opens everything")
    func lifetime() {
        let entitlement = Entitlement.resolve(hasLifetime: true, subscription: nil, legacyTrialStartedAt: nil, now: now)
        #expect(entitlement == .lifetime)
        #expect(entitlement.unlocksEverything)
    }

    @Test("An active annual plan opens everything, free trial included")
    func subscription() {
        let plan = Entitlement.Subscription(expirationDate: nextYear, isInFreeTrial: true)
        let entitlement = Entitlement.resolve(hasLifetime: false, subscription: plan, legacyTrialStartedAt: nil, now: now)
        #expect(entitlement == .subscription(plan))
        #expect(entitlement.unlocksEverything)
        #expect(entitlement.subscription?.isInFreeTrial == true)
    }

    @Test("A plan in its billing grace period still opens everything")
    func gracePeriod() {
        let plan = Entitlement.Subscription(expirationDate: now.addingTimeInterval(-86_400), isInBillingGracePeriod: true)
        let entitlement = Entitlement.resolve(hasLifetime: false, subscription: plan, legacyTrialStartedAt: nil, now: now)
        #expect(entitlement.unlocksEverything)
    }

    @Test("Lifetime wins over a subscription, so a lifetime owner is never sold a plan")
    func lifetimeBeatsSubscription() {
        let plan = Entitlement.Subscription(expirationDate: nextYear)
        let entitlement = Entitlement.resolve(hasLifetime: true, subscription: plan, legacyTrialStartedAt: now, now: now)
        #expect(entitlement == .lifetime)
        #expect(entitlement.subscription == nil)
    }

    @Test("A subscription wins over the old trial")
    func subscriptionBeatsLegacyTrial() {
        let plan = Entitlement.Subscription(expirationDate: nextYear)
        let entitlement = Entitlement.resolve(hasLifetime: false, subscription: plan, legacyTrialStartedAt: now, now: now)
        #expect(entitlement == .subscription(plan))
    }

    @Test("A trial from version 1.1 keeps running until its own last day")
    func legacyTrialRuns() {
        let started = now.addingTimeInterval(-10 * 86_400)
        let entitlement = Entitlement.resolve(hasLifetime: false, subscription: nil, legacyTrialStartedAt: started, now: now)
        #expect(entitlement == .legacyTrial(daysRemaining: 4))
        #expect(entitlement.unlocksEverything)
    }

    @Test("A trial from version 1.1 that has run out leaves the free version")
    func legacyTrialEnded() {
        let started = now.addingTimeInterval(-15 * 86_400)
        let entitlement = Entitlement.resolve(hasLifetime: false, subscription: nil, legacyTrialStartedAt: started, now: now)
        #expect(entitlement == .none)
    }

    @Test("Free trial lengths in App Store Connect units", arguments: [
        (1, IntroOfferLength.Unit.day, 1),
        (14, .day, 14),
        (2, .week, 14),
        (1, .month, 30),
    ])
    func introOfferDays(value: Int, unit: IntroOfferLength.Unit, days: Int) {
        #expect(IntroOfferLength.days(value: value, unit: unit) == days)
    }
}

@Suite("Review prompt")
struct ReviewPromptTests {
    private let firstUse = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Not before Burrow has been used for a week")
    func notTooEarly() {
        let sixDays = firstUse.addingTimeInterval(6 * 86_400)
        #expect(!ReviewPrompt.shouldAsk(firstUsedAt: firstUse, lastAskedVersion: nil, currentVersion: "1.2", now: sixDays))
    }

    @Test("After a week it asks")
    func afterAWeek() {
        let sevenDays = firstUse.addingTimeInterval(7 * 86_400)
        #expect(ReviewPrompt.shouldAsk(firstUsedAt: firstUse, lastAskedVersion: nil, currentVersion: "1.2", now: sevenDays))
    }

    @Test("Once per version")
    func oncePerVersion() {
        let later = firstUse.addingTimeInterval(30 * 86_400)
        #expect(!ReviewPrompt.shouldAsk(firstUsedAt: firstUse, lastAskedVersion: "1.2", currentVersion: "1.2", now: later))
        #expect(ReviewPrompt.shouldAsk(firstUsedAt: firstUse, lastAskedVersion: "1.2", currentVersion: "1.3", now: later))
    }

    @Test("Without a first use there is nothing to count from")
    func noFirstUse() {
        #expect(!ReviewPrompt.shouldAsk(firstUsedAt: nil, lastAskedVersion: nil, currentVersion: "1.2", now: firstUse))
    }

    @Test("The store keeps the first use and the version asked")
    func store() throws {
        let suite = "ReviewPromptTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let reviews = ReviewPromptStore(defaults: defaults, currentVersion: "1.2")
        reviews.recordUse(now: firstUse)
        reviews.recordUse(now: firstUse.addingTimeInterval(5 * 86_400))
        #expect(reviews.shouldAsk(now: firstUse.addingTimeInterval(7 * 86_400)))

        reviews.recordAsked()
        #expect(!reviews.shouldAsk(now: firstUse.addingTimeInterval(8 * 86_400)))
    }
}
