import Foundation
import MudletCore
import Testing

// The licence list: SPDX expressions' identifiers, the texts' paragraphs, and the components in order
@Suite struct LicencesTests {
    @Test func licenceIdsAreTheIdentifiersOfAnSpdxExpression() {
        #expect(Licences.licenceIds("MIT") == ["MIT"])
        #expect(Licences.licenceIds("Apache-2.0 WITH LLVM-exception") == ["Apache-2.0", "LLVM-exception"])
        #expect(
            Licences.licenceIds("(MPL-1.1 OR GPL-2.0-or-later) OR LGPL-2.1-or-later") == [
                "MPL-1.1", "GPL-2.0-or-later", "LGPL-2.1-or-later",
            ])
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
        let packages = #"{"components": [{"id": "spm:x", "name": "x", "version": "1", "licence": "Apache-2.0"}]}"#
        let components = try Licences.parse([(nil, Data(notices.utf8)), (.ios, Data(packages.utf8))])
        #expect(components.map(\.id) == ["m", "a", "b", "spm:x"])
        #expect(components[0].texts == ["GPL-2.0-or-later", "GPL-3.0-only"])
        #expect(components[1].texts == ["Apache-2.0", "LLVM-exception"])
        #expect(components[3].group == .ios)
        #expect(components[3].version == "1")
    }

    @Test func parseRefusesAComponentWithoutALicenceOrGroupOrListedTwice() {
        #expect(throws: Licences.Malformed.self) {
            try Licences.parse([(nil, Data(#"{"components": [{"id": "x", "group": "app", "name": "X"}]}"#.utf8))])
        }
        #expect(throws: Licences.Malformed.self) {
            try Licences.parse([(nil, Data(#"{"components": [{"id": "x", "name": "X", "licence": "MIT"}]}"#.utf8))])
        }
        #expect(throws: Licences.Malformed.self) {
            try Licences.parse([(nil, Data("[]".utf8))])
        }
        let qt = Data(#"{"components": [{"id": "qt", "group": "app", "name": "Qt", "licence": "LGPL-3.0-only"}]}"#.utf8)
        #expect(throws: Licences.Malformed(description: "qt is listed twice")) {
            try Licences.parse([(nil, qt), (.qt, qt)])
        }
    }
}
