import MudletCore
import SwiftUI

/// One row of a settings page, in a section of its own: its control, labelled, with the line that says what it does
/// under it, which VoiceOver reads after the control. A choice's label heads its options. The row a search found is
/// tinted, and VoiceOver goes to its control when `focus` names it.
struct SettingsRowView: View {
    let row: SettingsRow
    let owner: any SettingsOwner
    let refused: @MainActor (EngineRefusal) -> Void
    /// Counts the page's refusals, so that a control redraws with the value kept even when a refusal says what the
    /// last one did.
    let refusals: Int
    let found: Bool
    let focus: AccessibilityFocusState<String?>.Binding

    init(
        row: SettingsRow, owner: any SettingsOwner, refusals: Int, found: Bool,
        focus: AccessibilityFocusState<String?>.Binding, refused: @escaping @MainActor (EngineRefusal) -> Void
    ) {
        self.row = row
        self.owner = owner
        self.refusals = refusals
        self.found = found
        self.focus = focus
        self.refused = refused
    }

    var body: some View {
        switch row.kind {
        case .choice(let setting):
            Section {
                choiceRow(setting)
                    .listRowBackground(found ? Color.accentColor.opacity(0.15) : nil)
            } header: {
                SettingsRowLabel(row: row)
            } footer: {
                SettingsHint(row: row)
            }
        case .typedNumber, .typedText:
            // These say under the field why what is typed is not taken
            Section {
                markedControl
            }
        default:
            Section {
                markedControl
            } footer: {
                SettingsHint(row: row)
            }
        }
    }

    private var markedControl: some View {
        control
            .listRowBackground(found ? Color.accentColor.opacity(0.15) : nil)
    }

    @ViewBuilder private var control: some View {
        switch row.kind {
        case .toggle(let setting):
            Toggle(isOn: SettingsBinding.value(setting, of: owner, refused: refused)) {
                SettingsRowLabel(row: row)
            }
            .accessibilityFocused(focus, equals: row.id)
        case .choice(let setting):
            choiceRow(setting)
        case .number(let setting, let slider):
            NumberRow(row: row, setting: setting, slider: slider, owner: owner, focus: focus, refused: refused)
        case .typedNumber(let setting, let range):
            TypedNumberRow(row: row, setting: setting, range: range, owner: owner, focus: focus, refused: refused)
        case .typedText(let setting, let rules):
            TypedTextRow(row: row, setting: setting, rules: rules, owner: owner, focus: focus, refused: refused)
        case .colour(let setting):
            ColourRow(row: row, setting: setting, owner: owner, refused: refused)
                .accessibilityFocused(focus, equals: row.id)
        case .pick(let setting, let choices):
            PickRow(row: row, setting: setting, choices: choices, owner: owner, refused: refused)
                .accessibilityFocused(focus, equals: row.id)
        case .action(let action):
            Button {
                do throws(EngineRefusal) {
                    try owner.perform(action)
                } catch {
                    refused(error)
                }
            } label: {
                SettingsRowLayout {
                    SettingsRowLabel(row: row)
                    Text(SettingsText.button(action)).foregroundStyle(.tint)
                }
            }
            .accessibilityFocused(focus, equals: row.id)
        }
    }

    // Opens the setting to its type of options, which the row holds as any one
    private func choiceRow(_ setting: some ChoiceSetting) -> AnyView {
        AnyView(
            ChoiceRow(row: row, setting: setting.choiceSetting, owner: owner, refused: refused)
                .accessibilityFocused(focus, equals: row.id))
    }
}

/// A row's label, with "Experimental" over it for a row still being tried out.
struct SettingsRowLabel: View {
    let row: SettingsRow

