import Foundation
import Observation
import OSLog
import StoreKit

/// Owns everything that decides whether Burrow is open.
///
/// Two plans are for sale, both unlocking the same thing:
///
/// - **Annual** (`com.pvd.burrow.yearly`): an auto-renewable subscription
///   whose free trial is an introductory offer that Apple manages, so only an
///   account that has not had it before is offered it.
/// - **Lifetime** (`com.pvd.burrow.pro`): a non-consumable bought once. It is
///   the product sold as "Burrow Full" up to version 1.1, so every parent who
///   bought it then keeps everything without anything being migrated.
///
/// The free 14-day trial item of version 1.1 (`com.pvd.burrow.trial`) is no
/// longer offered, but it is still read, so a trial that is running when the
/// parent updates runs out on the day it always would have.
///
/// Everything is derived from StoreKit 2's verified current entitlements,
/// which the system keeps on the device, so it works offline, restores on a
/// new device signed in to the same Apple Account, and includes purchases
/// shared through Family Sharing. Nothing is stored by the app itself.
@Observable
@MainActor
final class StoreManager {
    enum Plan: String, CaseIterable, Identifiable, Sendable {
        case yearly
        case lifetime

        var id: String { rawValue }

        var productID: String {
            switch self {
            case .yearly: return StoreManager.yearlyProductID
            case .lifetime: return StoreManager.lifetimeProductID
            }
        }
    }

    nonisolated static let yearlyProductID = "com.pvd.burrow.yearly"
    nonisolated static let lifetimeProductID = "com.pvd.burrow.pro"
    /// Only read, never sold: see the type's documentation.
    nonisolated static let legacyTrialProductID = "com.pvd.burrow.trial"

    private(set) var yearlyProduct: Product?
    private(set) var lifetimeProduct: Product?
    private(set) var entitlement: Entitlement = .none
    /// Whether this Apple Account can still get the annual plan's free trial.
    /// Apple decides: one per account per subscription group.
    private(set) var isEligibleForFreeTrial = false
    private(set) var isLoadingProducts = false
    private(set) var isPurchasing = false
    private(set) var lastErrorMessage: String?
    /// Ask to Buy, or a bank that needs another step: the purchase arrives
    /// later through `Transaction.updates`.
    private(set) var hasPendingPurchase = false

    /// The one question every limit asks. The screenshots show the whole app,
    /// as a parent who unlocked it sees it.
    var hasFullAccess: Bool { entitlement.unlocksEverything || ScreenshotMode.isActive }

    var hasLoadedProducts: Bool { yearlyProduct != nil && lifetimeProduct != nil }

    func product(for plan: Plan) -> Product? {
        switch plan {
        case .yearly: return yearlyProduct
        case .lifetime: return lifetimeProduct
        }
    }

    /// Days of free trial a new subscriber gets, from App Store Connect.
    /// `nil` when the account is not eligible or there is no free offer.
    var freeTrialDays: Int? {
        if ScreenshotMode.isActive { return Trial.lengthInDays }
        guard isEligibleForFreeTrial,
              let offer = yearlyProduct?.subscription?.introductoryOffer,
              offer.paymentMode == .freeTrial else { return nil }
        return IntroOfferLength.days(value: offer.period.value, unit: offer.period.unit.introUnit)
    }

    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private var legacyTrialStartedAt: Date?
    @ObservationIgnored private let logger = Logger(subsystem: "com.pvd.burrow", category: "Store")

