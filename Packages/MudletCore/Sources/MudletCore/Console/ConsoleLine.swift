/// A line of the main console as IFrontend.line sent it. time: when the game's text came or the profile wrote it, in
/// milliseconds since the epoch; 0 where none is known. lineId: the engine's number for the line, which lineUpdated
/// names; 0 for a line not the engine's. deleted: a script deleted it, and it is drawn as nothing, though it keeps its
/// place so the lines after it keep their numbers.
public struct ConsoleLine: Sendable, Hashable {
    public var text: String
    public var runs: [ColorRun]
    public var isPrompt: Bool
    public var time: Int64
    public var lineId: Int64
    public var deleted: Bool

    public init(text: String, runs: [ColorRun] = [], isPrompt: Bool = false, time: Int64 = 0, lineId: Int64 = 0, deleted: Bool = false) {
        self.text = text
        self.runs = runs
        self.isPrompt = isPrompt
        self.time = time
        self.lineId = lineId
        self.deleted = deleted
    }

    /// The line as update makes it: its new text, runs and prompt, or nothing where it was deleted, keeping its time
    /// and lineId
    public func updated(_ update: LineUpdated) -> ConsoleLine {
        update.deleted
            ? ConsoleLine(text: "", time: time, lineId: lineId, deleted: true)
            : ConsoleLine(text: update.text, runs: update.runs, isPrompt: update.isPrompt, time: time, lineId: lineId)
    }
}

/// A script changed or deleted the line of lineId, as IFrontend.lineUpdated says
public struct LineUpdated: Sendable, Hashable {
    public var lineId: Int64
    public var text: String
    public var runs: [ColorRun]
    public var isPrompt: Bool
    public var deleted: Bool

    public init(lineId: Int64, text: String = "", runs: [ColorRun] = [], isPrompt: Bool = false, deleted: Bool = false) {
        self.lineId = lineId
        self.text = text
        self.runs = runs
        self.isPrompt = isPrompt
        self.deleted = deleted
    }
}