    init(row: SettingsRow) {
        self.row = row
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if row.experimental {
                Label {
                    Text(.settingsExperimental)
                } icon: {
                    Image(systemName: "flask")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if let label = SettingsText.label(row.id) {
                Text(label)
            } else {
                Text(verbatim: row.id)
            }
        }
    }

    /// The label as VoiceOver reads it where the label's own texts are not, "Experimental" included.
    static func spoken(_ row: SettingsRow) -> String {
        let label = SettingsText.label(row.id).map { String(localized: $0) } ?? row.id
        return row.experimental ? String(localized: LocalizedStringResource.settingsExperimentalSpoken(label)) : label
    }
}

/// The line under a row that says what it does, an element of its own for VoiceOver, so it is heard with hints off.
struct SettingsHint: View {
    let row: SettingsRow

    init(row: SettingsRow) {
        self.row = row
    }

    var body: some View {
        if let hint = SettingsText.hint(row.id) {
            Text(hint)
        }
    }
}

extension View {
    /// The row's hint, for VoiceOver to read after the control's label and value, where it is not on screen.
    func settingsHint(_ row: SettingsRow) -> some View {
        accessibilityHint(SettingsText.hint(row.id).map { Text($0) } ?? Text(verbatim: ""))
    }
}

/// A label and what goes with it, side by side, or one under the other at the accessibility text sizes, where side by
/// side would leave each a sliver.
struct SettingsRowLayout<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One of a few options, each a row with a check mark, the option's line under it where it has one.
private struct ChoiceRow<Choice: SettingChoice>: View {
    let row: SettingsRow
    let setting: Setting<Choice>
    let owner: any SettingsOwner
    let refused: @MainActor (EngineRefusal) -> Void