    init() {
        updatesTask = Task { [weak self] in
            // Renewals, refunds, Family Sharing changes, Ask to Buy approvals
            // and purchases made on another device all arrive here.
            for await update in Transaction.updates {
                guard let self else { return }
                await self.handle(verificationResult: update)
            }
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    /// Loads the products and the current entitlement. Safe to call more than
    /// once; it simply refreshes.
    func refresh() async {
        await loadProducts()
        await refreshEntitlement()
    }

    func loadProducts() async {
        guard !isLoadingProducts else { return }
        isLoadingProducts = true
        defer { isLoadingProducts = false }

        do {
            let products = try await Product.products(for: Plan.allCases.map(\.productID))
            yearlyProduct = products.first { $0.id == Self.yearlyProductID }
            lifetimeProduct = products.first { $0.id == Self.lifetimeProductID }
            if let subscription = yearlyProduct?.subscription {
                isEligibleForFreeTrial = await subscription.isEligibleForIntroOffer
            }
            if hasLoadedProducts, lastErrorMessage == Self.storeUnreachableMessage {
                lastErrorMessage = nil
            } else if !hasLoadedProducts {
                lastErrorMessage = Self.storeUnreachableMessage
            }
        } catch {
            logger.error("Loading the products failed: \(error.localizedDescription, privacy: .public)")
            lastErrorMessage = Self.storeUnreachableMessage
        }
    }

    /// Re-reads what this account owns. Called at launch, whenever the app
    /// comes forward (a subscription ends on the wall clock, and so does the
    /// old trial), and after every transaction.
    func refreshEntitlement(now: Date = .now) async {
        var hasLifetime = false
        var subscription: Entitlement.Subscription?
        var trialStartedAt: Date?

        for await result in Transaction.currentEntitlements {
            // Unverified transactions never unlock anything.
            guard case .verified(let transaction) = result,
                  transaction.revocationDate == nil else { continue }
            switch transaction.productID {
            case Self.lifetimeProductID:
                hasLifetime = true
            case Self.yearlyProductID:
                subscription = Entitlement.Subscription(
                    expirationDate: transaction.expirationDate,
                    isInFreeTrial: Self.isFreeTrial(transaction)
                )
            case Self.legacyTrialProductID:
                trialStartedAt = transaction.originalPurchaseDate
            default:
                break
            }
        }

        if subscription != nil, let renewal = await renewalState() {
            subscription?.willAutoRenew = renewal.willAutoRenew
            subscription?.isInBillingGracePeriod = renewal.isInGracePeriod
        }

        legacyTrialStartedAt = trialStartedAt
        entitlement = Entitlement.resolve(
            hasLifetime: hasLifetime,
            subscription: subscription,
            legacyTrialStartedAt: trialStartedAt,
            now: now
        )
        if entitlement.unlocksEverything { hasPendingPurchase = false }
    }

    /// Re-reads only the clock, without asking StoreKit. Enough for the old
    /// trial running out while the app is open.
    func refreshClock(now: Date = .now) {
        guard case .legacyTrial = entitlement else { return }
        entitlement = Entitlement.resolve(
            hasLifetime: false,
            subscription: nil,
            legacyTrialStartedAt: legacyTrialStartedAt,
            now: now
        )
    }

    /// Starts the App Store purchase of a plan. Returns `true` when everything
    /// is open afterwards.
    @discardableResult
    func purchase(_ plan: Plan) async -> Bool {
        if product(for: plan) == nil { await loadProducts() }
        guard let product = product(for: plan) else { return false }
        guard await purchase(product) else { return false }
        return entitlement.unlocksEverything
    }

    /// Runs one App Store purchase. Returns `true` when it went through and the
    /// entitlements have been re-read.
    private func purchase(_ product: Product) async -> Bool {
        guard !isPurchasing else { return false }
        isPurchasing = true
        lastErrorMessage = nil
        defer { isPurchasing = false }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                await handle(verificationResult: verification)
                if case .verified = verification { return true }
                return false
            case .userCancelled:
                return false
            case .pending:
                hasPendingPurchase = true
                lastErrorMessage = String(
                    localized: "The purchase is waiting for approval.",
                    comment: "Ask to Buy / SCA pending purchase"
                )
                return false
            @unknown default:
                return false
            }
        } catch {
            logger.error("Purchase failed: \(error.localizedDescription, privacy: .public)")
            lastErrorMessage = String(
                localized: "The purchase could not be completed. Please try again.",
                comment: "Generic purchase failure"
            )
            return false
        }
    }

    /// Restores purchases on a new device, or after signing in again.
    func restorePurchases() async {
        lastErrorMessage = nil
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            // The parent dismissed the sign-in sheet; nothing went wrong.
        } catch {
            logger.error("Restore failed: \(error.localizedDescription, privacy: .public)")
            lastErrorMessage = String(
                localized: "Restoring did not work. Please check your internet connection.",
                comment: "Restore purchases failure"
            )
        }
        await refreshEntitlement()
        if !hasLoadedProducts { await loadProducts() }
    }

    private func handle(verificationResult: VerificationResult<Transaction>) async {
        switch verificationResult {
        case .verified(let transaction):
            // Refunds and revocations come through here too; re-reading the
            // entitlements is what takes access away again.
            await transaction.finish()
            await refreshEntitlement()
        case .unverified(let transaction, let error):
            logger.error("Unverified transaction: \(error.localizedDescription, privacy: .public)")
            // Finished so it is not delivered again, but never counted.
            await transaction.finish()
            lastErrorMessage = String(
                localized: "This purchase could not be verified.",
                comment: "StoreKit verification failure"
            )
        }
    }

    // MARK: - Subscription details

    private static func isFreeTrial(_ transaction: Transaction) -> Bool {
        if #available(iOS 17.2, *) {
            return transaction.offer?.type == .introductory
        }
        return transaction.offerType == .introductory
    }

    /// Whether the annual plan renews, and whether it is in a billing grace
    /// period. Only for what the screen says; access itself comes from the
    /// current entitlements. `nil` offline, which keeps the defaults.
    private func renewalState() async -> (willAutoRenew: Bool, isInGracePeriod: Bool)? {
        guard let subscription = yearlyProduct?.subscription,
              let statuses = try? await subscription.status else { return nil }

        // With Family Sharing there can be more than one status in the group;
        // the one that is open right now is the one that matters.
        let open = statuses.filter { $0.state == .subscribed || $0.state == .inGracePeriod }
        guard let status = open.first(where: { $0.state == .inGracePeriod }) ?? open.first,
              case .verified(let renewal) = status.renewalInfo else { return nil }
        return (renewal.willAutoRenew, status.state == .inGracePeriod)
    }

    private static var storeUnreachableMessage: String {
        String(
            localized: "The store is not reachable right now. Please try again later.",
            comment: "Shown when StoreKit product loading fails"
        )
    }
}

private extension Product.SubscriptionPeriod.Unit {
    var introUnit: IntroOfferLength.Unit {
        switch self {
        case .day: return .day
        case .week: return .week
        case .month: return .month
        case .year: return .year
        @unknown default: return .day
        }
    }
}
