import MudletCore
import Testing

struct CertificateFactsTests {
    private func keys(_ certificate: RefusedCertificate) -> [String] {
        certificate.switches.map(\.key)
    }

    @Test func eachErrorNamesTheSwitchThatLetsItThrough() {
        #expect(keys(RefusedCertificate(expired: true)) == ["sslIgnoreExpired"])
        #expect(keys(RefusedCertificate(selfSigned: true)) == ["sslIgnoreSelfSigned"])
        let both = RefusedCertificate(expired: true, selfSigned: true)
        #expect(keys(both) == ["sslIgnoreExpired", "sslIgnoreSelfSigned"])
    }

    @Test func anyOtherErrorNamesNone() {
        #expect(keys(RefusedCertificate(expired: true, selfSigned: true, others: true)).isEmpty)
        #expect(keys(RefusedCertificate(others: true)).isEmpty)
        #expect(keys(RefusedCertificate()).isEmpty)
    }

    @Test func gameSettingsOpenAtIgnoreAllOnlyForACertificateNoNarrowerSwitchLetsThrough() {
        let row = RefusedCertificate(expired: true, others: true).settingsRow
        #expect(row?.id == "sslIgnoreAll")
        #expect(row?.page == .security)
        #expect(RefusedCertificate(others: true).settingsRow?.id == "sslIgnoreAll")
        #expect(RefusedCertificate(expired: true).settingsRow == nil)
        #expect(RefusedCertificate(selfSigned: true).settingsRow == nil)
        #expect(RefusedCertificate().settingsRow == nil, "as Android's: only for an error no narrower switch names")
    }
}
