import Testing
@testable import MudletCore

/// Android has no tests of its list: these hold what the profile setting relies on
struct ServerEncodingsTests {
    @Test func aNewProfilesEncodingIsAmongThem() {
        #expect(ServerEncodings.names.contains(ServerEncodings.default))
    }

    @Test func eachOnceInTheOrderMudletListsThem() {
        #expect(Set(ServerEncodings.names).count == ServerEncodings.names.count)
        #expect(ServerEncodings.names.count == 44)
        #expect(ServerEncodings.names.prefix(3) == ["ASCII", "UTF-8", "EUC-KR"])
        #expect(ServerEncodings.names.last == "WINDOWS-1258")
    }
}
