import Foundation

/// A game script's openUrl() and openWebPage(), as Android's `ui/game/ScriptRequests.kt` lets them through: a page
/// opens, in the app iOS gives the link to, only from the game's screen while the app is in front, as on the desktop,
/// where the player sees the window the script runs in; otherwise the script gets false, as for a page the desktop
/// could not open. Only web and mail links: a file link, another app's scheme or a game's own is refused. One page
/// opens each time the player comes back to the app, so a script in a loop opens one, not one per call. The link is
/// the script's: it is never logged. The app keeps one, and calls it on the main actor, as Android's is one object
/// called on the main thread: each copy would let a page of its own open.
public struct ScriptWebPages: Sendable {
    public static let schemes: Set<String> = ["http", "https", "mailto"]

    private var openedSinceResumed = false

    public init() {}

    /// The app came back to the front: the next page may open.
    public mutating func resumed() {
        openedSinceResumed = false
    }

    /// Whether the page at url opened: opener, nil while no game's screen shows in front, opens it and says
    /// whether it could.
    public mutating func open(_ url: URL, opener: ((URL) -> Bool)?) -> Bool {
        // A URL's scheme matches in any case, as RFC 3986 has it
        guard let scheme = url.scheme?.lowercased(), Self.schemes.contains(scheme), !openedSinceResumed,
            let opener
        else { return false }
        // Handed over with the scheme lower case, as Android's normalizeScheme() does: an app matches its scheme
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.scheme = scheme
        let opened = opener(parts?.url ?? url)
        if opened { openedSinceResumed = true }
        return opened
    }
}
