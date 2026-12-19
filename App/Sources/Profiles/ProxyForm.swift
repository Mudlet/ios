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

    /// A number pad types the locale's digits, which Int(_:) does not read
    static func port(_ text: String, locale: Locale = .autoupdatingCurrent) -> Int? {
        let typed = text.trimmingCharacters(in: .whitespaces)
        if typed.isEmpty { return 0 }
        let number = Int(typed) ?? (try? IntegerFormatStyle<Int>(locale: locale).parseStrategy.parse(typed))
        guard let number, (1...65535).contains(number) else { return nil }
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
