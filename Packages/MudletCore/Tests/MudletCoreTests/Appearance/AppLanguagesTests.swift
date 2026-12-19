import MudletCore
import Testing

// The language list: how each language the app ships is named in itself, and in what order, as Android's
@Suite struct AppLanguagesTests {
    func names(_ tags: [String]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: AppLanguages.choices(tags).map { ($0.tag, $0.name) })
    }

    @Test func eachIsNamedInItselfByLanguageAloneCapitalised() {
        #expect(
            names(["en", "de-DE", "fr-FR", "he-IL"])
                == ["en": "English", "de-DE": "Deutsch", "fr-FR": "Français", "he-IL": "עברית"])
    }

    @Test func twoOfOneLanguageAreToldApartByTheirRegions() {
        let named = names(["en", "pt-BR", "pt-PT"])
        #expect(named["pt-BR"] == "Português (Brasil)")
        #expect(named["pt-PT"] == "Português (Portugal)")
        #expect(named["en"] == "English")
    }

    @Test func theyAreInTheOrderOfTheirNames() {
        #expect(AppLanguages.choices(["fr", "en", "de"]).map(\.name) == ["Deutsch", "English", "Français"])
    }

    @Test func aLanguageWithNoNameShowsItsTag() {
        #expect(AppLanguages.choices(["qaa"]).map(\.name) == ["qaa"])
    }

    // Bundle.localizations has Xcode's Base, and can have a language twice in two cases
    @Test func xcodesBaseIsNoLanguageAndEachIsListedOnce() {
        #expect(AppLanguages.choices(["Base", "en", "de", "DE"]).map(\.tag) == ["de", "en"])
    }

    @Test func theLanguageShownIsNamedFromTheList() {
        let choices = AppLanguages.choices(["en", "de"])
        #expect(AppLanguages.choice(of: "DE", in: choices) == AppLanguageChoice(tag: "de", name: "Deutsch"))
    }

    // As a pseudolanguage is: named beside the list's, so en-XA is not a second "English"
    @Test func oneTheListLacksIsNamedBesideIt() {
        let choices = AppLanguages.choices(["en", "de"])
        #expect(AppLanguages.choice(of: "en-XA", in: choices).name != "English")
        #expect(AppLanguages.choice(of: "en-XA", in: choices).tag == "en-XA")
    }
}
