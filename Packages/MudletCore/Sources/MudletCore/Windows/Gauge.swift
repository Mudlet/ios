/// A Geyser gauge (Android's docs/phase-f.md, "Gauges"): the labels `<name>_back`, `<name>_front` and, if there,
/// `<name>_text` in one parent. value is read from the labels: the front's width against the back's, or its height in a
/// vertical gauge, from 0 to 1. It is what a screen reader is told when the back label has no accessible value, as from
/// a Mudlet without the patch or for a gauge drawn by hand.
public struct Gauge: Sendable, Hashable {
    public let name: String
    public let back: ScriptWindowInfo
    public let front: ScriptWindowInfo
    public let text: ScriptWindowInfo?
    public let value: Double

    public static let backSuffix = "_back"
    public static let frontSuffix = "_front"
    public static let textSuffix = "_text"

    /// The value as a whole percentage, as a screen reader says it
    // In Float, as Android has it: 29 of 200 is 14.5 there, which rounds up, and 14.49999 in Double
    public var percent: Int { Int((Float(value) * 100 + 0.5).rounded(.down)) }

    /// The gauge's three labels, by key
    public var parts: Set<WindowKey> {
        var parts: Set<WindowKey> = [back.key, front.key]
        if let text { parts.insert(text.key) }
        return parts
    }

    /// The gauges among windows, by their back label's name
    public static func of(_ windows: [ScriptWindowInfo]) -> [String: Gauge] {
        let labels = windows.filter { $0.kind == WindowKind.label }
        let byName = Dictionary(grouping: labels, by: \.name)
        var out: [String: Gauge] = [:]
        for back in labels {
            guard back.name.hasSuffix(backSuffix), back.shown else { continue }
            let name = String(back.name.dropLast(backSuffix.count))
            func sibling(_ suffix: String) -> ScriptWindowInfo? {
                byName[name + suffix]?.first { $0.parent == back.parent && $0.parentKind == back.parentKind }
            }
            guard let front = sibling(frontSuffix) else { continue }
            out[back.name] = Gauge(name: name, back: back, front: front, text: sibling(textSuffix), value: value(back, front))
        }
        return out
    }

    // A horizontal gauge's front is as high as its back, less the back's margins, and shorter across; a vertical one's
    // the other way round
    private static func value(_ back: ScriptWindowInfo, _ front: ScriptWindowInfo) -> Double {
        if !front.shown { return 0 }
        let b = back.geometry
        let f = front.geometry
        let vertical = b.width - f.width < b.height - f.height
        let (part, whole) = vertical ? (f.height, b.height) : (f.width, b.width)
        return whole > 0 ? min(max(Double(part) / Double(whole), 0), 1) : 0
    }
}
