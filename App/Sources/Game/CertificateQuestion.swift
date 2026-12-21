import MudletCore
import SwiftUI

/// The refused certificate as a sheet's item
struct IdentifiedCertificate: Identifiable {
    let certificate: RefusedCertificate
    var id: String { certificate.serial + certificate.issuedTo + certificate.errors.joined() }
}

/// Why a secure connection was refused: the certificate's names, expiry, serial number and Qt's reasons, in its
/// English. "Accept and connect" turns on the game's setting for each error and connects again; a certificate only
/// "Ignore all certificate errors" lets through gets no such button, so ignoring every error is never one tap away; one
/// with an error no narrower switch names gets "Game settings", which opens the game's settings at that switch
/// (`RefusedCertificate.settingsRow`).
struct CertificateQuestion: View {
    let certificate: RefusedCertificate
    /// Accepts it; the engine's refusal, or nil once done
    let accept: () -> String?
    /// Asks for the game's settings at the row given; the caller puts the question away
    let openSettings: (SettingsRow) -> Void
    let cancel: () -> Void

    @Environment(\.dismiss) private var dismiss
    /// Accepted or put away: the sheet's going then is no answer of its own
    @State private var answered = false
    /// Shown on the sheet, which stays to be answered again
    @State private var refusal: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    // Here, where it wraps: the bar holds its title to one line, which a long language's words outrun
                    Text(.certificateRefusedTitle)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text(.certificateRefusedText)
                    ForEach(certificate.errors, id: \.self) { error in
                        Text(verbatim: error)
                    }
                }
                Section {
                    Text(.certificateIssuedTo(certificate.issuedTo))
                    Text(.certificateIssuer(certificate.issuer))
                    if let expires = certificate.expires {
                        Text(.certificateExpires(expires.formatted(date: .long, time: .shortened)))
                    } else {
                        Text(.certificateExpires(String(localized: .certificateExpiryUnknown)))
                    }
                    Text(.certificateSerial(certificate.serial))
                        .textSelection(.enabled)
                }
                Section {
                    if certificate.switches.isEmpty {
                        Text(.certificateOnlyIgnoreAll)
                        if let row = certificate.settingsRow {
                            Button {
                                answered = true
                                openSettings(row)
                            } label: {
                                Text(.certificateOpenSettings)
                            }
                        }
                    } else {
                        if certificate.expired { Text(.certificateTurnsOnExpired) }
                        if certificate.selfSigned { Text(.certificateTurnsOnSelfSigned) }
                        Text(.certificateRisk)
                        Button {
                            refusal = accept()
                            if refusal == nil {
                                answered = true
                                dismiss()
                            }
                        } label: {
                            Text(.certificateAccept)
                        }
                    }
                }
            }
            .navigationTitle(Text(.certificateBarTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Shrunk rather than cut where a long language's words leave it less room than Cancel's: the bar's own
                // title cannot shrink. At most the size a bar's title grows to, which the bar's height holds
                ToolbarItem(placement: .principal) {
                    Text(.certificateBarTitle)
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .accessibilityShowsLargeContentViewer()
                        .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        answered = true
                        cancel()
                        dismiss()
                    } label: {
                        Text(.cancel)
                    }
                }
            }
        }
        .refusalAlert($refusal)
        // A swipe down puts it away, as Cancel does
        .onDisappear {
            if !answered { cancel() }
        }
    }
}
