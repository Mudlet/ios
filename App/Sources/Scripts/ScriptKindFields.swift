import MudletCore
import SwiftUI
import UIKit

// What each kind has of its own on its page (Android's ScriptKindFields.kt): a trigger's patterns and how they fire,
// an alias's pattern, a script's event handlers, a timer's time, a key binding's key and a button's commands, or a
// toolbar's place.

extension ScriptItem {
    // Each reads the details of its own kind; the page only asks the one its item has
    var trigger: ScriptItemDetails.Trigger {
        get { if case .trigger(let t) = details { t } else { .init() } }
        set { details = .trigger(newValue) }
    }

    var alias: ScriptItemDetails.Alias {
        get { if case .alias(let a) = details { a } else { .init() } }
        set { details = .alias(newValue) }
    }

    var scriptDetails: ScriptItemDetails.Script {
        get { if case .script(let s) = details { s } else { .init() } }
        set { details = .script(newValue) }
    }

    var timer: ScriptItemDetails.Timer {
        get { if case .timer(let t) = details { t } else { .init() } }
        set { details = .timer(newValue) }
    }

    var keyBinding: ScriptItemDetails.Key {
        get { if case .key(let k) = details { k } else { .init() } }
        set { details = .key(newValue) }
    }

    var button: ScriptItemDetails.Button {
        get { if case .button(let b) = details { b } else { .init() } }
        set { details = .button(newValue) }
    }
}

extension Binding where Value: MutableCollection, Value.Index == Int {
    /// The element at index, which a row bound to it may still read in the moment after it is removed
    func safe(_ index: Int, otherwise: Value.Element) -> Binding<Value.Element> {
        Binding<Value.Element>(
            get: { wrappedValue.indices.contains(index) ? wrappedValue[index] : otherwise },
            set: { if wrappedValue.indices.contains(index) { wrappedValue[index] = $0 } })
    }
}

/// An item's name, on each design's page. Labelled, as VoiceOver has only a field's text once it has some, and not the
/// title that shows while it is empty
struct ScriptNameField: View {
    @Binding var name: String

    var body: some View {
        Section {
            TextField(text: $name) {
                Text(.scriptsName)
            }
            .autocorrectionDisabled()
            .accessibilityLabel(Text(.scriptsName))
        } header: {
            Text(.scriptsName).sectionHeading()
        }
    }
}

struct ScriptKindFields: View {
    @Binding var item: ScriptItem
    /// The item's kind as listed, for which part of a toolbar a button item is
    let siblings: [ScriptItemInfo]
    /// Whether a trigger's options follow its patterns and command, or the page has them elsewhere
    var triggerOptions = true
    /// The one part of the item to show, as the Recipes design does; nil for all
    var only: RecipePart?

    var body: some View {
        switch item.kind {
        case .trigger:
            TriggerFields(trigger: $item.trigger, only: only)
            if triggerOptions && only != .when { TriggerOptions(trigger: $item.trigger, only: only) }
        case .alias: AliasFields(alias: $item.alias, only: only)
        case .script: if shows(.when) { EventHandlerFields(handlers: $item.scriptDetails.eventHandlers) }
        // Mudlet has a folder of these run nothing of its own
        case .timer: if !item.folder { TimerFields(timer: $item.timer, only: only) }
        case .key: if !item.folder { KeyFields(key: $item.keyBinding, only: only) }
        case .button: ButtonFields(button: $item.button, part: part, only: only)
        }
    }

    private func shows(_ part: RecipePart) -> Bool { only == nil || only == part }

    private var part: ButtonPart {
        let info = ScriptItemInfo(id: item.id, parent: item.parent, folder: item.folder, package: item.package)
        return siblings.buttonPart(info)
    }
}

/// A text field for what Mudlet sends or matches: no autocorrection or capitals, as a game reads it as typed
private struct CommandField: View {
    let title: LocalizedStringResource
    @Binding var text: String

