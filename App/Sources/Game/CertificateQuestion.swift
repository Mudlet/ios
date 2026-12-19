import MudletCore
import SwiftUI

/// The refused certificate as a sheet's item
struct IdentifiedCertificate: Identifiable {
    let certificate: RefusedCertificate
    var id: String { certificate.serial + certificate.issuedTo + certificate.errors.joined() }
}

/// Why a secure connection was refused: the certificate's names, expiry, serial number and Qt's reasons, in its
/// English. "Accept and connect" turns on the game's setting for each error and connects again; a certificate only
/// "Ignore all certificate errors" lets through gets no such button, so ignoring every error is never one tap away.
struct CertificateQuestion: View {
    let certificate: RefusedCertificate
    let accept: () -> Void
    let cancel: () -> Void

    @Environment(\.dismiss) private var dismiss

    private var acceptable: Bool { !CertificateTrust.settings(for: certificate).isEmpty }

    var body: some View {
        NavigationStack {
            List {
                Section {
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
                    if acceptable {
                        if certificate.expired { Text(.certificateTurnsOnExpired) }
                        if certificate.selfSigned { Text(.certificateTurnsOnSelfSigned) }
                        Text(.certificateRisk)
                        Button {
                            accept()
                            dismiss()
                        } label: {
                            Text(.certificateAccept)
                        }
                    } else {
                        Text(.certificateOnlyIgnoreAll)
                    }
                }
            }
            .navigationTitle(Text(.certificateRefusedTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        cancel()
                        dismiss()
                    } label: {
                        Text(.cancel)
                    }
                }
            }
        }
        .onDisappear(perform: cancel)
    }
}
