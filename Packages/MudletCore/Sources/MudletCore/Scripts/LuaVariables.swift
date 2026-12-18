import Foundation
import Observation

// The Variables view's logic: Android's protocol Variables.kt and ui/VariablesClient.kt, over IEngine.variables, which
// gives a table's members all at once.

/// What the desktop editor's Variables view writes at the end of a variable's row; the app puts its own words to it
public enum VariablePreview: Sendable, Hashable {
    /// A string's first line with its runs of spaces made one, cut to previewChars with an ellipsis
    case text(String)
    /// A number or a boolean, as Mudlet writes it
    case value(String)
    case emptyTable
    /// A table whose every key is a number
    case items(Int)
    case keys(Int)
    case function
    case other
}

extension Variable {
    /// How much of a string's first line a row shows, as the desktop editor's Variables view does
    /// (VariableTreeDelegate)
    public static let previewChars = 80

    public var preview: VariablePreview {
        switch type {
        case .string:
            let firstLine = value.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
            let line = firstLine.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return line.count <= Self.previewChars ? .text(line) : .text(line.prefix(Self.previewChars) + "…")
        case .number, .boolean: return .value(value)
        case .table: return members == 0 ? .emptyTable : membersIndexed ? .items(members) : .keys(members)
        case .function: return .function
        case .other: return .other
        }
    }

    /// Whether it is a string its row's preview does not show all of
    public var rowCuts: Bool { type == .string && preview != .text(value) }

    /// Its name as the Variables view shows it: a number key in brackets, as a script indexes with it
    public var shownName: String { key.type == .number ? "[\(key.name)]" : key.name }

    /// Whether its members can be listed: a table with some, under a key that names it again at the next read. A table
    /// or a function used as a key is named by a reference that changes at each read.
    public var opens: Bool { type == .table && members > 0 && [.string, .number, .boolean].contains(key.type) }
}

/// A row of the Variables screen, depth tables down from the globals
public enum VariableRow: Sendable, Hashable {
    /// variable, a member of the table parent names, with its members under it when open
    case entry(parent: [VariableKey], variable: Variable, depth: Int, open: Bool)
    /// The table path names is open, and the engine would not list it
    case unread(path: [VariableKey], depth: Int)
    /// shown of the total members of the table path names show; the rest come with Show more
    case more(path: [VariableKey], shown: Int, total: Int, depth: Int)

    public var depth: Int {
        switch self {
        case .entry(_, _, let depth, _), .unread(_, let depth), .more(_, _, _, let depth): depth
        }
    }

    /// The variable's path from the globals, or the table's whose members it stands for
    public var path: [VariableKey] {
        switch self {
        case .entry(let parent, let variable, _, _): parent + [variable.key]
        case .unread(let path, _), .more(let path, _, _, _): path
        }
    }
}

/// The profile's Lua variables as the Variables screen shows them: each table read so far, keyed by its path from the
/// globals, and the tables open. Read only; the values are the player's data, so nothing here logs them.
@MainActor @Observable
public final class LuaVariables {
    /// How many of a table's members show before Show more, as Android's pages of them
    public static let page = 500

    private let engine: any IEngine

    /// Each table as the engine last listed it, the globals under no path
    public private(set) var levels: [[VariableKey]: Variables] = [:]
    /// The tables whose members show
    public private(set) var open: Set<[VariableKey]> = []
    /// How many of each table's members show, past the first page
    public private(set) var shown: [[VariableKey]: Int] = [:]
    /// The hidden variables are listed too, as desktop's "Show hidden variables" does; off until switched on, kept
    /// only while the profile is open
    public private(set) var showHidden = false
    /// Why the engine last would not list a table, in English, until the variables are read again
    public private(set) var refusal: String?

    public init(engine: any IEngine) {
        self.engine = engine
    }

    /// Reads the globals and every open table again, as their values change all the time
    public func refresh() {
        refusal = nil
        levels = [:]
        read([])
        // A table open inside one closed does not show, so it is read once the one it is in opens again
        for path in open.sorted(by: { $0.count < $1.count }) where (1..<path.count).allSatisfy({ open.contains(Array(path.prefix($0))) }) {
            read(path)
        }
    }

    public func setShowHidden(_ shown: Bool) {
        showHidden = shown
        refresh()
    }

    /// Opens the table path names, reading it if it has not been, or closes it
    public func toggle(_ path: [VariableKey]) {
        if open.remove(path) != nil { return }
        open.insert(path)
        if levels[path] == nil { read(path) }
        // Those open inside it that were not read while it was closed
        for inner in open.sorted(by: { $0.count < $1.count })
        where inner.count > path.count && Array(inner.prefix(path.count)) == path && levels[inner] == nil {
            read(inner)
        }
    }

    /// Shows the next page of path's members
    public func more(_ path: [VariableKey]) {
        shown[path, default: Self.page] += Self.page
    }

    private func read(_ path: [VariableKey]) {
        do throws(EngineRefusal) {
            levels[path] = try engine.variables(path, showHidden: showHidden)
        } catch {
            // A table gone since it was listed closes
            open.remove(path)
            refusal = error.reason
        }
    }

    /// The rows of the tables read, each table's members under it when it is open. With a query, only the variables
    /// whose names have it, whatever its case, and the tables they are in, which open to show them; only what has been
    /// read is searched. None until the globals have been read.
    public func rows(query: String = "") -> [VariableRow] {
        var rows: [VariableRow] = []
        let text = query.trimmingCharacters(in: .whitespaces)

        func found(_ parent: [VariableKey], _ variable: Variable) -> Bool {
            if variable.key.name.range(of: text, options: .caseInsensitive) != nil { return true }
            guard variable.opens else { return false }
            let path = parent + [variable.key]
            return (levels[path]?.variables ?? []).contains { found(path, $0) }
        }

        func add(_ path: [VariableKey], depth: Int) {
            guard let level = levels[path] else {
                if text.isEmpty && !path.isEmpty { rows.append(.unread(path: path, depth: depth)) }
                return
            }
            let all = level.variables
            let limit = text.isEmpty ? shown[path] ?? Self.page : all.count
            for variable in all.prefix(limit) {
                if !text.isEmpty && !found(path, variable) { continue }
                let inner = path + [variable.key]
                let isOpen =
                    variable.opens
                    && (open.contains(inner)
                        || (!text.isEmpty && (levels[inner]?.variables ?? []).contains { found(inner, $0) }))
                rows.append(.entry(parent: path, variable: variable, depth: depth, open: isOpen))
                if isOpen { add(inner, depth: depth + 1) }
            }
            if limit < all.count { rows.append(.more(path: path, shown: limit, total: all.count, depth: depth)) }
        }

        add([], depth: 0)
        return rows
    }
}
