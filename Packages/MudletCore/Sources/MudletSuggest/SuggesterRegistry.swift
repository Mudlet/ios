import Foundation

/// One CommandSuggester per profile, so what one game taught never shows in another. The app loads each from, and
/// saves it to, that profile's private storage (CommandSuggester.load, CommandSuggester.save).
// Unchecked: suggesters is read and written under lock
public final class SuggesterRegistry: @unchecked Sendable {
    private let create: @Sendable (String) -> CommandSuggester
    private let lock = NSLock()
    private var suggesters: [String: CommandSuggester] = [:]

    public init(create: @escaping @Sendable (_ profile: String) -> CommandSuggester = { _ in CommandSuggester() }) {
        self.create = create
    }

    public func forProfile(_ profile: String) -> CommandSuggester {
        lock.withLock {
            if let suggester = suggesters[profile] { return suggester }
            let suggester = create(profile)
            suggesters[profile] = suggester
            return suggester
        }
    }

    /// Drops a profile's suggester, for a deleted profile; its saved file is the app's to delete
    public func remove(_ profile: String) {
        lock.withLock { suggesters[profile] = nil }
    }
}
