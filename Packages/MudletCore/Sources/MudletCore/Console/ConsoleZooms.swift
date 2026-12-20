import Foundation
import Observation

/// Where the sizes the player pinched consoles to are kept: `UserDefaults.standard` in the app.
public protocol ConsoleZoomStore: AnyObject {
    /// Each kept string whose key starts with `prefix`, by its key.
    func strings(withPrefix prefix: String) -> [String: String]
    func setString(_ value: String?, forKey key: String)
}

extension UserDefaults: ConsoleZoomStore {
    public func strings(withPrefix prefix: String) -> [String: String] {
        dictionaryRepresentation().reduce(into: [:]) { found, entry in
            if entry.key.hasPrefix(prefix), let value = entry.value as? String { found[entry.key] = value }
        }
    }

    public func setString(_ value: String?, forKey key: String) {
        set(value, forKey: key)
    }
}

/// The text sizes the player pinched a profile's script consoles to (`ConsoleZoom`), as Android's `ConsoleZoomClient`:
/// kept across restarts by the profile's name, ignoring case as the engine does, and the console's, each sent to the
/// engine as a script's `setFontSize()` would be. The stored names are Android's: `consoleZoom:` + the profile's name in
/// lower case + `:` + the console's, each encoded as Java's `URLEncoder` does, holding "chosen,scripts".
@MainActor @Observable
public final class ConsoleZooms {
    private let prefix: String
    @ObservationIgnored private let store: any ConsoleZoomStore
    @ObservationIgnored private let runLua: (String) -> Bool
    private var zooms: [String: ConsoleZoom] = [:]

    /// `runLua` runs app Lua in the profile's engine, and says whether it reached the engine.
    public init(profile: String, store: any ConsoleZoomStore, runLua: @escaping (String) -> Bool) {
        prefix = Self.prefix(of: profile)
        self.store = store
        self.runLua = runLua
        for (key, value) in store.strings(withPrefix: prefix) {
            let parts = value.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let chosen = Int(parts[0]), let scripts = Int(parts[1]),
                let name = FormEncoding.decode(String(key.dropFirst(prefix.count)))
            else { continue }
            zooms[name] = ConsoleZoom(chosen: chosen, scripts: scripts)
        }
    }

    /// The size the player chose for the console `name`, or nil while its scripts' size stands.
    public func chosen(_ name: String) -> Int? { zooms[name]?.chosen }

    /// The engine reports the console `name` at `size` points: a size other than the player's is set back to it.
    public func reported(_ name: String, size: Int) {
        guard let zoom = zooms[name] else { return }
        let (next, send) = zoom.reported(size)
        put(name, next)
        if let send { self.send(name, send) }
    }

    /// The player picked `size` for the console `name`, which the engine reports at `reported` points.
    public func choose(_ name: String, size: Int, reported: Int) {
        guard Self.zoomable(name, reported: reported) else { return }
        let zoom = zooms[name]
        if zoom == nil && size == reported { return }
        if let zoom, zoom.chosen == size && zoom.inFlight.contains(size) { return }
        let next = (zoom ?? ConsoleZoom(chosen: reported, scripts: reported)).chosen(size)
        // A size still on its way would be answered after this one and set the console to it, so this one goes too
        let awaiting = !(zoom?.inFlight.isEmpty ?? true)
        put(name, next)
        if size != reported || awaiting { send(name, size) }
    }

    /// Forgets the player's size for the console `name` and gives it its scripts' last size again; kept if that could
    /// not go.
    public func reset(_ name: String, reported: Int) {
        guard let zoom = zooms[name] else { return }
        let size = zoom.scripts
        // Forgotten before the send, as an engine may report the size before runLua returns, which a zoom still kept
        // would set back to the player's
        zooms[name] = nil
        // Without it, a size of the player's still on its way would land after the reset, with nothing to set it back
        if (size != reported || !zoom.inFlight.isEmpty) && !runLua(ConsoleZoom.setFontSizeLua(name, size: size)) {
            zooms[name] = zoom
            return
        }
        store.setString(nil, forKey: key(name))
    }

