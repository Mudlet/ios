/// What a colour setting is seen with in the colour dialog's preview, as Android's `seenWith`: `other`, the background
/// it is drawn on or, for a background (`isBackground`), the text drawn on it.
public struct ColourPreview: Sendable {
    public let other: Setting<Int>
    public let isBackground: Bool

    /// `setting`'s: the text's background for a text colour or an ANSI colour, the map's background for a map colour,
    /// and for a background, what is drawn most on it.
    public static func of(_ setting: Setting<Int>) -> ColourPreview {
        let map = Set(
            ([AppSetting.playerRoomOuterColour, AppSetting.playerRoomInnerColour] + AppSetting.mapColours).map(\.key))
        return switch setting.key {
        case AppSetting.backgroundColour.key: ColourPreview(other: AppSetting.foregroundColour, isBackground: true)
        case AppSetting.commandBackgroundColour.key:
            ColourPreview(other: AppSetting.commandForegroundColour, isBackground: true)
        case AppSetting.commandForegroundColour.key:
            ColourPreview(other: AppSetting.commandBackgroundColour, isBackground: false)
        case AppSetting.mapBackgroundColour.key: ColourPreview(other: AppSetting.mapLinkColour, isBackground: true)
        case let key where map.contains(key): ColourPreview(other: AppSetting.mapBackgroundColour, isBackground: false)
        default: ColourPreview(other: AppSetting.backgroundColour, isBackground: false)
        }
    }

    /// The text's and the background's colours of the preview, with `rgb` for the setting's and `otherRgb` for
    /// `other`'s.
    public func colours(rgb: Int, otherRgb: Int) -> (text: Int, background: Int) {
        isBackground ? (otherRgb, rgb) : (rgb, otherRgb)
    }
}
