import StoreKit
import SwiftUI

/// The two ways to open all of Burrow: an annual plan with a free trial at
/// the start, or lifetime access bought once. Both unlock exactly the same
/// thing. No ads, nothing to track, and the whole screen sits behind the
/// parental gate.
struct PurchaseView: View {
    /// Why the parent landed here, set when they arrived from a limit rather
    /// than from the settings list.
    var reason: String?

    @Environment(StoreManager.self) private var store

    @State private var selectedPlan: StoreManager.Plan = .yearly
    @State private var isShowingManageSubscriptions = false

    var body: some View {
        List {
            introduction
            benefits

            switch store.entitlement {
            case .lifetime:
                lifetimeOwned
            case .subscription(let subscription):
                subscribed(subscription)
                plans(offering: [.lifetime])
            case .legacyTrial(let daysRemaining):
                legacyTrial(daysRemaining: daysRemaining)
                plans(offering: StoreManager.Plan.allCases)
            case .none:
                plans(offering: StoreManager.Plan.allCases)
            }

            if let message = store.lastErrorMessage {
                Section {
                    Label(message, systemImage: store.hasPendingPurchase ? "clock" : "exclamationmark.triangle")
                        .foregroundStyle(store.hasPendingPurchase ? Color.secondary : Color.orange)
                        .font(.callout)
                }
            }

            account
        }
        .navigationTitle(Text("Burrow", comment: "Purchase screen title"))
        .navigationBarTitleDisplayMode(.inline)
        .manageSubscriptionsSheet(isPresented: $isShowingManageSubscriptions)
        .onChange(of: isShowingManageSubscriptions) { _, isShowing in
            // A cancellation or a change of plan made in the sheet.
            guard !isShowing else { return }
            Task { await store.refreshEntitlement() }
        }
        .task {
            // The screenshot has no store to reach; asking would only put
            // "not reachable" on the picture.
            guard !ScreenshotMode.isActive else { return }
            await store.refresh()
        }
    }

    // MARK: - Sections