    var body: some View {
        Picker(
            selection: Binding(
                get: { owner.value(setting).rawValue },
                set: { raw in
                    if let choice = Choice(rawValue: raw) {
                        SettingsBinding.change(setting, to: choice, of: owner, refused: refused)
                    }
                })
        ) {
            ForEach(Choice.allCases.map(\.rawValue), id: \.self) { raw in
                VStack(alignment: .leading, spacing: 2) {
                    if let label = SettingsText.choiceLabel(row.id, raw) {
                        Text(label)
                    } else {
                        Text(verbatim: raw)
                    }
                    if let hint = SettingsText.choiceHint(row.id, raw) {
                        Text(hint)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .tag(raw)
            }
        } label: {
            SettingsRowLabel(row: row)
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }
}

/// A whole number: buttons a step either way, its value, a slider and, for the text size, a line of game text at that
/// size. A drag changes it as the finger lifts, so a game's is sent once. VoiceOver adjusts it by the buttons, a step
/// at a time, so the slider is left out for it.
private struct NumberRow: View {
    let row: SettingsRow
    let setting: Setting<Int>
    let slider: NumberSlider
    let owner: any SettingsOwner
    let focus: AccessibilityFocusState<String?>.Binding
    let refused: @MainActor (EngineRefusal) -> Void

    @State private var position = 0.0
    @State private var sliding = false
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    init(
        row: SettingsRow, setting: Setting<Int>, slider: NumberSlider, owner: any SettingsOwner,
        focus: AccessibilityFocusState<String?>.Binding, refused: @escaping @MainActor (EngineRefusal) -> Void
    ) {
        self.row = row
        self.setting = setting
        self.slider = slider
        self.owner = owner
        self.focus = focus
        self.refused = refused
    }

    var body: some View {
        let stored = owner.value(setting)
        let atMost = slider.heldAtMostBy.map { owner.value($0) } ?? false
        let size = atMost ? slider.range.upperBound : sliding ? stepped(position) : stored
        let valueText = SettingsText.value(row.id, size).map { Text($0) } ?? Text(verbatim: String(size))
        let less: (() -> Void)? =
            atMost || size <= slider.range.lowerBound ? nil : { change(slider.less(than: size)) }
        let more: (() -> Void)? =
            atMost || size >= slider.range.upperBound ? nil : { change(slider.more(than: size)) }
        VStack(alignment: .leading, spacing: 8) {
            Stepper(onIncrement: more, onDecrement: less) {
                VStack(alignment: .leading, spacing: 2) {
                    SettingsRowLabel(row: row)
                    valueText.foregroundStyle(.secondary)
                }
            }
            .accessibilityLabel(Text(verbatim: SettingsRowLabel.spoken(row)))
            .accessibilityValue(valueText)
            .accessibilityFocused(focus, equals: row.id)
            Slider(
                value: $position,
                in: Double(slider.range.lowerBound)...Double(slider.range.upperBound),
                onEditingChanged: { editing in
                    sliding = editing
                    if !editing {
                        change(stepped(position))
                    }
                }
            )
            .disabled(atMost)
            .accessibilityHidden(true)
            if slider.showsSample {
                Text(.settingsTextSizeSample)
                    .font(.system(size: CGFloat(size) * scale, design: .monospaced))
                    .foregroundStyle(SettingsBinding.colour(owner.value(AppSetting.foregroundColour)))
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(SettingsBinding.colour(owner.value(AppSetting.backgroundColour)))
            }
        }
        .onAppear { position = Double(stored) }
        .onChange(of: stored) { _, new in
            if !sliding {
                position = Double(new)
            }
        }
    }

    private func stepped(_ position: Double) -> Int {
        let step = Double(slider.step)
        let value = Int((position / step).rounded() * step)
        return min(max(value, slider.range.lowerBound), slider.range.upperBound)
    }

    private func change(_ value: Int) {
        position = Double(value)
        if !SettingsBinding.change(setting, to: value, of: owner, refused: refused) {
            position = Double(owner.value(setting))
        }
    }
}

/// A whole number typed in, as desktop Mudlet's spin boxes, kept as the field is left or submitted, or the page
/// closes. One that is not a whole number in the range says so under the field, and in the field's value and aloud
/// for VoiceOver, and goes back to what is kept, which VoiceOver says too.
private struct TypedNumberRow: View {
    let row: SettingsRow
    let setting: Setting<Int>
    let range: ClosedRange<Int>
    let owner: any SettingsOwner
    let focus: AccessibilityFocusState<String?>.Binding
    let refused: @MainActor (EngineRefusal) -> Void

    @State private var draft = ""
    @State private var announced: String?
    @FocusState private var focused: Bool

    init(
        row: SettingsRow, setting: Setting<Int>, range: ClosedRange<Int>, owner: any SettingsOwner,
        focus: AccessibilityFocusState<String?>.Binding, refused: @escaping @MainActor (EngineRefusal) -> Void
    ) {
        self.row = row
        self.setting = setting
        self.range = range
        self.owner = owner
        self.focus = focus
        self.refused = refused
    }

    var body: some View {
        let stored = owner.value(setting)
        let refusal = String(
            localized: LocalizedStringResource.settingsWholeNumberRefused(range.lowerBound, range.upperBound))
        let isRefused = SettingsTyped.wholeNumber(draft, in: range) == nil
        VStack(alignment: .leading, spacing: 4) {
            SettingsRowLabel(row: row)
                .accessibilityHidden(true)
            TextField(text: $draft) {
                SettingsRowLabel(row: row)
            }
            .keyboardType(.numbersAndPunctuation)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .focused($focused)
            .onSubmit { done(.submitted) }
            .accessibilityValue(Text(verbatim: SettingsTyped.spokenValue(draft, refusal: isRefused ? refusal : nil)))
            .accessibilityFocused(focus, equals: row.id)
            if isRefused {
                Text(verbatim: refusal)
                    .font(.footnote)
                    .foregroundStyle(.red)
            } else if let hint = SettingsText.hint(row.id) {
                Text(hint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: isRefused) { _, now in
            if now {
                AccessibilityNotification.Announcement(refusal).post()
            }
        }
        .onAppear { draft = String(stored) }
        .onDisappear { done(.gone) }
        .onChange(of: focused) { _, now in
            if now {
                announced = nil
            } else {
                done(.unfocused)
            }
        }
        .onChange(of: stored) { _, new in
            if !focused {
                draft = String(new)
            }
        }
    }

    private func done(_ exit: FieldExit) {
        let stored = owner.value(setting)
        guard let value = SettingsTyped.wholeNumber(draft, in: range) else {
            if SettingsTyped.announcesNotKept(exit, draft: draft, announced: announced) {
                AccessibilityNotification.Announcement(
                    String(
                        localized: LocalizedStringResource.settingsWholeNumberKept(
                            range.lowerBound, range.upperBound, stored))
                ).post()
            }
            announced = draft
            draft = String(stored)
            return
        }
        if value != stored && !SettingsBinding.change(setting, to: value, of: owner, refused: refused) {
            draft = String(owner.value(setting))
        }
    }
}

/// Some text typed in, such as the command separator, kept as the field is left or submitted, or the page closes. A
/// log's name shows the extension it is written with after it, and one with a path separator says why under the
/// field, in the field's value and aloud for VoiceOver, and is not kept, which VoiceOver says too.
private struct TypedTextRow: View {
    let row: SettingsRow
    let setting: Setting<String>
    let rules: TypedText
    let owner: any SettingsOwner
    let focus: AccessibilityFocusState<String?>.Binding
    let refused: @MainActor (EngineRefusal) -> Void

    @State private var draft = ""
    @State private var announced: String?
    @FocusState private var focused: Bool

    init(
        row: SettingsRow, setting: Setting<String>, rules: TypedText, owner: any SettingsOwner,
        focus: AccessibilityFocusState<String?>.Binding, refused: @escaping @MainActor (EngineRefusal) -> Void
    ) {
        self.row = row
        self.setting = setting
        self.rules = rules
        self.owner = owner
        self.focus = focus
        self.refused = refused
    }

    var body: some View {
        let stored = owner.value(setting)
        let refusal = String(localized: LocalizedStringResource.settingsLogFileNameRefused)
        let nameRefused = isRefused(draft)
        VStack(alignment: .leading, spacing: 4) {
            SettingsRowLabel(row: row)
                .accessibilityHidden(true)
            HStack(spacing: 4) {
                TextField(text: $draft, prompt: placeholder) {
                    SettingsRowLabel(row: row)
                }
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .focused($focused)
                .onSubmit { done(.submitted) }
                .accessibilityValue(
                    Text(verbatim: SettingsTyped.spokenValue(draft, refusal: nameRefused ? refusal : nil))
                )
                .accessibilityFocused(focus, equals: row.id)
                if rules == .logFileName {
                    Text(verbatim: logFileExtension(html: owner.value(AppSetting.logInHtml)))
                        .foregroundStyle(.secondary)
                }
            }
            if nameRefused {
                Text(verbatim: refusal)
                    .font(.footnote)
                    .foregroundStyle(.red)
            } else if let hint = SettingsText.hint(row.id) {
                Text(hint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: nameRefused) { _, now in
            if now {
                AccessibilityNotification.Announcement(refusal).post()
            }
        }
        .onAppear { draft = stored }
        .onDisappear { done(.gone) }
        .onChange(of: focused) { _, now in
            if now {
                announced = nil
            } else {
                done(.unfocused)
            }
        }
        .onChange(of: stored) { _, new in
            if !focused {
                draft = new
            }
        }
    }

    private var placeholder: Text? {
        rules == .logFileName ? Text(.settingsLogFileNameDefault) : nil
    }

    private func isRefused(_ text: String) -> Bool {
        rules == .logFileName && logFileNameRefused(text)
    }

    private func done(_ exit: FieldExit) {
        if isRefused(draft) {
            if SettingsTyped.announcesNotKept(exit, draft: draft, announced: announced) {
                AccessibilityNotification.Announcement(
                    String(localized: LocalizedStringResource.settingsLogFileNameNotKept)
                ).post()
            }
            announced = draft
            return
        }
        guard draft != owner.value(setting) else { return }
        if !SettingsBinding.change(setting, to: draft, of: owner, refused: refused) {
            draft = owner.value(setting)
        }
    }
}

/// A colour, its label beside its "#rrggbb" and a swatch that opens the system's colour picker. The picker gives each
/// colour it passes through as it is dragged: the one it settles on is kept, once, as a game's is sent to the engine.
private struct ColourRow: View {
    let row: SettingsRow
    let setting: Setting<Int>
    let owner: any SettingsOwner
    let refused: @MainActor (EngineRefusal) -> Void

    @State private var picked: Color

    private static let settle = Duration.milliseconds(300)

    init(
        row: SettingsRow, setting: Setting<Int>, owner: any SettingsOwner,
        refused: @escaping @MainActor (EngineRefusal) -> Void
    ) {
        self.row = row
        self.setting = setting
        self.owner = owner
        self.refused = refused
        _picked = State(initialValue: SettingsBinding.colour(owner.value(setting)))
    }

    var body: some View {
        let stored = owner.value(setting)
        let rgb = SettingsBinding.rgb(picked)
        ColorPicker(selection: $picked, supportsOpacity: false) {
            SettingsRowLayout {
                SettingsRowLabel(row: row)
                Text(verbatim: colourName(rgb))
                    .font(.body.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: rgb) {
            try? await Task.sleep(for: Self.settle)
            if !Task.isCancelled {
                keep()
            }
        }
        .onDisappear(perform: keep)
        .onChange(of: stored) { _, new in
            if SettingsBinding.rgb(picked) != new {
                picked = SettingsBinding.colour(new)
            }
        }
    }

    private func keep() {
        let rgb = SettingsBinding.rgb(picked)
        guard rgb != owner.value(setting) else { return }
        if !SettingsBinding.change(setting, to: rgb, of: owner, refused: refused) {
            picked = SettingsBinding.colour(owner.value(setting))
        }
    }
}

/// One of many choices, such as Mudlet's names for an encoding, picked from a list of its own. One the list lacks,
/// such as a name a newer Mudlet added, is shown first as it is, so the current choice is always there.
private struct PickRow: View {
    let row: SettingsRow
    let setting: Setting<String>
    let choices: [String]
    let owner: any SettingsOwner
    let refused: @MainActor (EngineRefusal) -> Void

    var body: some View {
        let chosen = owner.value(setting)
        let shown = choices.contains(chosen) ? choices : [chosen] + choices
        Picker(selection: SettingsBinding.value(setting, of: owner, refused: refused)) {
            ForEach(shown, id: \.self) { choice in
                Group {
                    if let label = SettingsText.encoding(choice) {
                        Text(label)
                    } else {
                        Text(verbatim: choice)
                    }
                }
                .tag(choice)
            }
        } label: {
            SettingsRowLabel(row: row)
        }
        .pickerStyle(.navigationLink)
        .settingsHint(row)
    }
}

/// What a typed row takes, and what VoiceOver hears as its field's value.
enum SettingsTyped {
    /// The whole number `text` is, if it is one in `range`.
    static func wholeNumber(_ text: String, in range: ClosedRange<Int>) -> Int? {
        Int(text.trimmingCharacters(in: .whitespaces)).flatMap { range.contains($0) ? $0 : nil }
    }

    /// Whether leaving a field with `draft`, which is not kept, says so: not when the row only scrolls off or its page
    /// closes, and not again for the draft it was said for, as a return also takes the focus away.
    static func announcesNotKept(_ exit: FieldExit, draft: String, announced: String?) -> Bool {
        exit != .gone && draft != announced
    }

    /// The field's text, then why it is not kept while it is not.
    static func spokenValue(_ text: String, refusal: String?) -> String {
        guard let refusal = refusal else { return text }
        return text.isEmpty ? refusal : text + ", " + refusal
    }
}

/// How a typed field was left: return pressed, the focus gone elsewhere, or the row gone from the screen, which in a
/// `Form` is also scrolling it off.
enum FieldExit {
    case submitted
    case unfocused
    case gone
}
