import MudletCore
import SwiftUI

@main
struct MudletApp: App {
    init() {
        #if DEBUG
            // The UI tests start each test from a new install's state, which XCUIApplication cannot give
            if UserDefaults.standard.bool(forKey: "resetForUITests"),
                let domain = Bundle.main.bundleIdentifier
            {
                UserDefaults.standard.removePersistentDomain(forName: domain)
                PasswordStore(items: KeychainSecrets()).forgetAll()
                try? FileManager.default.removeItem(at: CommandSuggestions.folder)
            }
        #endif
    }

    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            #if DEBUG
                if let name = UITestScreens.requested {
                    UITestScreens.Host(name: name)
                } else {
                    RootView()
                }
            #else
                RootView()
            #endif
        }
        .commands { GameCommands() }
    }
}
