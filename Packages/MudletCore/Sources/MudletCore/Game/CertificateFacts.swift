// A refused certificate's facts for the prompt the app shows: Android's ui/CertificateFacts.kt

extension RefusedCertificate {
    /// The game's switches that would let this certificate through, which desktop Mudlet highlights beside its facts:
    /// none where it has others, as desktop never highlights "Ignore all certificate errors" (`settingsRow` leads
    /// there).
    public var switches: [Setting<Bool>] {
        if others { return [] }
        return (expired ? [AppSetting.acceptExpiredCertificate] : [])
            + (selfSigned ? [AppSetting.acceptSelfSignedCertificate] : [])
    }

    /// Where the certificate question's "Game settings" opens the game's settings: "Ignore all certificate errors",
    /// for a certificate with an error no narrower switch names (`others`), as Android offers it; nil otherwise.
    public var settingsRow: SettingsRow? {
        others ? SettingsCatalogue.row(AppSetting.acceptAnyCertificate.key) : nil
    }
}
