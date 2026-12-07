import SwiftUI

/// Syncs iCloud when the app comes back from the background. iOS suspends the
/// app soon after it leaves the screen, and the transport's own schedule stops
/// with it, so what other devices sent meanwhile would wait for the next edit
/// or for the person to ask. A return syncs at most once a minute, so moving
/// back and forth between apps never queues sync after sync.
@MainActor
final class MobileCloudSyncLifecycle {
    // MARK: - Static Variables

    /// The least time between two syncs on return.
    static let returnInterval: Duration = .seconds(60)

    // MARK: - Variables

    private let cloudSync: BrowserCloudSyncController
    private let clock = ContinuousClock()
    /// Whether every window went to the background since the app was last
    /// active.
    private var wentToBackground = false
    private var lastReturnSync: ContinuousClock.Instant?

    // MARK: - Initializers

    init(cloudSync: BrowserCloudSyncController) {
        self.cloudSync = cloudSync
    }

    // MARK: - Actions - Lifecycle

    /// Follows the app's phase, which is its most active window's: the app is
    /// in the background only once all its windows are, and back as soon as
    /// one of them is active again.
    func appPhaseDidChange(to phase: ScenePhase) {
        switch phase {
        case .background:
            wentToBackground = true
        case .active:
            guard wentToBackground else { return }
            wentToBackground = false
            syncOnReturn()
        default:
            break
        }
    }

    /// Fetches what other devices sent and sends this device's edits, unless a
    /// return synced less than `returnInterval` ago. The core decides the
    /// rest: nothing happens while sync is off or already running, and sync
    /// starts again if it had stopped.
    private func syncOnReturn() {
        let now = clock.now
        if let lastReturnSync, lastReturnSync.duration(to: now) < Self.returnInterval { return }
        lastReturnSync = now
        Task { await cloudSync.syncNow() }
    }
}
