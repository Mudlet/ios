import MudletCore

/// Which of a game's settings let a refused certificate through, as the Security page of Mudlet's preferences has
/// them: an expired one, a self-signed one, or, for any other error, only "Ignore all certificate errors", which the
/// certificate question never turns on.
enum CertificateTrust {
    static let acceptExpired = "sslIgnoreExpired"
    static let acceptSelfSigned = "sslIgnoreSelfSigned"

    /// The settings to turn on for `certificate`, none when only ignoring every error would let it through
    static func settings(for certificate: RefusedCertificate) -> [String] {
        guard !certificate.others else { return [] }
        return (certificate.expired ? [acceptExpired] : []) + (certificate.selfSigned ? [acceptSelfSigned] : [])
    }
}
