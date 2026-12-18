import Foundation

/// The sizes the game screen last gave Mudlet for a profile that has no windows yet, and what it drew its main window
/// on, and the window and settings it gave them in (window), which decide them. The app gives them to
/// IEngineControl.setStartScreenSize, setStartMainWindowSize and setStartMainWindowDevice before it opens a profile,
/// so the profile's scripts read them from their first line. They are kept between runs, under storedKey: the profile
/// the app opens first after it starts has no game screen to measure yet.
public struct StartSizes: Sendable, Hashable {
    /// The console's size in characters
    public struct Screen: Sendable, Hashable {
        public var columns: Int
        public var rows: Int

        public init(columns: Int, rows: Int) {
            self.columns = columns
            self.rows = rows
        }
    }

    /// One of IEngineControl's setStart calls, with what it takes
    public enum Request: Sendable, Hashable {
        case screenSize(columns: Int, rows: Int)
        case mainWindowSize(width: Int, height: Int)
        case mainWindowDevice(MainWindowDevice)
    }

    /// Android's name for what encode writes, which the app keeps it under
    public static let storedKey = "startSizes"

    public var window: String
    public var mainWindow: Size?
    public var screen: Screen?
    public var device: MainWindowDevice?

    public init(window: String, mainWindow: Size? = nil, screen: Screen? = nil, device: MainWindowDevice? = nil) {
        self.window = window
        self.mainWindow = mainWindow
        self.screen = screen
        self.device = device
    }

    /// What to give before opening a profile from window: nothing of sizes another window or other settings gave.
    public func requestsFor(_ window: String) -> [Request] {
        guard window == self.window else { return [] }
        return [
            screen.map { Request.screenSize(columns: $0.columns, rows: $0.rows) },
            mainWindow.map { Request.mainWindowSize(width: $0.width, height: $0.height) },
            device.map { Request.mainWindowDevice($0) },
        ].compactMap { $0 }
    }

    /// The same JSON as Android's, so its keys and values read the same on both
    public func encode() -> String {
        var json: [String: Any] = ["window": window]
        if let mainWindow {
            json["mainW"] = mainWindow.width
            json["mainH"] = mainWindow.height
        }
        if let screen {
            json["columns"] = screen.columns
            json["rows"] = screen.rows
        }
        if let device {
            json["device"] = [
                "pointer": device.coarsePointer ? "coarse" : "fine", "hover": device.hover, "dpr": device.devicePixelRatio,
                "pixelScale": device.pixelScale,
            ] as [String: Any]
        }
        // Only strings, numbers and Booleans, which JSONSerialization always writes
        let data = try! JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    /// known with the main window's size given in window; sizes another window gave are dropped.
    public static func withMainWindow(_ known: StartSizes?, window: String, size: Size) -> StartSizes {
        var sizes = inWindow(known, window)
        sizes.mainWindow = size
        return sizes
    }

    /// known with the console's columns and rows measured in window; sizes another window gave are dropped.
    public static func withScreen(_ known: StartSizes?, window: String, columns: Int, rows: Int) -> StartSizes {
        var sizes = inWindow(known, window)
        sizes.screen = Screen(columns: columns, rows: rows)
        return sizes
    }

    /// known with the device the game screen drew a main window on in window; sizes another window gave are dropped.
    public static func withDevice(_ known: StartSizes?, window: String, device: MainWindowDevice) -> StartSizes {
        var sizes = inWindow(known, window)
        sizes.device = device
        return sizes
    }

    private static func inWindow(_ known: StartSizes?, _ window: String) -> StartSizes {
        if let known, known.window == window { return known }
        return StartSizes(window: window)
    }

    /// What encode wrote, or nil for nothing or what no version of it wrote.
    public static func decode(_ text: String?) -> StartSizes? {
        guard let text,
              let json = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
              let window = json["window"] as? String
        else { return nil }
        func size(_ a: String, _ b: String) -> (Int, Int)? {
            let first = int(json[a])
            let second = int(json[b])
            return first > 0 && second > 0 ? (first, second) : nil
        }
        return StartSizes(
            window: window,
            mainWindow: size("mainW", "mainH").map { Size(width: $0.0, height: $0.1) },
            screen: size("columns", "rows").flatMap { $0.0 <= 65535 && $0.1 <= 65535 ? Screen(columns: $0.0, rows: $0.1) : nil },
            device: (json["device"] as? [String: Any]).flatMap(decodeDevice)
        )
    }

    private static func decodeDevice(_ json: [String: Any]) -> MainWindowDevice? {
        let dpr = double(json["dpr"])
        let pixelScale = double(json["pixelScale"])
        guard dpr > 0, pixelScale > 0 else { return nil }
        return MainWindowDevice(
            coarsePointer: json["pointer"] as? String == "coarse", hover: json["hover"] as? Bool ?? false, devicePixelRatio: dpr,
            pixelScale: pixelScale
        )
    }

    // org.json's optInt and optDouble: a number, or 0 for anything else
    private static func int(_ value: Any?) -> Int { (value as? NSNumber)?.intValue ?? 0 }

    private static func double(_ value: Any?) -> Double { (value as? NSNumber)?.doubleValue ?? 0 }
}
