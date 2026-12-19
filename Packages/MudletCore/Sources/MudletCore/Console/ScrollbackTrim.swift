/// How many of a game's lines the game screen keeps for scrolling back and searching, and how it lets the oldest go,
/// as Android's `ProfileSession` (`maxLines`, `trimLines`): the game's scrollback length, from `ScrollbackBudget.least`
/// up to the most this device keeps, and with "Use maximum lines possible" that most.
public enum ScrollbackTrim {
    /// How many lines the screen lets pass its most before it drops the oldest, Android's `TRIM_BATCH`: dropping them
    /// moves the rest of the lines, so they go a few at a time rather than one with each new line
    public static let batch = 50

    /// The most lines the screen keeps for a game whose scrollback length is `length`, on a device that keeps
    /// `deviceMost` (`ScrollbackBudget.maxLines`)
    public static func maxLines(length: Int, useMost: Bool, deviceMost: Int) -> Int {
        max(useMost ? deviceMost : min(length, deviceMost), ScrollbackBudget.least)
    }

    /// How many of the oldest of `kept` lines the screen drops for a most of `most`: none until they pass it by more
    /// than `batch`, then down to `most`
    public static func excess(kept: Int, most: Int) -> Int {
        kept > most + batch ? kept - max(most, 0) : 0
    }
}

extension ProfileSettings {
    /// The most of this game's lines the game screen keeps: its scrollback length, as far as this device keeps lines
    public var screenLines: Int {
        ScrollbackTrim.maxLines(
            length: value(AppSetting.consoleBufferSize), useMost: value(AppSetting.useMaxConsoleBufferSize),
            deviceMost: AppSetting.mostLines)
    }
}
