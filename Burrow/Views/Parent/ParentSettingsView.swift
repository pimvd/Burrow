import StoreKit
import SwiftData
import SwiftUI

/// The root of the parent area: everything a grown-up can manage.
struct ParentSettingsView: View {
    @Environment(AppRouter.self) private var router
    @Environment(StoreManager.self) private var store
    @Environment(\.modelContext) private var modelContext
    @Environment(\.requestReview) private var requestReview

    @Query(sort: \ChildProfile.sortOrder) private var profiles: [ChildProfile]
    @Query private var tiles: [Tile]

    @State private var isShowingDataCleanup = false
    @State private var reminderEnabled = BackupReminderService.shared.isReminderEnabled

    private var activeTiles: [Tile] { tiles.filter { !$0.isTrashed } }
    private var trashedTiles: [Tile] { tiles.filter(\.isTrashed) }

    var body: some View {
        List {
            Section {
                NavigationLink(value: ParentDestination.profiles) {
                    Label {
                        LabeledContent {
                            Text("\(profiles.count)")
                        } label: {
                            Text("Profiles", comment: "Parent settings row")
                        }
                    } icon: {
                        Image(systemName: "person.2")
                    }
                }

                NavigationLink(value: ParentDestination.tiles) {
                    Label {
                        LabeledContent {
                            Text("\(activeTiles.count)")
                        } label: {
                            Text("Tiles", comment: "Parent settings row")
                        }
                    } icon: {
                        Image(systemName: "square.grid.2x2")
                    }
                }

                NavigationLink(value: ParentDestination.games) {
                    Label {
                        Text("Games", comment: "Parent settings row")
                    } icon: {
                        Image(systemName: "gamecontroller")
                    }
                }

                NavigationLink(value: ParentDestination.trash) {
                    Label {
                        LabeledContent {
                            Text("\(trashedTiles.count)")
                        } label: {
                            Text("Trash", comment: "Parent settings row")
                        }
                    } icon: {
                        Image(systemName: "trash")
                    }
                }
            } header: {
                Text("Content", comment: "Parent settings section")
            } footer: {
                Text(
                    "Deleted tiles stay in the trash for 14 days and are then removed for good, together with their statistics.",
                    comment: "Trash retention explanation"
                )
            }

            Section {
                NavigationLink(value: ParentDestination.statistics) {
                    Label(
                        String(localized: "Statistics", comment: "Parent settings row"),
                        systemImage: "chart.xyaxis.line"
                    )
                }
            } header: {
                Text("Usage", comment: "Parent settings section")
            }

            Section {
                NavigationLink(value: ParentDestination.exportImport) {
                    Label(
                        String(localized: "Export and import", comment: "Parent settings row"),
                        systemImage: "arrow.up.arrow.down.square"
                    )
                }

                Toggle(isOn: $reminderEnabled) {
                    Label(
                        String(localized: "Monthly backup reminder", comment: "Parent settings row"),
                        systemImage: "bell.badge"
                    )
                }
                .onChange(of: reminderEnabled) { _, enabled in
                    Task { await BackupReminderService.shared.setReminderEnabled(enabled) }
                }

                Button {
                    isShowingDataCleanup = true
                } label: {
                    Label(
                        String(localized: "Clear usage data", comment: "Parent settings row"),
                        systemImage: "eraser"
                    )
                }
            } header: {
                Text("Backup and data", comment: "Parent settings section")
            } footer: {
                Text(
                    "Your content syncs automatically across your own devices through iCloud. An export is an extra copy you keep yourself.",
                    comment: "iCloud and export explanation"
                )
            }

            Section {
                // iOS keeps the per-app language in the Settings app, and only
                // shows it once the device has more than one preferred
                // language. This row goes straight there.
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label(
                        String(localized: "Language", comment: "Parent settings row that opens the app's page in the Settings app"),
                        systemImage: "globe"
                    )
                }
            } footer: {
                Text(
                    "Opens Burrow in the Settings app, where you can choose its language. If no Language option is shown there, add a second language under General → Language & Region first.",
                    comment: "Explains the Language row in parent settings"
                )
            }

            Section {
                switch store.entitlement {
                case .lifetime:
                    Label {
                        Text("Lifetime access", comment: "Purchase state: lifetime owned")
                    } icon: {
                        Image(systemName: "checkmark.seal")
                    }
                    .foregroundStyle(.secondary)
                case .subscription(let subscription):
                    NavigationLink(value: ParentDestination.purchase) {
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
                    }
                case .legacyTrial(let daysRemaining):
                    // Still a link: a trial that is running is exactly when the
                    // parent is most likely to want to keep it.
                    NavigationLink(value: ParentDestination.purchase) {
                        Label {
                            Text("\(daysRemaining) days left in your trial", comment: "Remaining trial days")
                        } icon: {
                            Image(systemName: "hourglass")
                        }
                    }
                case .none:
                    NavigationLink(value: ParentDestination.purchase) {
                        Label(
                            String(localized: "Unlock Burrow", comment: "Parent settings row"),
                            systemImage: "sparkles"
                        )
                    }
                }
            } header: {
                Text("Burrow", comment: "Parent settings section")
            } footer: {
                Text(
                    "No ads, and nothing about your family leaves your devices.",
                    comment: "Privacy promise"
                )
            }
        }
        .navigationTitle(Text("For grown-ups", comment: "Parent area title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    router.closeParentArea()
                } label: {
                    Text("Done", comment: "Close the parent area")
                }
            }
        }
        .sheet(isPresented: $isShowingDataCleanup) {
            UsageDataCleanupView()
        }
        .task {
            reminderEnabled = BackupReminderService.shared.isReminderEnabled
            TrashService.purgeExpiredTiles(in: modelContext)
            await askForReviewIfDue()
        }
    }

    /// After a week of use, once per version, and only here: the parent area
    /// is behind the parental gate, so the request never reaches a child.
    private func askForReviewIfDue() async {
        guard !ScreenshotMode.isActive else { return }
        let reviews = ReviewPromptStore()
        guard reviews.shouldAsk() else { return }
        // Let the screen settle first, so the request does not land on top of
        // the parent's first tap.
        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled else { return }
        reviews.recordAsked()
        requestReview()
    }
}
