/// Who follows a tapped link in a label's text. The engine does, as Mudlet's `TLabel::slot_linkActivated()` does, and
/// gives it the label's visited style where Mudlet's link styling restyles that link; a web link is the app's to open,
/// as the engine, a service, has no screen to open it from.
public enum LabelLink: Sendable, Hashable {
    /// `http:` and `https:`, opened in the browser
    case web(url: String)
    /// Anything else, href as the label's text gives it, which the engine follows with `followLabelLink`
    case engine(href: String)

    /// Who follows link, a label link's `href`
    public static func of(_ link: String) -> LabelLink {
        let scheme = scheme(link)
        return scheme == "http" || scheme == "https" ? .web(url: String(units: trimmed(link))) : .engine(href: link)
    }

    /// Whether it is an engine's `prompt:` link, whose text the engine puts on the input line, which then takes the
    /// focus, as Mudlet's command line does
    public var prompts: Bool {
        if case let .engine(href) = self { return Self.scheme(href) == "prompt" }
        return false
    }

    // A browser also drops the whitespace around an href before reading its scheme; Qt's whitespace (QChar::isSpace),
    // which is Kotlin's without U+001C to U+001F and with U+0085
    private static func trimmed(_ link: String) -> Units {
        KotlinText.trim(KotlinText.units(link)) { (KotlinText.isWhitespace($0) && !(0x1C...0x1F).contains($0)) || $0 == 0x85 }
    }

    /// The scheme of link, a label link's `href`, read as `TLabelModel::followLink()` reads it: before the first colon
    /// of the trimmed href, in lower case, and only where something comes before that colon; nil for none
    private static func scheme(_ link: String) -> String? {
        let href = trimmed(link)
        let colon = KotlinText.indexOf(href, u(":"))
        return colon > 0 ? String(units: KotlinText.lowercase(Array(href[..<colon]))) : nil
    }
}