    /// What VoiceOver's actions reach on a console the player may zoom, from the size it is drawn at
    public struct Steps: Sendable, Hashable {
        /// A point larger and smaller, each nil where the sizes the player reaches end
        public var larger: Int?
        public var smaller: Int?
        /// Whether the player chose a size, which a reset gives back to the scripts
        public var resets: Bool
    }

    /// The steps from `current` points of the console `name`, which the engine reports at `reported`; nil for a
    /// console the player may not zoom, as Android's TalkBack actions.
    public func steps(_ name: String, current: Int, reported: Int) -> Steps? {
        guard Self.zoomable(name, reported: reported) else { return nil }
        let larger = ConsoleZoom.clamp(current + 1, start: current)
        let smaller = ConsoleZoom.clamp(current - 1, start: current)
        return Steps(
            larger: larger == current ? nil : larger, smaller: smaller == current ? nil : smaller,
            resets: zooms[name] != nil)
    }

    /// Forgets the sizes kept for every console of `profile`, deleted.
    public static func forget(_ profile: String, in store: any ConsoleZoomStore) {
        for key in store.strings(withPrefix: prefix(of: profile)).keys {
            store.setString(nil, forKey: key)
        }
    }

    /// Whether the player may pinch the console `name`, which the engine reports at `reported` points: not the main
    /// console, whose size is the Text size setting, nor one sized in pixels.
    public nonisolated static func zoomable(_ name: String, reported: Int) -> Bool {
        reported > 0 && !name.isEmpty && name != mainConsole
    }

    // setFontSize() takes this name, or none, for the main console
    private nonisolated static let mainConsole = "main"

    // Sent once the state that awaits it is kept, as an engine may report the size before runLua returns. A send that
    // did not go is not awaited, so the next report sends it again
    private func send(_ name: String, _ size: Int) {
        guard !runLua(ConsoleZoom.setFontSizeLua(name, size: size)), var unsent = zooms[name] else { return }
        unsent.inFlight.remove(size)
        zooms[name] = unsent
    }

    private func put(_ name: String, _ zoom: ConsoleZoom) {
        let old = zooms.updateValue(zoom, forKey: name)
        if old?.chosen != zoom.chosen || old?.scripts != zoom.scripts {
            store.setString("\(zoom.chosen),\(zoom.scripts)", forKey: key(name))
        }
    }

    private func key(_ name: String) -> String { prefix + FormEncoding.encode(name) }

    // Neither part holds the separator once encoded
    private nonisolated static func prefix(of profile: String) -> String {
        "consoleZoom:" + FormEncoding.encode(profile.lowercased()) + ":"
    }
}

/// java.net.URLEncoder and URLDecoder with UTF-8, which Android's stored names use: letters, digits and . - * _ kept, a
/// space as +, every other byte of the UTF-8 as %XX.
enum FormEncoding {
    static func encode(_ text: String) -> String {
        var out = ""
        for byte in text.utf8 {
            switch byte {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
                UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "."), UInt8(ascii: "-"), UInt8(ascii: "*"),
                UInt8(ascii: "_"):
                out.unicodeScalars.append(Unicode.Scalar(byte))
            case UInt8(ascii: " "):
                out.append("+")
            default:
                out.append(String(format: "%%%02X", byte))
            }
        }
        return out
    }

    /// nil for text that is not whole UTF-8 once decoded, or has a % without two hex digits after it.
    static func decode(_ text: String) -> String? {
        var bytes: [UInt8] = []
        var rest = Substring(text).utf8[...]
        while let byte = rest.first {
            rest = rest.dropFirst()
            switch byte {
            case UInt8(ascii: "+"): bytes.append(UInt8(ascii: " "))
            case UInt8(ascii: "%"):
                guard rest.count >= 2, let hex = UInt8(String(decoding: rest.prefix(2), as: UTF8.self), radix: 16)
                else { return nil }
                bytes.append(hex)
                rest = rest.dropFirst(2)
            default: bytes.append(byte)
            }
        }
        return String(validating: bytes, as: UTF8.self)
    }
}
