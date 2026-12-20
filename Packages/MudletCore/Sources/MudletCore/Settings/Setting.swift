import Foundation

/// Where the app's settings are kept: `UserDefaults` in the app, a `MemorySettingsStore` in tests. Values are property
/// list types, read back by the setting that wrote them.
public protocol SettingsStore: AnyObject {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
}

extension UserDefaults: SettingsStore {}

/// A `SettingsStore` in memory, for tests and previews.
public final class MemorySettingsStore: SettingsStore {
    public private(set) var values: [String: Any]

    public init(_ values: [String: Any] = [:]) {
        self.values = values
    }

    public func object(forKey key: String) -> Any? { values[key] }

    public func set(_ value: Any?, forKey key: String) {
        values[key] = value
    }
}

/// One of the app's settings, as Android's `Settings.Setting`: its stored name, its default, and, for one Mudlet keeps
/// with each profile (`isMudlet`), the `getConfig()` and `setConfig()` key it has there, which is the same name, and
/// what Mudlet starts a profile with.
public struct Setting<Value: Sendable & Equatable>: Sendable {
    public let key: String
    public let defaultValue: Value
    public let isMudlet: Bool
    public let mudletDefault: Value
    let normalise: @Sendable (Value) -> Value
    let decode: @Sendable (Any) -> Value?
    let encode: @Sendable (Value) -> Any
    let toMudlet: @Sendable (Value) -> Variant
    let fromMudlet: @Sendable (Variant) -> Value?

    /// What is stored, read back as this setting's value; the default when nothing, or nothing it can read, is.
    func read(_ store: any SettingsStore) -> Value {
        store.object(forKey: key).flatMap(decode).map(normalise) ?? defaultValue
    }

    func write(_ value: Value, to store: any SettingsStore) {
        store.set(encode(value), forKey: key)
    }

    /// The value as it is kept: within its range, a colour without alpha, a blank text as the default.
    public func normalised(_ value: Value) -> Value { normalise(value) }

    /// The value as Mudlet's `setConfig()` takes it and `getConfig()` gives it.
    public func mudletValue(_ value: Value) -> Variant { toMudlet(value) }

    /// What `getConfig()` gave, or nil for a value this setting cannot have.
    public func value(fromMudlet variant: Variant) -> Value? { fromMudlet(variant) }
}

/// A setting whatever its type, for lists of them.
public protocol AnySetting: Sendable {
    var key: String { get }
    var isMudlet: Bool { get }
    /// `mudletDefault` as Mudlet's `setConfig()` takes it.
    var mudletDefaultVariant: Variant { get }
    /// Whether `value`, this setting's, is other than what Mudlet starts a profile with.
    func differsFromMudlets(_ value: Any) -> Bool
    /// `value`, this setting's, as Mudlet's `setConfig()` takes it; nil for a value of another type.
    func mudletVariant(of value: Any) -> Variant?
    func readAny(_ store: any SettingsStore) -> any Sendable
}

extension Setting: AnySetting {
    public var mudletDefaultVariant: Variant { toMudlet(mudletDefault) }

    public func differsFromMudlets(_ value: Any) -> Bool {
        (value as? Value).map { $0 != mudletDefault } ?? false
    }

    public func mudletVariant(of value: Any) -> Variant? {
        (value as? Value).map(toMudlet)
    }

    public func readAny(_ store: any SettingsStore) -> any Sendable { read(store) }
}

/// The options of a setting with a few, as Android's enum constants. The raw value is the constant's name, which is
/// what is stored, so the cases' raw values are stored names.
public protocol SettingChoice: CaseIterable, RawRepresentable, Sendable, Equatable where RawValue == String {
    /// The string Mudlet's `setConfig()` takes for this option; for an option the app keeps alone, the raw value.
    var mudletValue: String { get }
    /// The options a player is offered, in their order: all of them but where the app has not got some yet.
    static var offered: [Self] { get }
    /// What the app does for this option, one of `offered`: the option itself where it is offered.
    var inUse: Self { get }
}

extension SettingChoice {
    public var mudletValue: String { rawValue }
    public static var offered: [Self] { Array(allCases) }
    public var inUse: Self { self }
}

extension Setting where Value == Bool {
    public static func bool(_ key: String, default value: Bool, mudlet: Bool = false, mudletDefault: Bool? = nil)
        -> Self
    {
        Setting(
            key: key, defaultValue: value, isMudlet: mudlet, mudletDefault: mudletDefault ?? value,
            normalise: { $0 },
            decode: { ($0 as? Bool) ?? ($0 as? NSNumber)?.boolValue },
            encode: { $0 },
            toMudlet: { .bool($0) },
            fromMudlet: { if case let .bool(b) = $0 { b } else { nil } }
        )
    }
}

