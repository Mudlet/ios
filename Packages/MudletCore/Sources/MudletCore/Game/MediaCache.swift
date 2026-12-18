/// Desktop Mudlet's "Clear stored media" button (Preferences, Privacy and security) as Lua the app runs in the profile:
/// Mudlet's `purgeMediaCache()`, then the button's message in the main console, coloured as Mudlet's `postMessage()`
/// colours an `[  OK  ]` or `[ WARN ]` line, and its words without the bracketed prefix to screen readers, as the
/// settings page hides the console.
public enum MediaCache {
    // Stands for the reason in the failure message until the Lua puts Mudlet's in
    private static let reason: Character = "\u{0}"

    /// cleared is the message for a cache cleared; failed makes the one for a failure from the reason Mudlet gives,
    /// which it does not translate
    public static func clearLua(cleared: String, failed: (_ reason: String) -> String) -> String {
        let (okPrefix, okTail) = postMessageParts(cleared)
        let (warnPrefix, warnTail) = postMessageParts(failed(String(reason)))
        let q = ConsoleZoom.luaString
        // A translation may have left the reason out
        let failedTail: String
        if let at = warnTail.firstIndex(of: reason) {
            failedTail = "\(q(String(warnTail[..<at]))) .. tostring(reason) .. \(q(String(warnTail[warnTail.index(after: at)...])))"
        } else {
            failedTail = q(warnTail)
        }
        return """
            do
              local ok, reason = purgeMediaCache()
              local prefix, tail
              if ok then
                prefix, tail = \(q(okPrefix)), \(q(okTail))
                setFgColor(0, 160, 0)
              else
                prefix, tail = \(q(warnPrefix)), \(failedTail)
                setFgColor(0, 150, 190)
              end
              echo(prefix)
              if ok then setFgColor(190, 100, 50) else setFgColor(190, 150, 0) end
              echo(tail .. "\\n")
              resetFormat()
              announce(tail)
            end
            """
    }

    /// message split as Mudlet's `postMessage()` splits it to colour it: the prefix in brackets up to the hyphen and
    /// the spaces after it, then the rest. A message without one is all rest
    static func postMessageParts(_ message: String) -> (prefix: String, rest: String) {
        let units = Array(message.utf16)
        let space = UInt16(UInt8(ascii: " "))
        let open = units.firstIndex(of: UInt16(UInt8(ascii: "["))) ?? -1
        let close = units.firstIndex(of: UInt16(UInt8(ascii: "]"))) ?? -1
        let hyphen = units.indices.dropLast().first { units[$0] == UInt16(UInt8(ascii: "-")) && units[$0 + 1] == space } ?? -1
        if open < 0 || close <= 0 || close >= hyphen { return ("", message) }
        var end = hyphen + 1
        while end < units.count && units[end] == space { end += 1 }
        let split = message.utf16.index(message.utf16.startIndex, offsetBy: end)
        return (String(message[..<split]), String(message[split...]))
    }
}
