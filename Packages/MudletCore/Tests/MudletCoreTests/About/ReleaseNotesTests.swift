import Testing
@testable import MudletCore

/// The parser of the release notes the changelog shows
struct ReleaseNotesTests {
    @Test func eachVersionsSectionIsItsLinesUpToTheNextHeading_newestFirst() {
        let text = """
            # Release notes

            Intro text, not a release.

            ```text
            ## x.y.z

            - What a player will notice first.
            ```

            ## 1.1.0

            - Second release.
              - Indented.

            ## 1.0.0
            - First release.
            """
        #expect(
            ReleaseNotes.parse(text) == [
                ReleaseNotes(version: "1.1.0", lines: ["- Second release.", "- Indented."]),
                ReleaseNotes(version: "1.0.0", lines: ["- First release."]),
            ]
        )
    }

    @Test func aHeadingIsThreeNumbers_andLinesEndAsKotlinsDo() {
        let text = "## 2.0.0 \t\r\n- Windows.\r- Old Mac.\n## 2.0\n- Not a release.\n## 1.0.0-beta\n- Nor this."
        #expect(ReleaseNotes.parse(text) == [ReleaseNotes(version: "2.0.0", lines: ["- Windows.", "- Old Mac."])])
    }
}
