// A refused certificate's facts for the prompt the app shows: Android's ui/CertificateFacts.kt

extension RefusedCertificate {
    /// The game's switches that would let this certificate through, which desktop Mudlet highlights beside its facts:
    /// none where it has others, as desktop never points at "Ignore all certificate errors".
    public var switches: [Setting<Bool>] {
        if others { return [] }
        return (expired ? [AppSetting.acceptExpiredCertificate] : [])
            + (selfSigned ? [AppSetting.acceptSelfSignedCertificate] : [])
    }
}
