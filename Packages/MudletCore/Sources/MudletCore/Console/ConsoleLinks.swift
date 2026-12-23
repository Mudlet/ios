/// The characters start until end of a line, in UTF-16 units, which its runs mark as the link link
public struct LinkSpan: Sendable, Hashable {
    public var link: Int
    public var start: Int
    public var end: Int

    public init(link: Int, start: Int, end: Int) {
        self.link = link
        self.start = start
        self.end = end
    }
}

/// The game's links in a line of the main console, as the line's runs mark them and IEngine.link last said they look
public enum ConsoleLinks {
    /// The links of a line of length UTF-16 units, in order, as its runs mark them: runs of one link next to each
    /// other, as a change of colour within it makes, are one span. A run past the line's end is cut to it.
    public static func linkSpans(_ runs: [ColorRun], length: Int) -> [LinkSpan] {
        var spans: [LinkSpan] = []
        for run in runs {
            let start = min(max(run.start, 0), length)
            let end = min(max(run.start + run.length, start), length)
            if run.link <= 0 || start == end { continue }
            if let last = spans.last, last.link == run.link, last.end == start {
                spans[spans.count - 1].end = end
            } else {
                spans.append(LinkSpan(link: run.link, start: start, end: end))
            }
        }
        return spans
    }

    /// What a screen reader and a link's menu call the link drawn as text: its tool tip, or before IEngine.link
    /// answers, or with none, text
    public static func linkLabel(_ link: ConsoleLink?, text: String) -> String {
        if let tooltip = link.map({ KotlinText.trim($0.tooltip) }), !tooltip.isEmpty { return tooltip }
        return KotlinText.trim(text)
    }

    // The attributes a link's styles replaces; reverse and blink stay the run's
    static let linkStyles: TextAttributes = [.bold, .italic, .underline, .overline, .strikeOut]

    /// runs with each link painted as info says it is now: its fg, bg and styles over the run's own where given, and
    /// concealed where the game hides it. The runs as they were where no answer changes a run.
    public static func linkRuns(_ runs: [ColorRun], info: (Int) -> ConsoleLink?) -> [ColorRun] {
        var painted = runs
        for (i, run) in runs.enumerated() {
            guard run.link > 0, let link = info(run.link) else { continue }
            var attributes = run.attributes
            if let styles = link.styles {
                attributes = attributes.subtracting(linkStyles).union(styles.intersection(linkStyles))
            }
            if link.concealed { attributes.insert(.concealed) }
            let fg = link.fg ?? run.fg
            let bg = link.bg ?? run.bg
            // Written only where it changes, so a line with nothing new keeps sharing its runs' storage
            if fg != run.fg || bg != run.bg || attributes != run.attributes {
                painted[i].fg = fg
                painted[i].bg = bg
                painted[i].attributes = attributes
            }
        }
        return painted
    }

    /// text with the characters of each of its spans that info says the game conceals as blanks, as they are drawn
    public static func concealLinks(_ text: String, spans: [LinkSpan], info: (Int) -> ConsoleLink?) -> String {
        let hidden = spans.filter { info($0.link)?.concealed == true }
        if hidden.isEmpty { return text }
        var units = Array(text.utf16)
        for span in hidden {
            for i in span.start..<span.end { units[i] = 0x20 }
        }
        return String(decoding: units, as: UTF16.self)
    }

    /// text with the characters of each run drawn concealed as blanks, for what reads it aloud: a link's the game
    /// conceals, once linkRuns has painted runs, and any other text's
    public static func concealed(_ text: String, runs: [ColorRun]) -> String {
        let hidden = runs.filter { $0.attributes.contains(.concealed) }
        if hidden.isEmpty { return text }
        var units = Array(text.utf16)
        for run in hidden {
            for i in units.indices.clamped(to: run.start..<max(run.start, run.start + run.length)) { units[i] = 0x20 }
        }
        return String(decoding: units, as: UTF16.self)
    }
}
