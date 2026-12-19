import UIKit

/// Background time from iOS, apart from `UIApplication` so that tests can stand in for it
@MainActor
protocol BackgroundTime {
    /// `expiring` runs on the main thread when iOS is about to take the time back; the task must then be ended
    func begin(expiring: @escaping @MainActor () -> Void) -> UIBackgroundTaskIdentifier
    func end(_ task: UIBackgroundTaskIdentifier)
}

struct SystemBackgroundTime: BackgroundTime {
    func begin(expiring: @escaping @MainActor () -> Void) -> UIBackgroundTaskIdentifier {
        // UIKit calls the handler on the main thread, which older SDKs do not say in its type
        UIApplication.shared.beginBackgroundTask(withName: "Mudlet games connected") {
            MainActor.assumeIsolated { expiring() }
        }
    }

    func end(_ task: UIBackgroundTaskIdentifier) {
        UIApplication.shared.endBackgroundTask(task)
    }
}
