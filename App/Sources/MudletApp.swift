import SwiftUI

@main
struct MudletApp: App {
    init() {
        #if DEBUG
            // The UI tests start each test from a new install's state, which XCUIApplication cannot give
            if ProcessInfo.processInfo.arguments.contains("-resetForUITests"),
                let domain = Bundle.main.bundleIdentifier
            {
                UserDefaults.standard.removePersistentDomain(forName: domain)
            }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
