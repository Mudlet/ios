/// Why a link that sends a GMCP message sent nothing, as desktop Mudlet tells it in the game's window
/// (TConsoleModel::runLink())
public enum UnsentLink: Equatable, Sendable {
    /// GMCP is off in the game's settings
    case settingOff
    case notConnected
    /// The game did not turn GMCP on for this connection
    case gameWithoutGmcp

    /// The refusal of IEngine.followLink for one, THeadlessSession's LinkResult of the name
    public static let reason = "gmcpOff"

    /// The setting first, as desktop: connecting alone would not let the message through
    public init(setting: Bool, connected: Bool) {
        self = !setting ? .settingOff : connected ? .gameWithoutGmcp : .notConnected
    }
}
