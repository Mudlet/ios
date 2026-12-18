/// What a callout's player has done with it, kept across sessions: the player's data.
public protocol CalloutStore: AnyObject {
    func dismissed(_ id: String) -> Bool

    func dismiss(_ id: String)

    func appearances(_ id: String) -> Int

    func setAppearances(_ id: String, _ count: Int)
}

/// Desktop Mudlet's rules for its feature callouts (TFeatureCallout.cpp), by the callout's stable String id: one shows
/// until the player engages with it (dismiss), at most maximumAppearances times across sessions, each once a session
/// and at most maximumPerSession different ones a session, so several new features do not gang up on the player. This
/// object is one session; one at a time shows (showing).
public final class CalloutRules {
    private let store: any CalloutStore
    private var thisSession = Set<String>()

    /// The callout on the screen, or nil.
    public private(set) var showing: String?

    public init(store: any CalloutStore) {
        self.store = store
    }

    /// Whether id may appear now.
    public func due(_ id: String) -> Bool {
        showing == nil && !store.dismissed(id) && store.appearances(id) < Self.maximumAppearances &&
            !thisSession.contains(id) && thisSession.count < Self.maximumPerSession
    }

    /// id appears, if it is due: an appearance is spent only once it is on the screen, as desktop's is.
    @discardableResult
    public func appear(_ id: String) -> Bool {
        if !due(id) { return false }
        thisSession.insert(id)
        store.setAppearances(id, store.appearances(id) + 1)
        showing = id
        return true
    }

    /// id has left the screen, dismissed or not.
    public func gone(_ id: String) {
        if showing == id { showing = nil }
    }

    /// The player engaged with id: its Got it, its anchor, or the feature reached another way. It never shows again.
    public func dismiss(_ id: String) {
        if !store.dismissed(id) { store.dismiss(id) }
    }

    public func dismissed(_ id: String) -> Bool { store.dismissed(id) }

    /// Desktop's maximumAppearances: a callout the player keeps ignoring stops
    public static let maximumAppearances = 5

    /// Desktop's maximumPerSession
    public static let maximumPerSession = 2
}
