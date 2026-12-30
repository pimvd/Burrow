import SwiftUI

/// Shown when the store on this device could not be opened, for instance because
/// the device is full or iOS started the app before it was first unlocked.
///
/// Without this the app would look freshly installed, with every profile and
/// tile gone, and whatever the parent set up again would be lost at the next
/// launch. It tries again by itself whenever the app comes forward.
struct StoreUnavailableView: View {
    let onRetry: () -> Void

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ContentUnavailableView {
            Label(
                String(localized: "Your tiles cannot be opened right now", comment: "Store could not be opened, title"),
                systemImage: "externaldrive.badge.exclamationmark"
            )
        } description: {
            Text(
                "Nothing has been deleted. Check that this device has free storage, then try again or restart it. Do not delete Burrow.",
                comment: "Store could not be opened, explanation"
            )
        } actions: {
            Button {
                onRetry()
            } label: {
                Text("Try again", comment: "Retry opening the store")
            }
            .buttonStyle(.borderedProminent)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { onRetry() }
        }
    }
}
