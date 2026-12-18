import Testing

@testable import MudletCore

// The engine's fields of an item as typed values, and back, as THeadlessSession names them
@Suite struct ScriptItemFieldsTests {
    @Test func aTriggerReadsEveryFieldTheEngineGives() {
        let fields: [String: Variant] = [
            "id": .int(7), "parent": .int(2), "name": .string("Hit"), "folder": .bool(false), "enabled": .bool(true),
            "active": .bool(false), "package": .string("pack"), "error": .string("bad"), "script": .string("echo(1)"),
            "patterns": .list([
                .map(["text": .string("You hit"), "type": .string("startOfLine")]),
                .map(["text": .string("x"), "type": .string("someday")]),
            ]),
            "command": .string("kick"), "lineDelta": .int(3), "matchAll": .bool(true), "filter": .bool(true),
            "fireLength": .int(2), "sound": .bool(true), "soundFile": .string("a.wav"), "highlight": .bool(true),
            "highlightFg": .string("#ff0000"), "highlightBg": .string(""),
        ]
        let item = ScriptItem(kind: .trigger, fields: fields)
        #expect(item.key == ScriptItemKey(.trigger, 7))
        #expect((item.parent, item.name, item.enabled, item.active, item.package, item.error) == (2, "Hit", true, false, "pack", "bad"))
        guard case .trigger(let t) = item.details else { Issue.record("not a trigger"); return }
        #expect(t.patterns == [TriggerPattern("You hit", .startOfLine), TriggerPattern("x", .substring)], "an unknown type is a substring")
        #expect((t.command, t.lineDelta, t.matchAll, t.filter, t.fireLength) == ("kick", 3, true, true, 2))
        #expect((t.sound, t.soundFile, t.highlight, t.highlightFg, t.highlightBg) == (true, "a.wav", true, 0xFF0000, nil))
    }

    @Test func whatTheEngineLeavesOutIsAsItsDefaults() {
        guard case .trigger(let t) = ScriptItem(kind: .trigger, fields: [:]).details else { return }
        #expect(t.lineDelta == -1)
        guard case .button(let b) = ScriptItem(kind: .button, fields: ["columns": .double(3)]).details else { return }
        #expect((b.location, b.vertical, b.columns) == (.top, false, 3), "a whole double is a number")
        guard case .button(let one) = ScriptItem(kind: .button, fields: [:]).details else { return }
        #expect(one.columns == 1)
    }

    @Test(arguments: ScriptItemKind.allCases)
    func whatIsSavedReadsBackTheSame(kind: ScriptItemKind) {
        let details: ScriptItemDetails =
            switch kind {
            case .trigger:
                .trigger(.init(patterns: [TriggerPattern("^hp (\\d+)$", .regex), TriggerPattern("1", .spacer)], command: "x", lineDelta: 4, matchAll: true, highlight: true, highlightFg: 0x00_0A0B, highlightBg: 0xFF_FFFF))
            case .alias: .alias(.init(pattern: "^k (.+)$", command: "kill"))
            case .script: .script(.init(eventHandlers: ["gmcp.Char", "sysLoadEvent"]))
            case .timer: .timer(.init(command: "save", time: 90_500))
            case .key: .key(.init(command: "north", key: 0x38, modifiers: 0x2000_0000))
            case .button: .button(.init(commandDown: "on", commandUp: "off", pushDown: true, location: .left, vertical: true, columns: 2, css: "a{}"))
            }
        let item = ScriptItem(id: 0, parent: 0, name: "n", enabled: false, active: false, script: "echo(1)", details: details)
        #expect(ScriptItem(kind: kind, fields: item.fields) == item)
    }

    @Test func aColourIsWrittenAsTheEngineReadsIt() {
        #expect(rgbText(0x0A0B0C) == "#0a0b0c")
        #expect(rgbText(nil) == "")
        #expect(rgb("#0A0b0c") == 0x0A0B0C)
        #expect(rgb("red") == nil)
        #expect(rgb("#12345") == nil)
        #expect(rgb("#-12345") == nil, "hex digits only, no sign")
    }

    @Test func anErrorConsoleEntryNamesItsItemByKind() {
        #expect(ErrorConsole.item(ErrorConsoleEntry(kind: "timer", item: 3)) == ScriptItemKey(.timer, 3))
        #expect(ErrorConsole.item(ErrorConsoleEntry(kind: "timer", item: 0)) == nil)
        #expect(ErrorConsole.item(ErrorConsoleEntry(kind: "gauge", item: 3)) == nil)
    }
}
