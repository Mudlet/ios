import Testing
@testable import MudletCore

@Suite struct ProfileNameTests {
    // The rules native/api/Profile.h gives, each refusal in its words
    @Test(arguments: ["Achaea", "My game (2)", "a.b_c-d#e&f", "Z 9"])
    func takesMudletsNames(_ name: String) {
        #expect(Profile.newNameProblem(name) == "")
    }

    @Test func refusesNoName() {
        #expect(Profile.newNameProblem("") == "a profile needs a name")
        #expect(Profile.newNameProblem("   ") == "a profile needs a name")
    }

    @Test(arguments: [" Achaea", "Achaea ", "Achaea\t"])
    func refusesSpaceAround(_ name: String) {
        #expect(Profile.newNameProblem(name) == "a profile name cannot start or end with a space")
    }

    @Test(arguments: ["Café", "a/b", "a:b", "ga\\me", "名前"])
    func refusesOtherCharacters(_ name: String) {
        #expect(Profile.newNameProblem(name) == "a profile name can have only the letters A to Z, digits, spaces and . _ ( ) - # &")
    }

    @Test(arguments: [".", "a..b", ".."])
    func refusesDots(_ name: String) {
        #expect(Profile.newNameProblem(name) == "a profile name cannot be \".\" or have \"..\" in it")
    }

    @Test func profileDefaultsAsTheCpp() {
        let profile = Profile()
        #expect(profile.port == 23)
        #expect(!profile.tls)
        #expect(!profile.autoReconnect)
    }
}

@Suite struct ValueTests {
    @Test func refusalCheckThrowsOnlyAReason() throws {
        try EngineRefusal.check("")
        #expect(throws: EngineRefusal("unknown")) { try EngineRefusal.check("unknown") }
    }

    @Test func rgbColoursCarryTheFlag() {
        #expect(ColorRun.rgb(0x112233) == 0x1112233)
        #expect(ColorRun.rgb(0x7FFFFFF) == 0x1FFFFFF)
        #expect(ColorRun().fg == -1 && ColorRun().bg == -1)
    }

    @Test func attributesAreTheCppBits() {
        #expect(TextAttributes.bold.rawValue == 1)
        #expect(TextAttributes.concealed.rawValue == 256)
        #expect(TextAttributes([.bold, .underline]).rawValue == 5)
    }

    @Test func emptySizesAreQtsEmpty() {
        #expect(Size.zero.isEmpty)
        #expect(Size(width: 10, height: 0).isEmpty)
        #expect(!Size(width: 1, height: 1).isEmpty)
        #expect(Rect(x: 5, y: 5, width: 2, height: 3).size == Size(width: 2, height: 3))
    }
}

@Test func scratchFailureToSeeCIRed() {
    #expect(1 == 2, "deliberate: this commit is dropped")
}
