import SwiftUI

/// A game's address as `host:port`, which VoiceOver reads as words
struct AddressText: View {
    let host: String
    let port: Int
    let tls: Bool
    /// Whether a secure connection is said in the text too, not to VoiceOver alone
    var saysSecure = false

    var body: some View {
        Group {
            if saysSecure && tls {
                Text(.listedGameAddressSecure(Self.unhyphenated(host), String(port)))
            } else {
                Text(verbatim: Self.unhyphenated("\(host):\(port)"))
            }
        }
        .accessibilityLabel(
            tls ? Text(.addressSpokenSecure(host, String(port))) : Text(.addressSpoken(host, String(port))))
    }

    /// `address` with a zero-width space between its characters, for drawing alone. iOS hyphenates a word longer than
    /// its line, and a hyphen in an address reads as part of it; with a place to break after each character it adds
    /// none. SwiftUI has no way to turn hyphenation off
    static func unhyphenated(_ address: String) -> String {
        address.map(String.init).joined(separator: "\u{200B}")
    }
}