    var body: some View {
        TextField(text: $text, axis: .vertical) {
            Text(title)
        }
        .font(.body.monospaced())
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .accessibilityLabel(Text(title))
    }
}

private struct CommandSection: View {
    @Binding var command: String

    var body: some View {
        Section {
            CommandField(title: .scriptsCommand, text: $command)
        } header: {
            Text(.scriptsCommand).sectionHeading()
        }
    }
}

private struct TriggerFields: View {
    @Binding var trigger: ScriptItemDetails.Trigger
    let only: RecipePart?

    var body: some View {
        if only == nil || only == .when {
            Section {
                ForEach(trigger.patternRows.indices, id: \.self) { index in
                    PatternRow(
                        pattern: Binding(
                            get: {
                                let rows = trigger.patternRows
                                return rows.indices.contains(index) ? rows[index] : .new(.substring)
                            }, set: { trigger = trigger.withRow($0, at: index) }),
                        number: index + 1, count: trigger.patternRows.count,
                        move: { trigger.patterns = trigger.patterns.moved(from: index, to: index + $0) },
                        // The row that is only ready to be typed in is not there to delete
                        remove: trigger.patterns.isEmpty ? nil : { trigger = trigger.withoutRow(at: index) })
                }
                Button {
                    trigger = trigger.withNewRow()
                } label: {
                    Label {
                        Text(.scriptsPatternAdd)
                    } icon: {
                        Image(systemName: "plus")
                    }
                }
            } header: {
                Text(.scriptsPatterns).sectionHeading()
            }
        }
        if only == nil || only == .then { CommandSection(command: $trigger.command) }
    }
}

/// How a trigger matches and fires, and what it does beyond its command and Lua, which few triggers change
struct TriggerOptions: View {
    @Binding var trigger: ScriptItemDetails.Trigger
    var only: RecipePart?

    var body: some View {
        Section {
            if only != .then { firing }
            if only != .more { effects }
        }
    }

    @ViewBuilder private var firing: some View {
        if trigger.patterns.count > 1 {
            Toggle(isOn: Binding(get: { trigger.lineDelta >= 0 }, set: { trigger = trigger.withMatchAll($0) })) {
                Text(.scriptsMatchAll)
            }
            if trigger.lineDelta >= 0 {
                Stepper(value: $trigger.lineDelta, in: 0...ScriptItemDetails.Trigger.maxMatchLines) {
                    Text(.scriptsMatchWithin(trigger.lineDelta))
                }
            }
        }
        // Color.primary: in a switch's second line, .primary is grey and fails the audit's contrast
        Toggle(isOn: $trigger.matchAll) {
            Text(.scriptsEveryOccurrence)
            Text(.scriptsEveryOccurrenceHint).foregroundStyle(Color.primary)
        }
        Toggle(isOn: $trigger.filter) {
            Text(.scriptsOnlyPassMatches)
            Text(.scriptsOnlyPassMatchesHint).foregroundStyle(Color.primary)
        }
        Stepper(value: $trigger.fireLength, in: 0...ScriptItemDetails.Trigger.maxFireLines) {
            Text(.scriptsKeepFiring(trigger.fireLength))
        }
    }

    @ViewBuilder private var effects: some View {
        Toggle(isOn: $trigger.highlight) {
            Text(.scriptsHighlight)
            Text(.scriptsHighlightHint).foregroundStyle(Color.primary)
        }
        if trigger.highlight {
            RGBPicker(title: .scriptsHighlightText, color: $trigger.highlightFg)
            RGBPicker(title: .scriptsHighlightBackground, color: $trigger.highlightBg)
        }
        Toggle(isOn: $trigger.sound) {
            Text(.scriptsSound)
        }
        if trigger.sound {
            CommandField(title: .scriptsSoundFile, text: $trigger.soundFile)
        }
    }
}

