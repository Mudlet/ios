import Foundation
import Testing

@testable import Mudlet

struct SpellingDictionaryTests {
    /// `MudletEngine` looks for it beside the program, and Mudlet for both files under the name of the dictionary a
    /// new profile uses.
    @Test(arguments: ["aff", "dic"]) func theAppCarriesTheDictionaryProfilesStartWith(_ kind: String) throws {
        let program = try #require(Bundle.main.executableURL).deletingLastPathComponent()
        let file = program.appending(path: "Dictionaries/en_US.\(kind)")
        let text = try String(contentsOf: file, encoding: .isoLatin1)
        #expect(text.contains(kind == "aff" ? "SET ISO8859-1" : "\nsword/"))
    }
}
