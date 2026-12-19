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
}