    private var introduction: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                if let reason {
                    Label(reason, systemImage: "lock")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Group {
                    if store.entitlement.unlocksEverything {
                        Text("Everything is open", comment: "Purchase title once a plan is active")
                    } else {
                        Text("Unlock Burrow", comment: "Purchase title")
                    }
                }
                .font(.title2.weight(.semibold))

                Text(
                    "Everything Burrow has, for every child in your family. Shared with up to five family members through Family Sharing. No ads, and nothing about your family leaves your devices.",
                    comment: "Purchase promise"
                )
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
        }
    }

    private var benefits: some View {
        Section {
            benefit(
                systemImage: "person.2",
                title: String(localized: "Unlimited profiles", comment: "Purchase benefit"),
                detail: String(localized: "The free version has one.", comment: "Purchase benefit detail")
            )
            benefit(
                systemImage: "square.grid.2x2",
                title: String(localized: "Unlimited tiles", comment: "Purchase benefit"),
                detail: String(localized: "The free version has five per profile.", comment: "Purchase benefit detail")
            )
            benefit(
                systemImage: "music.note.list",
                title: String(localized: "Up to 50 items per playlist", comment: "Purchase benefit"),
                detail: String(localized: "The free version has three.", comment: "Purchase benefit detail")
            )
            benefit(
                systemImage: "gamecontroller",
                title: String(localized: "All games", comment: "Purchase benefit"),
                detail: String(localized: "The free version has two per profile.", comment: "Purchase benefit detail")
            )
        } header: {
            Text("What you get", comment: "Purchase section")
        } footer: {
            Text(YouTubeSupportNotice.full)
        }
    }

    /// Bought once: nothing more to sell.
    private var lifetimeOwned: some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lifetime access", comment: "Purchase state: lifetime owned")
                    Text("Burrow is yours for good. Thank you!", comment: "Purchase state detail: lifetime owned")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "checkmark.seal")
            }
        }
    }

    private func subscribed(_ subscription: Entitlement.Subscription) -> some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Annual plan", comment: "Purchase state: subscribed")
                    SubscriptionStatusText(subscription: subscription)
                        .font(.caption)
                        .foregroundStyle(subscription.isInBillingGracePeriod ? Color.orange : Color.secondary)
                }
            } icon: {
                Image(systemName: "checkmark.seal")
            }

            Button {
                isShowingManageSubscriptions = true
            } label: {
                Text("Manage Subscription", comment: "Opens the App Store subscription settings")
            }
        }
    }

    private func legacyTrial(daysRemaining: Int) -> some View {
        Section {
            Label {
                Text("\(daysRemaining) days left in your trial", comment: "Remaining trial days")
            } icon: {
                Image(systemName: "hourglass")
            }
            .foregroundStyle(.secondary)
        } footer: {
            Text(
                "Your free trial keeps running until its last day. To keep everything open after that, choose a plan below.",
                comment: "Explains the trial from an earlier version"
            )
        }
    }

    @ViewBuilder
    private func plans(offering offered: [StoreManager.Plan]) -> some View {
        let plan = offered.contains(selectedPlan) ? selectedPlan : offered[0]

        Section {
            if !store.hasLoadedProducts && !ScreenshotMode.isActive {
                productsUnavailable
            } else {
                if offered.count > 1 {
                    ForEach(offered) { option in
                        PlanCard(
                            plan: option,
                            price: price(for: option),
                            freeTrialDays: store.freeTrialDays,
                            isSelected: option == plan
                        ) {
                            selectedPlan = option
                        }
                        .listRowSeparator(.hidden)
                    }
                }

                Button {
                    Task { await store.purchase(plan) }
                } label: {
                    HStack {
                        Spacer()
                        if store.isPurchasing {
                            ProgressView()
                        } else {
                            callToAction(for: plan)
                                .font(.headline)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .listRowSeparator(.hidden)
                .disabled(!ScreenshotMode.isActive && (store.isPurchasing || store.product(for: plan) == nil))
            }
        } header: {
            if store.entitlement.subscription != nil {
                Text("Switch to lifetime access", comment: "Purchase section for a subscriber")
            } else {
                Text("Choose a plan", comment: "Purchase section")
            }
        } footer: {
            if store.hasLoadedProducts || ScreenshotMode.isActive {
                termsText(for: plan)
            }
        }
    }

    private var productsUnavailable: some View {
        Group {
            if store.isLoadingProducts {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Loading prices…", comment: "Purchase: products are loading")
                        .foregroundStyle(.secondary)
                }
            } else {
                Button {
                    Task { await store.refresh() }
                } label: {
                    Label(
                        String(localized: "Try again", comment: "Purchase: retry loading the products"),
                        systemImage: "arrow.clockwise"
                    )
                }
            }
        }
    }

    /// Restore, manage, and the two documents the App Store asks every
    /// subscription screen to link to.
    private var account: some View {
        Section {
            if !store.entitlement.isLifetime {
                Button {
                    Task { await store.restorePurchases() }
                } label: {
                    Text("Restore Purchases", comment: "Restore button")
                }
            }
            if store.entitlement.subscription == nil, !store.entitlement.isLifetime {
                Button {
                    isShowingManageSubscriptions = true
                } label: {
                    Text("Manage Subscription", comment: "Opens the App Store subscription settings")
                }
            }
            Link(destination: LegalLinks.privacyPolicy) {
                Text("Privacy Policy", comment: "Link on the purchase screen")
            }
            Link(destination: LegalLinks.termsOfUse) {
                Text("Terms of Use (EULA)", comment: "Link on the purchase screen to Apple's standard licence agreement")
            }
        }
    }

    // MARK: - Pieces

    private func price(for plan: StoreManager.Plan) -> String {
        store.product(for: plan)?.displayPrice ?? ScreenshotMode.price(for: plan)
    }

    private func callToAction(for plan: StoreManager.Plan) -> Text {
        switch plan {
        case .yearly:
            if let days = store.freeTrialDays {
                return Text("Start \(days)-day free trial", comment: "Purchase button for the annual plan with a free trial")
            }
            return Text("Subscribe", comment: "Purchase button for the annual plan without a free trial")
        case .lifetime:
            return Text("Unlock lifetime access", comment: "Purchase button for lifetime access")
        }
    }

    private func termsText(for plan: StoreManager.Plan) -> some View {
        let amount = price(for: plan)
        return VStack(alignment: .leading, spacing: 8) {
            switch plan {
            case .yearly:
                if let days = store.freeTrialDays {
                    Text(
                        "\(days) days free, then \(amount) per year. Payment is charged to your Apple Account when the free trial ends, unless you cancel before then.",
                        comment: "Annual plan terms with a free trial"
                    )
                } else {
                    Text(
                        "\(amount) per year, charged to your Apple Account when you confirm.",
                        comment: "Annual plan terms without a free trial"
                    )
                }
                Text(
                    "The subscription renews automatically every year unless it is cancelled at least 24 hours before the end of the current period. You can cancel any time in your App Store account settings or with Manage Subscription.",
                    comment: "Auto-renewal terms"
                )
            case .lifetime:
                Text(
                    "\(amount) once, charged to your Apple Account when you confirm. Nothing renews.",
                    comment: "Lifetime terms"
                )
                if store.entitlement.subscription != nil {
                    Text(
                        "Buying lifetime access does not cancel your annual plan. Cancel it with Manage Subscription so it does not renew.",
                        comment: "Lifetime terms for a subscriber"
                    )
                }
            }
        }
    }

    private func benefit(systemImage: String, title: String, detail: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: systemImage)
        }
    }
}

