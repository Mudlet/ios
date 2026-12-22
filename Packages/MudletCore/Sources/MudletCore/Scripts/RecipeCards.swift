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
    /// A timer's time, as the desktop editor writes it, and whether it is an offset timer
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

/// The parts of an item, each changed on a page of its own, in the order a new item is led through them
public enum RecipePart: Int, Sendable, Hashable, CaseIterable {
    case when, then, more

    /// The part Next goes to, nil after the last
    public var next: RecipePart? { RecipePart(rawValue: rawValue + 1) }
}

/// What a trigger's overview says of the options few triggers change, under its name
public enum RecipeOption: Sendable, Hashable {
    /// All its patterns have to match, or any one of them
    case matchAll, matchAny
    case everyOccurrence, onlyPassMatches, highlight, sound
}

public enum RecipeCard {
    /// The most patterns a card shows before it says how many more there are
    public static let patterns = 2

    /// The most lines of its Lua an item's overview shows before it says how many more there are
    public static let codeLines = 4

    /// The first lines of item's Lua, and how many more there are; none without Lua
    public static func code(_ item: ScriptItem) -> (lines: [String], more: Int) {
        let lua = item.script.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lua.isEmpty else { return ([], 0) }
        let lines = lua.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        return (Array(lines.prefix(codeLines)), max(lines.count - codeLines, 0))
    }

    /// Those of a trigger's options that are on, and with several patterns how many have to match
    public static func options(_ item: ScriptItem) -> [RecipeOption] {
        guard case .trigger(let trigger) = item.details else { return [] }
        var options: [RecipeOption] = []
        if trigger.patterns.count > 1 { options.append(trigger.lineDelta >= 0 ? .matchAll : .matchAny) }
        if trigger.matchAll { options.append(.everyOccurrence) }
        if trigger.filter { options.append(.onlyPassMatches) }
        if trigger.highlight { options.append(.highlight) }
        if trigger.sound { options.append(.sound) }
        return options
    }

    /// When item runs, in lines: a trigger's first patterns, what an alias matches, a script's events, a timer's time,
    /// a key's keys, how a button is pressed
    public static func when(_ item: ScriptItem) -> [RecipeWhen] {
        switch item.details {
        case .trigger(let trigger):
            let patterns = trigger.patterns
            if patterns.isEmpty { return [.nothing] }
            let shown = patterns.prefix(Self.patterns).map(RecipeWhen.pattern)
            let more = patterns.count - shown.count
            return more > 0 ? shown + [.morePatterns(more)] : shown
        case .alias(let alias): return [alias.pattern.isEmpty ? .nothing : .alias(alias.pattern)]
        case .script(let script): return [script.eventHandlers.isEmpty ? .loading : .events(script.eventHandlers)]
        case .timer(let timer): return [.timer(time(timer.time), offset: timer.offset)]
        case .key(let key): return [.key(key)]
        case .button(let button): return [button.pushDown ? .pushDown : .click]
        }
    }

    // Not the engine's summary of the item, which has the time saved and not a draft's
    private static func time(_ milliseconds: Int) -> String {
        let seconds = milliseconds / 1000
        return String(
            format: "%02d:%02d:%02d.%03d", seconds / 3600, seconds / 60 % 60, seconds % 60, milliseconds % 1000)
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
