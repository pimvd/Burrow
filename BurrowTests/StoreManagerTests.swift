import Foundation
import StoreKit
import StoreKitTest
import Testing
@testable import Burrow

/// The purchase flows against a local StoreKit test session built from
/// Config/Burrow.storekit, the same file the scheme runs the app with.
@Suite("Store", .serialized)
@MainActor
struct StoreManagerTests {
    private static let configuration = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "Config/Burrow.storekit")

    private func makeSession() throws -> SKTestSession {
        let session = try SKTestSession(contentsOf: Self.configuration)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        session.askToBuyEnabled = false
        return session
    }

    /// StoreKit can take a moment to reflect a change made through the test
    /// session in the current entitlements.
    private func waitFor(_ store: StoreManager, _ condition: (Entitlement) -> Bool) async -> Bool {
        for _ in 0 ..< 40 {
            await store.refreshEntitlement()
            if condition(store.entitlement) { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    @Test("Both plans load, and a new account gets the 14-day free trial")
    func productsLoad() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let store = StoreManager()

        await store.refresh()

        #expect(store.yearlyProduct?.id == StoreManager.yearlyProductID)
        #expect(store.lifetimeProduct?.id == StoreManager.lifetimeProductID)
        #expect(store.yearlyProduct?.type == .autoRenewable)
        #expect(store.lifetimeProduct?.type == .nonConsumable)
        #expect(store.isEligibleForFreeTrial)
        #expect(store.freeTrialDays == 14)
        #expect(store.entitlement == .none)
    }

    @Test("Subscribing starts the free trial and opens everything")
    func subscribe() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let store = StoreManager()
        await store.refresh()

        let opened = await store.purchase(.yearly)

        #expect(opened)
        let subscription = try #require(store.entitlement.subscription)
        #expect(subscription.isInFreeTrial)
        #expect(store.hasFullAccess)

        // Apple gives the free trial once per account.
        await store.loadProducts()
        #expect(!store.isEligibleForFreeTrial)
        #expect(store.freeTrialDays == nil)
    }

    @Test("An expired subscription closes everything again")
    func expiry() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let store = StoreManager()
        await store.refresh()
        let subscribed = await store.purchase(.yearly)
        #expect(subscribed)

        try session.expireSubscription(productIdentifier: StoreManager.yearlyProductID)

        let closed = await waitFor(store) { $0 == .none }
        #expect(closed)
    }

    @Test("Lifetime access opens everything and wins over a subscription")
    func lifetime() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let store = StoreManager()
        await store.refresh()

        let subscribed = await store.purchase(.yearly)
        let bought = await store.purchase(.lifetime)
        #expect(subscribed)
        #expect(bought)

        #expect(store.entitlement == .lifetime)
    }

    @Test("A refunded lifetime purchase closes everything again")
    func refund() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let store = StoreManager()
        await store.refresh()
        let bought = await store.purchase(.lifetime)
        #expect(bought)

        let transaction = try #require(
            session.allTransactions().first { $0.productIdentifier == StoreManager.lifetimeProductID }
        )
        try session.refundTransaction(identifier: transaction.identifier)

        let closed = await waitFor(store) { $0 == .none }
        #expect(closed)
    }

    @Test("A trial taken in version 1.1 keeps running")
    func legacyTrial() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let products = try await Product.products(for: [StoreManager.legacyTrialProductID])
        let trial = try #require(products.first)
        let result = try await trial.purchase()
        if case .success(.verified(let transaction)) = result { await transaction.finish() }

        let store = StoreManager()
        await store.refresh()

        #expect(store.entitlement == .legacyTrial(daysRemaining: Trial.lengthInDays))
        #expect(store.hasFullAccess)
    }

    @Test("A purchase waiting for a parent's approval opens nothing yet")
    func askToBuy() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        session.askToBuyEnabled = true
        let store = StoreManager()
        await store.refresh()

        let opened = await store.purchase(.lifetime)

        #expect(!opened)
        #expect(store.hasPendingPurchase)
        #expect(store.entitlement == .none)
    }
}
