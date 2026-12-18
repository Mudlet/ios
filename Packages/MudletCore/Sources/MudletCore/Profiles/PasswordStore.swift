import Foundation

#if canImport(Security)
    import Security
#endif

/// Secret text kept by an account name: the Keychain in the app, `MemorySecrets` in tests.
public protocol SecretItems: AnyObject {
    func secret(_ account: String) throws -> String?
    func setSecret(_ secret: String, for account: String) throws
    /// Nothing to remove is no error.
    func removeSecret(_ account: String) throws
    func accounts() throws -> [String]
}

/// Why a secret could not be read or kept: the Keychain's `OSStatus`, or none for a store with no such code.
public struct SecretItemsError: Error, Sendable, Hashable {
    public var status: Int32

    public init(status: Int32) {
        self.status = status
    }
}

/// `SecretItems` in memory, for tests and previews.
public final class MemorySecrets: SecretItems {
    public private(set) var items: [String: String] = [:]
    /// Each call throws this while set, as a locked Keychain would
    public var failing: SecretItemsError?

    public init() {}

    public func secret(_ account: String) throws -> String? {
        if let failing { throw failing }
        return items[account]
    }

    public func setSecret(_ secret: String, for account: String) throws {
        if let failing { throw failing }
        items[account] = secret
    }

    public func removeSecret(_ account: String) throws {
        if let failing { throw failing }
        items[account] = nil
    }

    public func accounts() throws -> [String] {
        if let failing { throw failing }
        return items.keys.sorted()
    }
}

/// The profiles' passwords, the game's and the proxy's, which the app gives the engine with each `openProfile` and the
/// engine never keeps, as Android's `PasswordStore`. Names match ignoring case, as the engine's do.
public final class PasswordStore {
    /// Which of a profile's passwords: the game's, or its proxy's (desktop Mudlet's "proxy" credential)
    public enum Kind: Sendable {
        case game, proxy

        // No name made in the app or Mudlet holds a colon (Profile.newNameProblem), so no game's account is a proxy's
        var prefix: String {
            switch self {
            case .game: ""
            case .proxy: "proxy:"
            }
        }
    }

    private let items: any SecretItems

    public init(items: any SecretItems) {
        self.items = items
    }

    /// The account a password is kept under, Android's key: a stored name
    public static func account(_ profile: String, _ kind: Kind = .game) -> String {
        kind.prefix + profile.lowercased()
    }

    public func has(_ profile: String, _ kind: Kind = .game) -> Bool {
        (try? items.secret(Self.account(profile, kind))) != nil
    }

    /// The stored password, or nil, as when the Keychain is locked before the device's first unlock.
    public func password(_ profile: String, _ kind: Kind = .game) -> String? {
        (try? items.secret(Self.account(profile, kind))) ?? nil
    }

    /// Every stored password, the proxies' too, for a problem report to take out of what it sends; nil if any of them
    /// cannot be read now.
    public func all() -> [String]? {
        guard let accounts = try? items.accounts() else { return nil }
        var all: [String] = []
        for account in accounts {
            guard let secret = (try? items.secret(account)) ?? nil else { return nil }
            all.append(secret)
        }
        return all
    }

    /// False if it could not be stored.
    @discardableResult
    public func set(_ profile: String, _ password: String, _ kind: Kind = .game) -> Bool {
        (try? items.setSecret(password, for: Self.account(profile, kind))) != nil
    }

    /// False if it could not be removed.
    @discardableResult
    public func forget(_ profile: String, _ kind: Kind = .game) -> Bool {
        (try? items.removeSecret(Self.account(profile, kind))) != nil
    }
}

#if canImport(Security)
    /// Generic passwords in the Keychain under one service. Kept on this device only, after its first unlock: a
    /// restored backup or a new phone does not carry them, as Android's leave them out, and a game reconnecting while
    /// the screen is locked can still read its password.
    public final class KeychainSecrets: SecretItems {
        /// The service the profiles' passwords are kept under: a stored name
        public static let profilesService = "org.mudlet.mudlet.profiles"

        private let service: String

        public init(service: String = KeychainSecrets.profilesService) {
            self.service = service
        }

        private func query(_ account: String? = nil) -> [String: Any] {
            var query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            ]
            if let account { query[kSecAttrAccount as String] = account }
            return query
        }

        public func secret(_ account: String) throws -> String? {
            var found: CFTypeRef?
            var search = query(account)
            search[kSecReturnData as String] = true
            let status = SecItemCopyMatching(search as CFDictionary, &found)
            if status == errSecItemNotFound { return nil }
            guard status == errSecSuccess, let data = found as? Data else { throw SecretItemsError(status: status) }
            return String(decoding: data, as: UTF8.self)
        }

        public func setSecret(_ secret: String, for account: String) throws {
            let values: [String: Any] = [
                kSecValueData as String: Data(secret.utf8),
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            ]
            var status = SecItemUpdate(query(account) as CFDictionary, values as CFDictionary)
            if status == errSecItemNotFound {
                status = SecItemAdd(query(account).merging(values) { $1 } as CFDictionary, nil)
            }
            guard status == errSecSuccess else { throw SecretItemsError(status: status) }
        }

        public func removeSecret(_ account: String) throws {
            let status = SecItemDelete(query(account) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw SecretItemsError(status: status)
            }
        }

        public func accounts() throws -> [String] {
            var found: CFTypeRef?
            var search = query()
            search[kSecReturnAttributes as String] = true
            search[kSecMatchLimit as String] = kSecMatchLimitAll
            let status = SecItemCopyMatching(search as CFDictionary, &found)
            if status == errSecItemNotFound { return [] }
            guard status == errSecSuccess, let items = found as? [[String: Any]] else {
                throw SecretItemsError(status: status)
            }
            return items.compactMap { $0[kSecAttrAccount as String] as? String }.sorted()
        }
    }
#endif
