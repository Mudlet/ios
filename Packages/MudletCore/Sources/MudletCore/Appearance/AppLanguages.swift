import Foundation

/// A language the app can be shown in: its BCP 47 `tag` and its `name` in that language, as the language list shows it.
public struct AppLanguageChoice: Sendable, Hashable, Identifiable {
    public let tag: String
    public let name: String

    public var id: String { tag }

    public init(tag: String, name: String) {
        self.tag = tag
        self.name = name
    }
}

/// The languages the app is translated into, as Android's `ui/settings/AppLanguages.kt` lists them. On iOS they are the
/// bundle's localizations, the same list the system's per-app language setting offers, so the two match by themselves.
public enum AppLanguages {
    /// Each of `tags` once, named in its own language, in the order of those names: only the language ("Deutsch"),
    /// unless another tag is the same language too ("português (Brasil)", "português (Portugal)"). Xcode's "Base" is
    /// no language and is left out.
    public static func choices(_ tags: [String]) -> [AppLanguageChoice] {
        var seen = Set<String>()
        let kept = tags.filter { $0 != "Base" && seen.insert($0.lowercased()).inserted }
        let languages = kept.map { Locale(identifier: $0).language.languageCode?.identifier ?? $0 }
        let shared = Dictionary(languages.map { ($0, 1) }, uniquingKeysWith: +)
        let named = zip(kept, languages).map { tag, language in
            let locale = Locale(identifier: tag)
            let name =
                shared[language, default: 0] > 1
                ? locale.localizedString(forIdentifier: tag) : locale.localizedString(forLanguageCode: language)
            // A language Foundation has no name for is shown by its tag
            guard let name, !name.isEmpty, name != language else { return AppLanguageChoice(tag: tag, name: tag) }
            return AppLanguageChoice(tag: tag, name: name.prefix(1).uppercased(with: locale) + name.dropFirst())
        }
        let root = Locale(identifier: "")
        return named.sorted { $0.name.compare($1.name, locale: root) == .orderedAscending }
    }

    /// `tag`'s entry in `choices`, or one of its own for a language they lack, named beside theirs, so a language the
    /// system shows the app in that the list has not caught up with is still named.
    public static func choice(of tag: String, in choices: [AppLanguageChoice]) -> AppLanguageChoice {
        if let listed = choices.first(where: { $0.tag.caseInsensitiveCompare(tag) == .orderedSame }) { return listed }
        let all = Self.choices(choices.map(\.tag) + [tag])
        return all.first { $0.tag == tag } ?? AppLanguageChoice(tag: tag, name: tag)
    }
}
