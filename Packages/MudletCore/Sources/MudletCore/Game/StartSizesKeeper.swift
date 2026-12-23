import Foundation

/// Keeps the start sizes the game screen gives (`StartSizes`), in `UserDefaults` for the app's next run too, and gives
/// them to the engine before it opens a profile, as Android's `EngineClient` does.
@MainActor
public final class StartSizesKeeper {
    private let defaults: UserDefaults
    /// What was measured in each window, an iPad's several among them, by the names `uses` gives them, and the last of
    /// them measured in, which the next run starts from
    private var kept: [String: StartSizes] = [:]
    private var last: String?
    /// The name of each of the app's windows now, and of the one last in use
    private var windows: [UUID: String] = [:]
    private var inUse: String?

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        guard let sizes = StartSizes.decode(defaults.string(forKey: StartSizes.storedKey)) else { return }
        kept[sizes.window] = sizes
        last = sizes.window
    }

    /// What decides the sizes besides the profile: the window's size in points, the app's text size, the system's and
    /// the game's font, the device's own unnamed, as Android's
    public static func window(
        width: Double, height: Double, textSize: Int, dynamicType: String, font: ConsoleFontChoice = .device
    ) -> String {
        "\(Int(width))x\(Int(height)) \(textSize) \(dynamicType)" + (font == .device ? "" : " \(font.id)")
    }

    /// The app's window `id` is in use, measuring in `window`, as `window(width:height:textSize:dynamicType:font:)` names it
    public func uses(_ window: String, as id: UUID) {
        windows[id] = window
        inUse = window
    }

    public func keep(screen: StartSizes.Screen, in window: String) {
        keep(StartSizes.withScreen(kept[window], window: window, columns: screen.columns, rows: screen.rows))
    }

    /// The main window's size a profile that has no windows yet is given
    public func keep(mainWindow: Size, in window: String) {
        keep(StartSizes.withMainWindow(kept[window], window: window, size: mainWindow))
    }

    public func keep(device: MainWindowDevice, in window: String) {
        keep(StartSizes.withDevice(kept[window], window: window, device: device))
    }

    private func keep(_ sizes: StartSizes) {
        guard sizes != kept[sizes.window] || last != sizes.window else { return }
        kept[sizes.window] = sizes
        last = sizes.window
        defaults.set(sizes.encode(), forKey: StartSizes.storedKey)
    }

    /// Gives a running engine the sizes measured in `asker`, the window a profile is about to be opened from, or in the
    /// one last in use; before the app has drawn one, as when the engine starts and may bring games back, in the last
    /// run's. Before each open, as the engine takes a shown game's own sizes for the next profile's; nothing for a
    /// window none were measured in, as Android.
    public func give(to control: any IEngineControl, for asker: UUID? = nil) {
        guard let window = asker.flatMap({ windows[$0] }) ?? inUse ?? last else { return }
        for request in kept[window]?.requestsFor(window) ?? [] {
            switch request {
            case .screenSize(let columns, let rows): control.setStartScreenSize(columns: columns, rows: rows)
            case .mainWindowSize(let width, let height): control.setStartMainWindowSize(width: width, height: height)
            case .mainWindowDevice(let device): control.setStartMainWindowDevice(device)
            }
        }
    }
}
