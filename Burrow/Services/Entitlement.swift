import Foundation

/// What opens the whole of Burrow right now, if anything.
///
/// Every limit in the app only asks ``unlocksEverything``. The cases exist for
/// the screens that explain to a parent *why* everything is open, and for the
/// one rule that decides between them when more than one applies: lifetime
/// access beats a subscription, which beats the old free trial.
///
/// Like `Trial`, this has no storage and no clock of its own, so the rules can
/// be tested without StoreKit. `StoreManager` gathers the facts from the App
/// Store's current entitlements and hands them to ``resolve(hasLifetime:subscription:legacyTrialStartedAt:now:)``.
enum Entitlement: Equatable, Sendable {
    /// The free version.
    case none
    /// The free 14-day trial item sold up to version 1.1, which runs out on
    /// its own. No new ones are handed out; the annual plan's free trial
    /// replaced it.
    case legacyTrial(daysRemaining: Int)
    /// The annual subscription, including the free trial at its start and a
    /// billing grace period at its end.
    case subscription(Subscription)
    /// Bought once, kept for good. Also what every parent who paid for "Burrow
    /// Full" before version 1.2 has, because it is the same product.
    case lifetime

    struct Subscription: Equatable, Sendable {
        /// When the current period ends. `nil` only when the App Store did not
        /// say, which a verified transaction for a subscription never does.
        var expirationDate: Date?
        /// Still inside the free trial at the start.
        var isInFreeTrial: Bool
        /// `false` once the parent turned off renewal; the plan then runs to
        /// ``expirationDate`` and stops. Assumed `true` when unknown, e.g.
        /// offline, because that is what a subscription does unless told
        /// otherwise.
        var willAutoRenew: Bool
        /// The last renewal could not be charged and Apple keeps the plan open
        /// while it tries again. The parent should check their payment method.
        var isInBillingGracePeriod: Bool

        init(
            expirationDate: Date?,
            isInFreeTrial: Bool = false,
            willAutoRenew: Bool = true,
            isInBillingGracePeriod: Bool = false
        ) {
            self.expirationDate = expirationDate
            self.isInFreeTrial = isInFreeTrial
            self.willAutoRenew = willAutoRenew
            self.isInBillingGracePeriod = isInBillingGracePeriod
        }
    }

    /// The one question the limits ask.
    var unlocksEverything: Bool { self != .none }

    var isLifetime: Bool { self == .lifetime }

    var subscription: Subscription? {
        if case .subscription(let subscription) = self { return subscription }
        return nil
    }

    /// Decides what is open from what the App Store reported.
    ///
    /// - Parameters:
    ///   - hasLifetime: a verified, unrevoked lifetime transaction exists,
    ///     bought by this account or shared through Family Sharing.
    ///   - subscription: the active annual plan, if the App Store's current
    ///     entitlements hold one. Those already leave out expired, refunded
    ///     and billing-retry subscriptions, and keep one in its grace period.
    ///   - legacyTrialStartedAt: purchase date of the free trial item from
    ///     version 1.1 and earlier, if this account ever took it.
    static func resolve(
        hasLifetime: Bool,
        subscription: Subscription?,
        legacyTrialStartedAt: Date?,
        now: Date
    ) -> Entitlement {
        if hasLifetime { return .lifetime }
        if let subscription { return .subscription(subscription) }
        let trial = Trial.state(startedAt: legacyTrialStartedAt, now: now)
        if trial.isActive { return .legacyTrial(daysRemaining: trial.daysRemaining) }
        return .none
    }
}

/// The length of a free introductory offer in days, for "Start 14-day free
/// trial". App Store Connect offers trial lengths in days, weeks and months.
enum IntroOfferLength {
    enum Unit: Sendable {
        case day, week, month, year
    }

    static func days(value: Int, unit: Unit) -> Int {
        switch unit {
        case .day: return value
        case .week: return value * 7
        case .month: return value * 30
        case .year: return value * 365
        }
    }
}
