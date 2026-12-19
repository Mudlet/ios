/// The text size the player chose for a script console (a mini console, user window or MXP frame) by pinching it, in
/// the points `setFontSize(name, size)` takes, against the size the console's scripts give it. The player's choice
/// wins: a size a script sets later, or a console made again with another, is set back to chosen, until the player
/// resets it, which gives the console the size its scripts last gave it, scripts. A script that sets its size again in
/// answer to the player's, before the engine reports the player's, keeps it rather than being fought without end.
///
/// inFlight are the sizes sent since the engine last reported chosen: a report of one of those is the answer to an
/// older send, not a script's size.
public struct ConsoleZoom: Sendable, Hashable {
    /// The sizes the player reaches, within the 1 to 1000 that setFontSize() takes
    public static let minSize = 4
    public static let maxSize = 40

    public var chosen: Int
    public var scripts: Int
    public var inFlight: Set<Int>

    public init(chosen: Int, scripts: Int, inFlight: Set<Int> = []) {
        self.chosen = chosen
        self.scripts = scripts
        self.inFlight = inFlight
    }

    /// The engine reports the console at size points: the state after it, and the size to send, if any
    public func reported(_ size: Int) -> (zoom: ConsoleZoom, send: Int?) {
        if size <= 0 { return (self, nil) }
        if size == chosen { return (ConsoleZoom(chosen: chosen, scripts: scripts), nil) }
        if inFlight.contains(size) { return (self, nil) }
        if size == scripts && !inFlight.isEmpty { return (self, nil) }
        return (ConsoleZoom(chosen: chosen, scripts: size, inFlight: [chosen]), chosen)
    }

    /// The player picks size: the state after it, which awaits the engine's report of size
    public func chosen(_ size: Int) -> ConsoleZoom {
        size == chosen ? self : ConsoleZoom(chosen: size, scripts: scripts, inFlight: inFlight.union([size]))
    }

    /// size, which the player reached from start points, from minSize to maxSize, or as far as start when a script
    /// gave a size outside them
    public static func clamp(_ size: Int, start: Int) -> Int {
        min(max(size, min(minSize, start)), max(maxSize, start))
    }

    /// A size the engine reports, from ScriptWindowInfo.fontSize: whole points, or 0 for none (a font sized in pixels)
    public static func points(_ fontSize: Double) -> Int {
        guard fontSize > 0 else { return 0 }
        // Saturating, as Kotlin's roundToInt(): Int() traps on what Int cannot hold, infinity among it
        let rounded = fontSize.rounded()
        return rounded < 0x1p63 ? Int(rounded) : Int.max
    }

    /// The Lua that gives the console name the size size, as a script would with setFontSize(), which raises
    /// sysFontChangeEvent. A Geyser console with auto wrap on wraps to its new width, as
    /// Geyser.MiniConsole:setFontSize() has it, without that method's own resize of a window whose constraints are in
    /// characters. A broken Geyser does not stop the size, which has already been set.
    public static func setFontSizeLua(_ name: String, size: Int) -> String {
        """
        do
          local name, size = \(luaString(name)), \(size)
          if setFontSize(name, size) and type(Geyser) == "table" then
            local seen = {}
            local function walk(container)
              if seen[container] then return end
              seen[container] = true
              for _, w in pairs(container.windowList or {}) do
                if type(w) == "table" then
                  if w.name == name and w.autoWrap and type(w.resetAutoWrap) == "function" then pcall(w.resetAutoWrap, w) end
                  walk(w)
                end
              end
            end
            pcall(walk, Geyser)
          end
        end
        """
    }

    /// text as a Lua string literal
    public static func luaString(_ text: String) -> String {
        var out = "\""
        for c in text.unicodeScalars {
            switch c {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case _ where c.value < 0x20 || c.value == 0x7F:
                let code = String(c.value)
                out += "\\" + String(repeating: "0", count: 3 - code.count) + code
            default: out.unicodeScalars.append(c)
            }
        }
        return out + "\""
    }
}
