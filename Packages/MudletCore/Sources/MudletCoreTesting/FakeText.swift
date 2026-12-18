import MudletCore

/// A line of game text as IFrontend.line takes it, built from parts in their own colours, so a fake game's lines read
/// as text in code: `FakeText("You see ").plus("a dragon", fg: 1, attributes: .bold)`.
public struct FakeText: Sendable, Hashable, ExpressibleByStringLiteral {
    public private(set) var text: String
    public private(set) var runs: [ColorRun]

    public init(_ text: String = "", fg: Int = -1, bg: Int = -1, attributes: TextAttributes = [], link: Int = 0) {
        self.text = ""
        self.runs = []
        self = plus(text, fg: fg, bg: bg, attributes: attributes, link: link)
    }

    public init(stringLiteral value: String) {
        self.init(value)
    }

    /// This text with part after it; runs count UTF-16 code units, as QString's do
    public func plus(_ part: String, fg: Int = -1, bg: Int = -1, attributes: TextAttributes = [], link: Int = 0) -> FakeText {
        var result = self
        let length = part.utf16.count
        if length > 0 {
            result.runs.append(ColorRun(start: text.utf16.count, length: length, fg: fg, bg: bg, attributes: attributes, link: link))
            result.text += part
        }
        return result
    }
}
