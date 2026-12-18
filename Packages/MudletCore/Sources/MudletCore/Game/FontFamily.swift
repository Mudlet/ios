/// The kinds of the device's fonts a family a script names is drawn in: consoles, labels, text boxes and buttons.
public enum FontFamily: Sendable, Hashable, CaseIterable {
    case monospace
    case sansSerif
    case serif
    case cursive
}

/// The nearest of the device's fonts to a family a script names, by words in the name; nil for none like it, the
/// caller's default then. Mono comes before sans, so Mudlet's own Bitstream Vera Sans Mono is monospace, and serif
/// (and slab) before Roboto and Ubuntu, so Roboto Serif and Roboto Slab are serif, and Roboto, Android's own, and
/// Ubuntu, a proportional font Mudlet bundles, sans serif.
public func fontFamily(_ name: String) -> FontFamily? {
    let n = Array(name.lowercased().utf16)
    func has(_ words: String...) -> Bool { words.contains { contains(n, Array($0.utf16)) } }
    if has("mono", "courier", "consol", "fixed") { return .monospace }
    if has("sans") { return .sansSerif }
    if has("serif", "slab", "times", "georgia") { return .serif }
    if has("roboto", "ubuntu") { return .sansSerif }
    if has("cursive", "comic", "script", "dancing", "coming soon") { return .cursive }
    return nil
}

// Kotlin's `in` on strings, which finds UTF-16 units where Swift's contains finds characters
private func contains(_ text: [UInt16], _ word: [UInt16]) -> Bool {
    guard word.count <= text.count else { return false }
    return (0...(text.count - word.count)).contains { text[$0..<($0 + word.count)].elementsEqual(word) }
}
