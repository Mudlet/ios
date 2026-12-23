/// A font the game's text can be drawn in, as `AppSetting.consoleFont` stores it. The ids are Android's
/// (`ui/ConsoleFonts.kt`), and stored names.
public enum ConsoleFontChoice: Sendable, Hashable, Identifiable {
    /// The device's own monospace.
    case device
    /// Mudlet's console fonts, which the app carries.
    case bitstreamVeraSansMono, ubuntuMono
    /// One the player added, by its id in `FontStore`.
    case added(String)

    private static let addedPrefix = "added:"

    /// Mudlet's two, in the order the list has them.
    public static let mudlets: [ConsoleFontChoice] = [.bitstreamVeraSansMono, .ubuntuMono]

    /// The choice stored as `id`, or nil for what no version of the app stored.
    public init?(id: String) {
        if let own = ([.device] + Self.mudlets).first(where: { $0.id == id }) {
            self = own
        } else if id.hasPrefix(Self.addedPrefix) {
            self = .added(String(id.dropFirst(Self.addedPrefix.count)))
        } else {
            return nil
        }
    }

    public var id: String {
        switch self {
        case .device: "device"
        case .bitstreamVeraSansMono: "bitstreamVeraSansMono"
        case .ubuntuMono: "ubuntuMono"
        case let .added(id): Self.addedPrefix + id
        }
    }

    /// The name one of Mudlet's fonts goes by, which is not translated and which its scripts and its engine know it by.
    public var mudletName: String? {
        switch self {
        case .bitstreamVeraSansMono: "Bitstream Vera Sans Mono"
        case .ubuntuMono: "Ubuntu Mono"
        case .device, .added: nil
        }
    }

    /// The font of Mudlet's a script's window in the family `name` is drawn in while `chosen` is the main console's;
    /// nil for one drawn in the nearest of the device's (`fontFamily`). Bitstream Vera Sans Mono is what the engine
    /// gives every window no script gave a font, for which the device's own monospace stands in until the player picks
    /// Vera.
    public static func forWindow(_ name: String, chosen: ConsoleFontChoice) -> ConsoleFontChoice? {
        guard let font = mudlets.first(where: { $0.mudletName?.lowercased() == name.lowercased() }) else { return nil }
        return font == .bitstreamVeraSansMono && chosen != .bitstreamVeraSansMono ? nil : font
    }
}
