/// The words the movement pad sends, as the profile's generic mapper sends a speedwalk's steps:
/// `map.configs.lang_dirs[way]` while `map.configs.use_translation` is true, so a game in Swedish is sent `ö` for east
/// once `map language swedish`, or the mapper itself on SvenskMUD, has set them, and the way's English otherwise. The
/// words are the player's data, so nothing here logs them.
public enum MapperDirections {
    public static let configs = [VariableKey(name: "map", type: .string), VariableKey(name: "configs", type: .string)]
    public static let langDirs = configs + [VariableKey(name: "lang_dirs", type: .string)]

    private static let useTranslation = VariableKey(name: "use_translation", type: .string)

    /// The word to send for way, a key of the mapper's `lang_dirs` as MovementKey.command is. Read at each tap rather
    /// than kept, as the mapper can change them at any line from the game. A table the engine will not list, as for a
    /// profile without the generic mapper, or a `lang_dirs` that is still the very table of `map.defaults`, gives the
    /// way itself.
    @MainActor
    public static func word(_ way: String, engine: any IEngine) -> String {
        let configs = try? engine.variables(configs, showHidden: true).variables
        let langDirs = try? engine.variables(langDirs, showHidden: true).variables
        return word(way, configs: configs, langDirs: langDirs)
    }

    /// What the mapper's speedwalk sends for way, given the members of `map.configs`, configs, and of its `lang_dirs`,
    /// langDirs, each nil where the engine had none: `lang_dirs[way]` if `use_translation` is true and it is a string
    /// with more than spaces in it, else way.
    public static func word(_ way: String, configs: [Variable]?, langDirs: [Variable]?) -> String {
        let translating = (configs ?? []).contains { $0.key == useTranslation && $0.type == .boolean && $0.value == "true" }
        guard translating, let word = (langDirs ?? []).first(where: { $0.key == VariableKey(name: way, type: .string) }) else { return way }
        return word.type == .string && !word.value.allSatisfy(\.isWhitespace) ? word.value : way
    }
}