/// A pattern of a trigger: its type, from a menu that says what each matches, and its text, or a spacer's lines or a
/// colour pattern's colours
private struct PatternRow: View {
    @Binding var pattern: TriggerPattern
    let number: Int
    let count: Int
    let move: (Int) -> Void
    let remove: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading) {
            typeMenu
            switch pattern.type {
            case .spacer:
                Stepper(
                    value: Binding(get: { Int(pattern.text) ?? 1 }, set: { pattern.text = String($0) }),
                    in: 1...ScriptItemDetails.Trigger.maxFireLines
                ) {
                    Text(.scriptsSpacerLines(Int(pattern.text) ?? 1))
                }
            case .color:
                AnsiColorPicker(title: .scriptsColorText, side: colorSide(\.foreground))
                AnsiColorPicker(title: .scriptsColorBackground, side: colorSide(\.background))
                if ColorPattern.parse(pattern.text).matchesNothing {
                    Text(.scriptsColorNone).font(.footnote).foregroundStyle(Color.errorText)
                }
            case .prompt:
                Text(pattern.type.hint).font(.footnote)
            default:
                CommandField(title: .scriptsPatternText, text: $pattern.text)
            }
        }
        .swipeActions {
            if let remove {
                // A destructive one has the list take the row away, where the only one stays, emptied
                Button(role: count > 1 ? .destructive : nil, action: remove) {
                    Label {
                        Text(.scriptsDelete)
                    } icon: {
                        Image(systemName: "trash")
                    }
                }
                .tint(.red)
            }
        }
        .accessibilityActions {
            if number > 1 {
                Button(action: { move(-1) }) { Text(.scriptsMoveUp) }
            }
            if number < count {
                Button(action: { move(1) }) { Text(.scriptsMoveDown) }
            }
            if let remove { Button(action: remove) { Text(.scriptsDelete) } }
        }
        .contextMenu {
            if number > 1 {
                Button(action: { move(-1) }) { Text(.scriptsMoveUp) }
            }
            if number < count {
                Button(action: { move(1) }) { Text(.scriptsMoveDown) }
            }
            if let remove { Button(role: .destructive, action: remove) { Text(.scriptsDelete) } }
        }
    }

    // Not a picker, whose choices have a name alone
    private var typeMenu: some View {
        Menu {
            ForEach(TriggerPatternType.allCases, id: \.self) { type in
                Toggle(
                    isOn: Binding(
                        get: { type == pattern.type }, set: { if $0 { pattern = pattern.with(type: type) } })
                ) {
                    Text(type.title)
                    Text(type.hint)
                }
            }
        } label: {
            LabeledContent {
                HStack(spacing: 4) {
                    Text(pattern.type.title)
                    Image(systemName: "chevron.up.chevron.down")
                        .imageScale(.small)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Color.primary)
            } label: {
                Text(.scriptsPatternNumber(number))
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .tint(.primary)
    }

    private func colorSide(_ side: WritableKeyPath<ColorPattern, Int>) -> Binding<Int> {
        Binding(
            get: { ColorPattern.parse(pattern.text)[keyPath: side] },
            set: {
                var colors = ColorPattern.parse(pattern.text)
                colors[keyPath: side] = $0
                pattern.text = colors.text
            })
    }
}

extension View {
    /// Of a menu in a form: what it is set to in the text's colour, as the system's grey for it is 3.4:1 on the form's
    /// white, short of the 4.5:1 that text this size needs
    fileprivate func darkMenuValue() -> some View { tint(.primary) }
}

extension TriggerPatternType {
    var title: LocalizedStringResource {
        switch self {
        case .substring: .scriptsPatternSubstring
        case .regex: .scriptsPatternRegex
        case .startOfLine: .scriptsPatternStartOfLine
        case .exact: .scriptsPatternExact
        case .lua: .scriptsPatternLua
        case .spacer: .scriptsPatternSpacer
        case .color: .scriptsPatternColor
        case .prompt: .scriptsPatternPrompt
        }
    }

    /// What it matches
    var hint: LocalizedStringResource {
        switch self {
        case .substring: .scriptsPatternSubstringHint
        case .regex: .scriptsPatternRegexHint
        case .startOfLine: .scriptsPatternStartOfLineHint
        case .exact: .scriptsPatternExactHint
        case .lua: .scriptsPatternLuaHint
        case .spacer: .scriptsPatternSpacerHint
        case .color: .scriptsPatternColorHint
        case .prompt: .scriptsPatternPromptHint
        }
    }
}

/// A side of a colour pattern, as the desktop's colour trigger dialog offers it: any, the game's default, the 16
/// named or a number up to 255
private struct AnsiColorPicker: View {
    let title: LocalizedStringResource
    @Binding var side: Int

    var body: some View {
        Picker(selection: $side) {
            Text(.scriptsColorAny).tag(ColorPattern.anyColor)
            Text(.scriptsColorDefault).tag(ColorPattern.defaultColor)
            ForEach(0...ColorPattern.maxAnsi, id: \.self) { color in
                if color < 16 {
                    Text(.scriptsColorNamed(color, String(localized: Self.names[color]))).tag(color)
                } else {
                    Text(verbatim: String(color)).tag(color)
                }
            }
        } label: {
            Text(title)
        }
        .darkMenuValue()
    }

    static let names: [LocalizedStringResource] = [
        .ansiBlack, .ansiRed, .ansiGreen, .ansiYellow, .ansiBlue, .ansiMagenta, .ansiCyan, .ansiWhite,
        .ansiLightBlack, .ansiLightRed, .ansiLightGreen, .ansiLightYellow, .ansiLightBlue, .ansiLightMagenta,
        .ansiLightCyan, .ansiLightWhite,
    ]
}

/// A highlight's colour, 0xRRGGBB, or none to keep the text's own
private struct RGBPicker: View {
    let title: LocalizedStringResource
    @Binding var color: Int?

    var body: some View {
        HStack {
            ColorPicker(
                selection: Binding(
                    get: {
                        let rgb = color ?? 0
                        return Color(
                            red: Double(rgb >> 16 & 0xFF) / 255, green: Double(rgb >> 8 & 0xFF) / 255,
                            blue: Double(rgb & 0xFF) / 255)
                    },
                    set: { picked in
                        // UIColor's components are sRGB as Mudlet's #rrggbb is; Color.Resolved's are linear
                        var red: CGFloat = 0
                        var green: CGFloat = 0
                        var blue: CGFloat = 0
                        UIColor(picked).getRed(&red, green: &green, blue: &blue, alpha: nil)
                        func byte(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
                        color = byte(red) << 16 | byte(green) << 8 | byte(blue)
                    }),
                supportsOpacity: false
            ) {
                Text(title)
            }
            if color != nil {
                Button {
                    color = nil
                } label: {
                    Image(systemName: "xmark.circle")
                        .accessibilityLabel(Text(.scriptsColorKeep))
                }
                .buttonStyle(.borderless)
            }
        }
    }
}

private struct AliasFields: View {
    @Binding var alias: ScriptItemDetails.Alias
    let only: RecipePart?

    var body: some View {
        if only == nil || only == .when {
            Section {
                CommandField(title: .scriptsPatternRegex, text: $alias.pattern)
            } header: {
                Text(.scriptsAliasPattern).sectionHeading()
            } footer: {
                Text(.scriptsAliasPatternHint).sectionFooter()
            }
        }
        if only == nil || only == .then { CommandSection(command: $alias.command) }
    }
}

private struct EventHandlerFields: View {
    @Binding var handlers: [String]

    var body: some View {
        Section {
            ForEach(handlers.indices, id: \.self) { index in
                CommandField(title: .scriptsEventHandler, text: $handlers.safe(index, otherwise: ""))
                    .swipeActions {
                        Button(role: .destructive) {
                            handlers.remove(at: index)
                        } label: {
                            Label {
                                Text(.scriptsDelete)
                            } icon: {
                                Image(systemName: "trash")
                            }
                        }
                    }
            }
            Button {
                handlers.append("")
            } label: {
                Label {
                    Text(.scriptsEventHandlerAdd)
                } icon: {
                    Image(systemName: "plus")
                }
            }
        } header: {
            Text(.scriptsEventHandlers).sectionHeading()
        }
    }
}

private struct TimerFields: View {
    @Binding var timer: ScriptItemDetails.Timer
    let only: RecipePart?

    var body: some View {
        if only == nil || only == .when {
            Section {
                ForEach(TimePart.allCases, id: \.self) { part in
                    LabeledContent {
                        TimePartField(part: part, time: $timer.time)
                    } label: {
                        Text(part.title)
                    }
                }
            } header: {
                Text(.scriptsTimerTime).sectionHeading()
            } footer: {
                if timer.offset { Text(.scriptsTimerOffset).sectionFooter() }
            }
        }
        if only == nil || only == .then { CommandSection(command: $timer.command) }
    }
}

/// One part of a timer's time. Text, not a value with a format, which is only written on Return or as focus goes:
/// the number pad has no Return, and Apply would stay off. Its digits are read in whatever script they are. Entering it
/// selects the number, so that what is typed takes its place: a tap leaves the cursor before a 0, where a 2 makes 20.
private struct TimePartField: View {
    let part: TimePart
    @Binding var time: Int
    @State private var text: String
    @FocusState private var focused: Bool

    init(part: TimePart, time: Binding<Int>) {
        self.part = part
        _time = time
        _text = State(initialValue: Self.shown(part, time.wrappedValue))
    }

    var body: some View {
        TextField(text: $text) {
            Text(part.title)
        }
        .keyboardType(.numberPad)
        .multilineTextAlignment(.trailing)
        .accessibilityLabel(Text(part.title))
        .focused($focused)
        .onChange(of: focused) {
            guard focused else { return }
            // To what has the focus, this field, once the tap that gave it has put the cursor where it was
            Task { @MainActor in
                UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil)
            }
        }
        .onChange(of: text) { _, typed in
            let value = typed.compactMap(\.wholeNumberValue).prefix(9).reduce(0) { $0 * 10 + $1 }
            time = part.set(value, in: time)
            // A value held to the part's most, or no digits, leaves the time as it was, and the field would keep what
            // was typed
            let shown = Self.shown(part, time)
            if typed != shown { text = shown }
        }
        .onChange(of: part.of(time)) {
            text = Self.shown(part, time)
        }
    }

    private static func shown(_ part: TimePart, _ time: Int) -> String {
        part.of(time).formatted(.number.grouping(.never))
    }
}

extension TimePart {
    var title: LocalizedStringResource {
        switch self {
        case .hours: .scriptsTimeHours
        case .minutes: .scriptsTimeMinutes
        case .seconds: .scriptsTimeSeconds
        case .milliseconds: .scriptsTimeMilliseconds
        }
    }
}

private struct KeyFields: View {
    @Binding var key: ScriptItemDetails.Key
    let only: RecipePart?

    var body: some View {
        if only == nil || only == .when {
            Section {
                Picker(selection: $key.key) {
                    Text(.scriptsKeyNone).tag(0)
                    if key.key != 0 && !QtKeys.pickable.contains(key.key) {
                        Text(verbatim: key.engineKeyName).tag(key.key)
                    }
                    ForEach(QtKeys.pickable, id: \.self) { code in
                        Text(Self.name(code)).tag(code)
                    }
                } label: {
                    Text(.scriptsKey)
                }
                .darkMenuValue()
                ForEach(KeyModifier.allCases, id: \.self) { modifier in
                    Toggle(
                        isOn: Binding(
                            get: { heldKeys(key.modifiers).contains(modifier) },
                            set: { key.modifiers = withHeld(key.modifiers, modifier, $0) })
                    ) {
                        Text(modifier.title)
                    }
                }
            } header: {
                Text(.scriptsKey).sectionHeading()
            }
        }
        if only == nil || only == .then { CommandSection(command: $key.command) }
    }

    static func name(_ code: Int) -> LocalizedStringResource {
        switch code {
        case QtKeys.escape: .keyEscape
        case QtKeys.tab: .keyTab
        case QtKeys.backspace: .keyBackspace
        case QtKeys.return: .keyReturn
        case QtKeys.enter: .keyEnter
        case QtKeys.insert: .keyInsert
        case QtKeys.delete: .keyDelete
        case QtKeys.pause: .keyPause
        case QtKeys.home: .keyHome
        case QtKeys.end: .keyEnd
        case QtKeys.left: .keyLeft
        case QtKeys.up: .keyUp
        case QtKeys.right: .keyRight
        case QtKeys.down: .keyDown
        case QtKeys.pageUp: .keyPageUp
        case QtKeys.pageDown: .keyPageDown
        case QtKeys.space: .keySpace
        default: .keySymbol(QtKeys.symbol(code) ?? "")
        }
    }
}

extension KeyModifier {
    var title: LocalizedStringResource {
        switch self {
        case .shift: .keyShift
        case .control: .keyControl
        case .alt: .keyAlt
        case .meta: .keyMeta
        case .keypad: .keyKeypad
        }
    }
}

private struct ButtonFields: View {
    @Binding var button: ScriptItemDetails.Button
    let part: ButtonPart
    let only: RecipePart?

    var body: some View {
        switch part {
        case .package:
            Section { Text(.scriptsButtonPackage) }
        case .toolbar:
            Section {
                Picker(selection: $button.location) {
                    ForEach(BarLocation.allCases, id: \.self) { location in
                        Text(location.title).tag(location)
                    }
                } label: {
                    Text(.scriptsBarLocation)
                }
                .darkMenuValue()
                Picker(selection: $button.vertical) {
                    Text(.scriptsBarHorizontal).tag(false)
                    Text(.scriptsBarVertical).tag(true)
                } label: {
                    Text(.scriptsBarOrientation)
                }
                .darkMenuValue()
                Stepper(value: $button.columns, in: 1...maxBarColumns) {
                    Text(.scriptsBarColumns(button.columns))
                }
            } header: {
                Text(.scriptsToolbar).sectionHeading()
            }
            styleSheet
        case .menu:
            styleSheet
        case .button:
            if only == .when {
                Section { pushDown }
            }
            if only == nil || only == .then {
                Section {
                    CommandField(title: .scriptsButtonDown, text: $button.commandDown)
                    if only == nil { pushDown }
                    if button.pushDown {
                        CommandField(title: .scriptsButtonUp, text: $button.commandUp)
                    }
                } header: {
                    Text(.scriptsCommand).sectionHeading()
                }
            }
            if only == nil || only == .more { styleSheet }
        }
    }

    private var pushDown: some View {
        Toggle(isOn: $button.pushDown) {
            Text(.scriptsButtonPushDown)
            Text(.scriptsButtonPushDownHint).foregroundStyle(Color.primary)
        }
    }

    private var styleSheet: some View {
        Section {
            TextEditor(text: $button.css)
                .font(.body.monospaced())
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .frame(minHeight: 80)
                .accessibilityLabel(Text(.scriptsStyleSheet))
        } header: {
            Text(.scriptsStyleSheet).sectionHeading()
        } footer: {
            Text(.scriptsStyleSheetHint).sectionFooter()
        }
    }
}

extension BarLocation {
    var title: LocalizedStringResource {
        switch self {
        case .top: .scriptsBarTop
        case .left: .scriptsBarLeft
        case .right: .scriptsBarRight
        case .floating: .scriptsBarFloating
        }
    }
}

extension ScriptItemDetails.Key {
    /// The keys held and the key, such as "Control + F1"
    var combination: String {
        let held = heldKeys(modifiers)
        let last = QtKeys.pickable.contains(key) ? String(localized: KeyFields.name(key)) : engineKeyName
        return (KeyModifier.allCases.filter(held.contains).map { String(localized: $0.title) } + [last])
            .joined(separator: " + ")
    }
}
