import MudletCore
import SwiftUI

/// The refused certificate as a sheet's item
struct IdentifiedCertificate: Identifiable {
    let certificate: RefusedCertificate
    var id: String { certificate.serial + certificate.issuedTo + certificate.errors.joined() }
}

/// Qt's reasons for refusing the certificate, in its English
struct CertificateErrors: View {
    let certificate: RefusedCertificate

    var body: some View {
        ForEach(certificate.errors, id: \.self) { error in
            Text(verbatim: error)
        }
    }
}

/// Who a refused certificate was issued to and by, when it runs out and its serial number
struct CertificateFacts: View {
    let certificate: RefusedCertificate

    var body: some View {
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
    /// It comes unasked and takes a hardware keyboard from the game: an up arrow and Return, or an Escape, that the
    /// player meant for the line there would else answer what they had not read
    @State private var mayAnswer = !PadConditions.shared.typedWithKeyboard
    /// With VoiceOver the line keeps the keys but for Escape, and VoiceOver's own are how the buttons are reached
    private var buttonsAnswer: Bool { mayAnswer || voiceOver }
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var keys = ListKeys()
    @State private var cover = CoverProbe()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    // Here, where it wraps: the bar holds its title to one line, which a long language's words outrun
                    Text(.certificateRefusedTitle)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                        .listKeys(keys)
                    Text(.certificateRefusedText)
                    CertificateErrors(certificate: certificate)
                }
                Section {
                    CertificateFacts(certificate: certificate)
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
                            .disabled(!buttonsAnswer)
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
                        .disabled(!buttonsAnswer)
                    }
                } footer: {
                    // Under the button, for it not to move as this goes
                    if !buttonsAnswer, !certificate.switches.isEmpty || certificate.settingsRow != nil {
                        Text(.certificateWaits)
                    }
                }
            }
            .coverProbe(cover)
            .barTitle(Text(.certificateBarTitle), short: true)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        answered = true
                        cancel()
                        dismiss()
                    } label: {
                        Text(.cancel)
                    }
                    .keyboardShortcut(mayAnswer ? KeyboardShortcut.cancelAction : nil)
                }
            }
        }
        // Again for a keyboard that comes, or wakes, as the sheet shows
        .task(id: PadConditions.shared.typedWithKeyboard) {
            var quiet = 0
            var pressedBefore = 0
            var heldFor = 0
            // Until the player has typed nothing for a second and a half, as the sheet asks. A key let go of in another
            // app is told as held still, so one held is counted for five seconds at most.
            while !mayAnswer {
                let pressed = PadConditions.shared.keysPressed != pressedBefore
                pressedBefore = PadConditions.shared.keysPressed
                heldFor = PadConditions.shared.keyHeld && !pressed ? heldFor + 1 : 0
                quiet = pressed || (1..<50).contains(heldFor) ? 0 : quiet + 1
                if quiet > 15 { mayAnswer = true }
                guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
            }
            // Again and again, as the game's password prompt may come up and take them
            while PadConditions.shared.typedWithKeyboard {
                // Nor from the refusal's alert, nor from VoiceOver, as it is by now
                if !cover.covered, !UIAccessibility.isVoiceOverRunning { keys.take(unless: cover) }
                guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
            }
        }
        // iPadOS closes a sheet by Escape itself
        .interactiveDismissDisabled(!mayAnswer)
        .refusalAlert($refusal)
        // A swipe down puts it away, as Cancel does
        .onDisappear {
            if !answered { cancel() }
        }
    }
}
