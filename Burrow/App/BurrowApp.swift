import SwiftData
import SwiftUI

@main
struct BurrowApp: App {
    @State private var parentSession = ParentSessionState()
    @State private var router = AppRouter()
    @State private var store = StoreManager()
    @State private var connectivity = ConnectivityMonitor()
    @State private var playback = MediaPlaybackService()
    @State private var screenTime = ScreenTimeCoordinator()
    @State private var cloudSync: CloudSyncStatus

    @State private var container: ModelContainer
    @State private var isStoreUnavailable: Bool

    init() {
        // The App Store screenshots run on made-up data in memory, never on
        // the parent's own store (see ScreenshotMode).
        let container = ScreenshotMode.isActive
            ? ScreenshotMode.makeContainer()
            : ModelContainerFactory.makeContainer()
        _container = State(initialValue: container)
        _isStoreUnavailable = State(initialValue: ModelContainerFactory.isStoreUnavailable)
        // Built after the container, because it reports on the store that was
        // actually opened.
        _cloudSync = State(initialValue: CloudSyncStatus())
        MediaLibrary.shared.ensureDirectoryExists()
        BackupReminderService.shared.registerAsDelegate()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if isStoreUnavailable {
                    StoreUnavailableView(onRetry: reopenStore)
                } else {
                    RootView()
                }
            }
            .environment(parentSession)
            .environment(router)
            .environment(store)
            .environment(connectivity)
            .environment(playback)
            .environment(screenTime)
            .environment(cloudSync)
            .tint(Color.accentColor)
        }
        .modelContainer(container)
    }

    /// Tries the real store again after it could not be opened at launch.
    private func reopenStore() {
        guard isStoreUnavailable else { return }
        let reopened = ModelContainerFactory.makeContainer()
        guard !ModelContainerFactory.isStoreUnavailable else { return }
        container = reopened
        cloudSync = CloudSyncStatus()
        isStoreUnavailable = false
    }
}
