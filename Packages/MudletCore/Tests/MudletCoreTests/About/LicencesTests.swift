import Testing
@testable import MudletCore

/// The licence data the About screen reads: the parser. The lists themselves are the app's, which has none yet.
struct LicencesTests {
    @Test func licenceIdsAreTheIdentifiersOfAnSpdxExpression() {
        #expect(Licences.licenceIds("MIT") == ["MIT"])
        #expect(Licences.licenceIds("Apache-2.0 WITH LLVM-exception") == ["Apache-2.0", "LLVM-exception"])
        #expect(Licences.licenceIds("(MPL-1.1 OR GPL-2.0-or-later) OR LGPL-2.1-or-later") == ["MPL-1.1", "GPL-2.0-or-later", "LGPL-2.1-or-later"])
    }

    @Test func paragraphsJoinHardLineBreaksAndSplitOnBlankLines() {
        let text = "First line\r\nof one paragraph.\n\n  \nSecond   \n  paragraph.\n\n\n"
        #expect(Licences.paragraphs(text) == ["First line of one paragraph.", "Second paragraph."])
    }

    @Test func parseOrdersTheComponentsByGroupThenName() throws {
        let notices = """
            {"components": [
                {"id": "b", "group": "native", "name": "beta", "licence": "MIT"},
                {"id": "m", "group": "app", "name": "Mudlet", "licence": "GPL-2.0-or-later", "texts": ["GPL-3.0-only"]},
                {"id": "a", "group": "native", "name": "Alpha", "licence": "Apache-2.0 WITH LLVM-exception"}
            ]}
            """
        let qt = #"{"components": [{"id": "qt:x", "name": "x", "version": "1", "licence": "Apache-2.0"}]}"#
        let components = try Licences.parse(["notices.json": notices, "qt-third-party.json": qt])
        #expect(components.map(\.id) == ["m", "a", "b", "qt:x"])
        #expect(components[0].texts == ["GPL-2.0-or-later", "GPL-3.0-only"])
        #expect(components[1].texts == ["Apache-2.0", "LLVM-exception"])
        #expect(components[3].group == .qt)
        #expect(components[3].version == "1")
        #expect(components[0].version == "")
    }

    @Test func aComponentsOwnTextStandsInForItsLicences() throws {
        let json = #"{"components": [{"id": "z", "group": "native", "name": "Z", "licence": "MIT AND ISC", "texts": ["More"], "ownText": true}]}"#
        #expect(try Licences.parse(["notices.json": json])[0].texts == ["z", "More"])
    }

    @Test func parseRefusesAComponentWithoutALicenceOrAHeading() {
        for component in [#"{"id": "x", "group": "app", "name": "X"}"#, #"{"id": "x", "group": "app", "name": "X", "licence": " "}"#,
                          #"{"id": "x", "group": "android", "name": "X", "licence": "MIT"}"#, #"{"id": "x", "name": "X", "licence": "MIT"}"#] {
            #expect(throws: LicencesError.self, "\(component)") { try Licences.parse(["notices.json": #"{"components": [\#(component)]}"#]) }
        }
        #expect(throws: LicencesError.self) { try Licences.parse(["notices.json": "[]"]) }
    }

    @Test func aTextIsInTheTextsFolder() {
        #expect(Licences.textPath("MIT") == "licences/texts/MIT.txt")
    }
}
