import Foundation
import MudletCore

/// The settings' search, as Android's: a row is found when each word of the query is part of one of its texts,
/// whatever their case and accents, so "voice" finds "VoiceOver", "couleur" finds "Couleurs", "écran" finds "ecran".
enum SettingsSearch {
    static func matches(_ query: String, _ texts: [String]) -> Bool {
        let words = fold(query).split { $0.isWhitespace || $0 == "," }
        guard !words.isEmpty else { return false }
        let folded = texts.map(fold)
        return words.allSatisfy { word in folded.contains { $0.contains(word) } }
    }

    /// What search looks in for `row`: its label, hint and keywords, its page's title, so "accessibility" lists that
    /// page's rows, and its options' labels.
    static func texts(of row: SettingsRow) -> [String] {
        var resources = [SettingsText.title(row.page)]
        resources += [SettingsText.label(row.id), SettingsText.hint(row.id), SettingsText.keywords(row.id)]
            .compactMap { $0 }
        switch row.kind {
        case .choice(let setting):
            for choice in setting.choiceValues {
                resources += [SettingsText.choiceLabel(row.id, choice), SettingsText.choiceHint(row.id, choice)]
                    .compactMap { $0 }
            }
        case .pick(_, let choices):
            resources += choices.compactMap(SettingsText.encoding)
        default:
            break
        }
        var texts = resources.map { String(localized: $0) }
        // Each by its own name and by its name in the app's language, as a player may search either
        if case .appLanguage = row.kind, false {
            texts += AppLanguageList.languages.flatMap { language in
                [language.name, Locale.current.localizedString(forIdentifier: language.tag)].compactMap(\.self)
            }
        }
        return texts
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).lowercased()
    }
}