extension Setting where Value == Int {
    /// A whole number within `range`: a value outside it is taken as the nearest end. Mudlet's Lua numbers are
    /// doubles, as `getConfig()` gives them.
    public static func int(
        _ key: String, default value: Int, range: ClosedRange<Int>, mudlet: Bool = false, mudletDefault: Int? = nil
    ) -> Self {
        Setting(
            key: key, defaultValue: value, isMudlet: mudlet, mudletDefault: mudletDefault ?? value,
            normalise: { $0.clamped(to: range) },
            decode: decodeInt,
            encode: { $0 },
            toMudlet: { .double(Double($0)) },
            fromMudlet: { mudletNumber($0).flatMap { $0.isFinite ? wholeNumber($0, within: range) : nil } }
        )
    }

    /// A map line's thickness from 1 to 11, as desktop Mudlet's preferences show it. Mudlet keeps 50 over it, which
    /// divides the pen's width, and the preferences turn it back by qRound(50 / size).
    public static func penSize(_ key: String) -> Self {
        let range = 1...11
        return Setting(
            key: key, defaultValue: 5, isMudlet: true, mudletDefault: 5,
            normalise: { $0.clamped(to: range) },
            decode: decodeInt,
            encode: { $0 },
            toMudlet: { .double(50.0 / Double($0)) },
            fromMudlet: { variant in
                guard let pen = mudletNumber(variant), pen.isFinite, pen > 0 else { return nil }
                return wholeNumber(50 / pen, within: range)
            }
        )
    }

    /// A colour as 0xRRGGBB, which Mudlet's `setConfig()` takes and `getConfig()` gives as "#rrggbb".
    public static func colour(_ key: String, default value: Int) -> Self {
        Setting(
            key: key, defaultValue: value, isMudlet: true, mudletDefault: value,
            normalise: { $0 & 0xFFFFFF },
            decode: decodeInt,
            encode: { $0 },
            toMudlet: { .string(colourName($0)) },
            fromMudlet: { if case let .string(name) = $0 { parseColourName(name) } else { nil } }
        )
    }
}

extension Setting where Value == String {
    /// Some text, such as one of Mudlet's names for an option of many; a blank one is taken as the default unless
    /// `blankAllowed`.
    public static func text(_ key: String, default value: String, mudlet: Bool = false, blankAllowed: Bool = false)
        -> Self
    {
        let isBlank: @Sendable (String) -> Bool = { $0.allSatisfy(\.isWhitespace) }
        return Setting(
            key: key, defaultValue: value, isMudlet: mudlet, mudletDefault: value,
            normalise: { blankAllowed || !isBlank($0) ? $0 : value },
            decode: { $0 as? String },
            encode: { $0 },
            toMudlet: { .string($0) },
            fromMudlet: { variant in
                guard case let .string(text) = variant, blankAllowed || !isBlank(text) else { return nil }
                return text
            }
        )
    }
}

extension Setting where Value: SettingChoice {
    /// One of the options, stored by its raw value; Mudlet's `setConfig()` takes each as its `mudletValue`.
    public static func choice(_ key: String, default value: Value, mudlet: Bool = false) -> Self {
        Setting(
            key: key, defaultValue: value, isMudlet: mudlet, mudletDefault: value,
            normalise: { $0 },
            decode: { ($0 as? String).flatMap(Value.init(rawValue:)) },
            encode: { $0.rawValue },
            toMudlet: { .string($0.mudletValue) },
            fromMudlet: { variant in
                guard case let .string(name) = variant else { return nil }
                return Value.allCases.first { $0.mudletValue == name }
            }
        )
    }
}

/// `rgb` as "#rrggbb".
public func colourName(_ rgb: Int) -> String {
    let hex = String(rgb & 0xFFFFFF, radix: 16)
    return "#" + String(repeating: "0", count: 6 - hex.count) + hex
}

/// "#rrggbb" (either case) as 0xRRGGBB, or nil for anything else.
public func parseColourName(_ name: String) -> Int? {
    let digits = name.utf8.dropFirst()
    guard name.utf8.first == UInt8(ascii: "#"), digits.count == 6,
        digits.allSatisfy({ ($0 >= 48 && $0 <= 57) || ($0 | 0x20 >= 97 && $0 | 0x20 <= 102) })
    else { return nil }
    return Int(String(name.dropFirst()), radix: 16)
}

// UserDefaults gives back an NSNumber for a number it stored; Swift's casts from one differ between Darwin and Linux
private func decodeInt(_ stored: Any) -> Int? {
    if let int = stored as? Int { return int }
    return (stored as? NSNumber)?.intValue
}

// Clamped before the conversion, which traps for a number past what an Int holds; a script may set any
private func wholeNumber(_ number: Double, within range: ClosedRange<Int>) -> Int? {
    guard !number.isNaN else { return nil }
    return Int(number.rounded().clamped(to: Double(range.lowerBound)...Double(range.upperBound)))
}

private func mudletNumber(_ variant: Variant) -> Double? {
    switch variant {
    case let .double(d): d
    case let .int(i): Double(i)
    default: nil
    }
}

extension Comparable {
    fileprivate func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
