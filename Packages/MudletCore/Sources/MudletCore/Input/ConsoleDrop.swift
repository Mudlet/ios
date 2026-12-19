/// What the game screen makes of things dragged onto the main console, as desktop Mudlet's `TConsole::dropEvent()`
/// takes a drop: each file raises `sysDropEvent`, and the drop's text `sysDropUrlEvent`, as desktop's `QUrl` takes
/// nearly any text for a link.
public enum ConsoleDrop {
    /// What one dragged item is to the console
    public enum Item: Sendable, Hashable { case file, link, text, ignored }

    /// An item by what it offers: a file's URL, another URL, text, data of some type, and a name of its own. A file
    /// dragged from another app often offers only its data and name, and a photo its data alone.
    public static func item(fileURL: Bool, url: Bool, text: Bool, data: Bool, named: Bool) -> Item {
        if fileURL { return .file }
        if url { return .link }
        // A text file is text too, but it has its name
        if text && !named { return .text }
        return data ? .file : .ignored
    }

    /// The drop's text, of the links and text dragged: the first, as desktop's drop carries one text and raises one
    /// sysDropUrlEvent for it whole, which lines joined would make one link of
    public static func text(_ texts: [String]) -> String { texts.first { !$0.isEmpty } ?? "" }

    /// A point in points as the nearest pixel, at perPoint pixels to the point
    public static func pixels(_ x: Double, _ y: Double, perPoint: Double) -> (x: Int, y: Int) {
        (Int((x * perPoint).rounded()), Int((y * perPoint).rounded()))
    }
}
