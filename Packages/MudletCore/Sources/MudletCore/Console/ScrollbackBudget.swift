/// The most lines a console keeps on this device: what "use maximum lines possible" gives a game's main console, and
/// what a bigger scrollback length is clipped to (the engine's `MUDLET_SCROLLBACK_MAX_LINES`). Desktop Mudlet figures it
/// from four fifths of the machine's memory, for each profile, which on a phone is millions of lines: the system ends
/// the app long before those are kept.
///
/// Here a sixteenth of the device's memory, a thirty-second on a low-RAM one, holds the scrollback of all the games
/// the engine can have open at once, at Mudlet's own estimate of a line, as on Android. From the device's total
/// (`ProcessInfo.physicalMemory`), as the engine keeps its lines in native memory.
public enum ScrollbackBudget {
    /// Mudlet's estimate of a line in `TBuffer::getMaxBufferSize()`: a 16-byte `TChar` for each of 100 columns
    public static let bytesPerLine: Int64 = 1600

    /// The games the engine opens at once, as Android's `ControlBridge::maxOpenProfiles`
    public static let games = 4

    /// The least it gives, and the least the game screen keeps (`ScrollbackTrim`), on any device: what Android's screen
    /// kept before it followed the scrollback length
    public static let least = 2000

    /// For a device with totalMemBytes, in whole thousands. iOS marks no device as low-RAM, so the app passes false.
    public static func maxLines(totalMemBytes: Int64, lowRamDevice: Bool) -> Int {
        let share: Int64 = lowRamDevice ? 32 : 16
        let lines = totalMemBytes / share / Int64(games) / bytesPerLine / 1000 * 1000
        return Int(min(max(lines, Int64(least)), Int64(Int32.max) / 1000 * 1000))
    }
}
