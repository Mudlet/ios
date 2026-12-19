import Foundation
import MudletCore

/// A game's proxy as the profile editor's fields hold it, the port as typed, read as Android's `ProxySettings.of`
/// reads them.
struct ProxyForm: Hashable {
    var use = false
    var host = ""
    /// Empty for none, as Mudlet keeps none as 0
    var port = ""
    var user = ""

    init() {}

    init(_ proxy: Proxy) {
        use = proxy.use
        host = proxy.host
        port = proxy.port == 0 ? "" : String(proxy.port)
        user = proxy.user
    }

    /// Whether the fields hold other than what Mudlet holds: one it holds that they would refuse, as one set on
    /// desktop, is no edit, so it stops nothing being saved until the player changes it
    func differs(from held: Proxy) -> Bool {
        self != ProxyForm(held)
    }

    /// The port typed: 0 for none, nil for what is no port
    var portNumber: Int? { Self.port(port) }

    static func port(_ text: String) -> Int? {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return 0 }
        guard let number = readPort(text), (1...65535).contains(number) else { return nil }
        return number
    }

    var hostMissing: Bool { use && host.trimmingCharacters(in: .whitespaces).isEmpty }

    var portWrong: Bool { portNumber == nil || (use && portNumber == 0) }

    /// The proxy typed, its host and user trimmed, or nil for one the engine would refuse
    var proxy: Proxy? {
        guard let portNumber, !hostMissing, !portWrong else { return nil }
        return Proxy(
            use: use, host: host.trimmingCharacters(in: .whitespaces), port: portNumber,
            user: user.trimmingCharacters(in: .whitespaces))
    }
}

/// A port as typed, in any script's decimal digits, as the region's keyboard gives them; nil for anything else. Read
/// digit by digit: a number parse takes the number at the start of "4000x" or "23.9" and drops the rest
func readPort(_ text: String) -> Int? {
    let scalars = text.trimmingCharacters(in: .whitespaces).unicodeScalars
    guard (1...5).contains(scalars.count) else { return nil }
    var port = 0
    for scalar in scalars {
        guard scalar.properties.numericType == .decimal, let digit = scalar.properties.numericValue else { return nil }
        port = port * 10 + Int(digit)
    }
    return port
}