enum LegalLinks {
    static let privacyPolicy = URL(string: "https://vandijkcloud.nl/Burrow/privacy.html")!
    /// Burrow uses Apple's standard licence agreement.
    static let termsOfUse = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}

/// One plan to choose. Both cards show the full price as the App Store
/// formats it; the annual one is marked as recommended but is never made to
/// look cheaper than it is.
private struct PlanCard: View {
    let plan: StoreManager.Plan
    let price: String
    let freeTrialDays: Int?
    let isSelected: Bool
    let action: () -> Void

    private let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        title
                            .font(.headline)
                        if plan == .yearly {
                            Text("Recommended", comment: "Badge on the annual plan")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    priceText
                        .font(.body)
                    detail
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(isSelected ? Color.accentColor.opacity(0.08) : Color(.secondarySystemGroupedBackground)))
            .overlay {
                shape.strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(shape)
        }
        .buttonStyle(.calm)
        .foregroundStyle(.primary)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var title: Text {
        switch plan {
        case .yearly: return Text("Annual", comment: "Plan name")
        case .lifetime: return Text("Lifetime", comment: "Plan name")
        }
    }

    private var priceText: Text {
        switch plan {
        case .yearly: return Text("\(price) per year", comment: "Annual plan price")
        case .lifetime: return Text("\(price) once", comment: "Lifetime price")
        }
    }

    private var detail: Text {
        switch plan {
        case .yearly:
            if let freeTrialDays {
                return Text("First \(freeTrialDays) days free. Cancel any time.", comment: "Annual plan detail with a free trial")
            }
            return Text("Renews every year. Cancel any time.", comment: "Annual plan detail")
        case .lifetime:
            return Text("Pay once, keep it for good.", comment: "Lifetime plan detail")
        }
    }
}

/// Where the annual plan stands, in one line.
struct SubscriptionStatusText: View {
    let subscription: Entitlement.Subscription

    var body: some View {
        if subscription.isInBillingGracePeriod {
            Text(
                "Apple could not charge the renewal. Please check your payment method in your App Store account.",
                comment: "Subscription in billing grace period"
            )
        } else if let date = subscription.expirationDate?.formatted(date: .long, time: .omitted) {
            switch (subscription.isInFreeTrial, subscription.willAutoRenew) {
            case (true, true):
                Text("Free trial until \(date), then renews yearly", comment: "Subscription status")
            case (true, false):
                Text("Free trial ends on \(date)", comment: "Subscription status")
            case (false, true):
                Text("Renews on \(date)", comment: "Subscription status")
            case (false, false):
                Text("Ends on \(date)", comment: "Subscription status")
            }
        } else {
            Text("Active", comment: "Subscription status without a date")
        }
    }
}
