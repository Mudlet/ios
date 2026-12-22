import MudletCore
import SwiftUI
import UIKit

/// Whose values a settings page shows and changes, as Android's `SettingsOwner`: the app's (`AppSettings`: its own
/// settings, and the game settings that games added in the app start with), or one open game's (`ProfileSettings`).
@MainActor
protocol SettingsOwner: SettingsValues, Sendable {
    /// The open game's name; nil for the app's values.
    var gameName: String? { get }

    func change<Value>(_ setting: Setting<Value>, to value: Value) throws(EngineRefusal)

    /// Puts `settings` back to what Mudlet starts a profile with, all at once.
    func resetToMudlets(_ settings: [Setting<Int>]) throws(EngineRefusal)

    /// Whether `action` can be done to it: the app's values have nothing to do it to.
    func offers(_ action: SettingsAction) -> Bool

    func perform(_ action: SettingsAction) throws(EngineRefusal)

    /// Reads its values again as they are to be shown: a script, or a control elsewhere in the app, may have changed
    /// them
    func reread()
}

extension AppSettings: SettingsOwner {
    var gameName: String? { nil }

    func change<Value>(_ setting: Setting<Value>, to value: Value) throws(EngineRefusal) {
        set(setting, value)
    }

    func resetToMudlets(_ settings: [Setting<Int>]) throws(EngineRefusal) {
        for setting in settings {
            setToMudletDefault(setting)
        }
    }

    func offers(_ action: SettingsAction) -> Bool { false }

    func perform(_ action: SettingsAction) throws(EngineRefusal) {}

    func reread() { refresh() }
}

extension ProfileSettings: SettingsOwner {
    var gameName: String? { name }

    func resetToMudlets(_ settings: [Setting<Int>]) throws(EngineRefusal) {
        try reset(settings.map { $0 as any AnySetting })
    }

    func offers(_ action: SettingsAction) -> Bool { true }

    func perform(_ action: SettingsAction) throws(EngineRefusal) {
        switch action {
        case .clearBorders: try resetToMudlets(AppSetting.borders)
        case .clearStoredMedia:
            clearStoredMedia(
                cleared: String(localized: .settingsClearMediaDone),
                failed: { String(localized: .settingsClearMediaFailed($0)) })
        }
    }

    // Mudlet may refuse while the profile loads: the values read last stay
    func reread() { try? refresh() }
}

/// The bindings a settings row's controls change their owner's values through.
@MainActor
enum SettingsBinding {
    /// `setting`'s value of `owner`, read as the control asks for it; a change it refuses is handed to `refused`, and
    /// the control shows the value it keeps once the view that called `refused` redraws.
    static func value<Value>(
        _ setting: Setting<Value>, of owner: any SettingsOwner, refused: @escaping @MainActor (EngineRefusal) -> Void
    ) -> Binding<Value> {
        Binding(
            get: { owner.value(setting) },
            set: { change(setting, to: $0, of: owner, refused: refused) })
    }

    /// Changes `setting` of `owner` to `value`; returns whether it was kept, having handed a refusal to `refused`.
    @discardableResult
    static func change<Value>(
        _ setting: Setting<Value>, to value: Value, of owner: any SettingsOwner,
        refused: @MainActor (EngineRefusal) -> Void
    ) -> Bool {
        do throws(EngineRefusal) {
            try owner.change(setting, to: value)
            return true
        } catch {
            refused(error)
            return false
        }
    }

    static func colour(_ rgb: Int) -> Color {
        Color(
            .sRGB, red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255)
    }

    static func rgb(_ colour: Color) -> Int {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        _ = UIColor(colour).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func byte(_ component: CGFloat) -> Int { Int((min(max(component, 0), 1) * 255).rounded()) }
        return byte(red) << 16 | byte(green) << 8 | byte(blue)
    }
}
