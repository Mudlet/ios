import Foundation

// What the Recipes design's cards say of an item, apart from the words: Android's whenLines and thenLines in
// ui/scripts/designs/Recipes.kt, which the app puts in the player's language.

/// A line of a card's "When": when its item runs
public enum RecipeWhen: Sendable, Hashable {
    /// One of a trigger's patterns
    case pattern(TriggerPattern)
    /// How many of a trigger's patterns the card leaves out
    case morePatterns(Int)
    /// A trigger with no pattern, or an alias with none
    case nothing
    /// What an alias matches
    case alias(String)
    /// A script with no event handlers, which runs as the profile loads
    case loading
    /// A script's event handlers
    case events([String])
    /// A timer's time, as the engine's summary writes it, and whether it is an offset timer
    case timer(String, offset: Bool)
    /// A key binding's key and the keys held with it, which the app names
    case key(ScriptItemDetails.Key)
    case click
    case pushDown
}

/// A line of a card's "Then": what its item does once it runs
public enum RecipeThen: Sendable, Hashable {
    case send(String)
    /// What a push-down button sends as it is released
    case sendUp(String)
    /// Runs Lua of that many lines
    case lua(lines: Int)
    case nothing
}

public enum RecipeCard {
    /// The most patterns a card shows before it says how many more there are
    public static let patterns = 2

    /// When item runs, in lines: a trigger's first patterns, what an alias matches, a script's events, a timer's time
    /// (summary, the engine's for the item as listed), a key's keys, how a button is pressed
    public static func when(_ item: ScriptItem, summary: String) -> [RecipeWhen] {
        switch item.details {
        case .trigger(let trigger):
            let patterns = trigger.patterns
            if patterns.isEmpty { return [.nothing] }
            let shown = patterns.prefix(Self.patterns).map(RecipeWhen.pattern)
            let more = patterns.count - shown.count
            return more > 0 ? shown + [.morePatterns(more)] : shown
        case .alias(let alias): return [alias.pattern.isEmpty ? .nothing : .alias(alias.pattern)]
        case .script(let script): return [script.eventHandlers.isEmpty ? .loading : .events(script.eventHandlers)]
        case .timer(let timer): return [.timer(summary, offset: timer.offset)]
        case .key(let key): return [.key(key)]
        case .button(let button): return [button.pushDown ? .pushDown : .click]
        }
    }

    /// What item does once it runs, in lines: what it sends, and that it runs its Lua
    public static func then(_ item: ScriptItem) -> [RecipeThen] {
        var lines: [RecipeThen] = []
        let command =
            switch item.details {
            case .trigger(let trigger): trigger.command
            case .alias(let alias): alias.command
            case .script: ""
            case .timer(let timer): timer.command
            case .key(let key): key.command
            case .button(let button): button.commandDown
            }
        if !command.isEmpty { lines.append(.send(command)) }
        if case .button(let button) = item.details, button.pushDown, !button.commandUp.isEmpty {
            lines.append(.sendUp(button.commandUp))
        }
        let lua = item.script.trimmingCharacters(in: .whitespacesAndNewlines)
        if !lua.isEmpty { lines.append(.lua(lines: LuaEditing.lineCount(lua))) }
        return lines.isEmpty ? [.nothing] : lines
    }
}
