import Testing

@testable import Mudlet

struct LocalizationTests {
    @Test func theCatalogIsBuiltIntoTheApp() {
        #expect(String(localized: .profilesTitle) == "Profiles")
    }
}
