import MudletCore
import SwiftUI

/// Android's colour dialog (`ui/settings/ColourDialog.kt`): the colour beside what it is seen with and the contrast
/// between them; colours to tap, with Mudlet's default among them; a saturation and brightness square and a hue bar to
/// pick any other by touch; the colour as "#rrggbb" to type; and, folded, a slider each for red, green and blue.
/// `onPick` takes it as OK, or Return in the field, is pressed.
struct ColourDialog: View {
    let title: Text
    /// The colour as this opened: a script may change it meanwhile
    @State private var initial: Int
    let mudlets: Int
    let preview: ColourPreview
    /// The colour of `preview.other`.
    let otherRgb: Int
    let onPick: (Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var rgb: Int
    // Kept apart from rgb, which loses a grey's hue and black's saturation
    @State private var hsb: Hsb
    // What is typed, kept apart from rgb while it is not yet a whole colour
    @State private var typed: String
    @State private var fineTuning = false
    @FocusState private var typing: Bool
    /// Where a hardware keyboard's Tab goes from the square, which keeps the arrows
    @FocusState private var stop: Stop?
    @FocusState private var onSquare: Bool
    @State private var going: Task<Void, Never>?

    fileprivate enum Stop: Hashable { case pick(Int), hue }
    private enum Row { case picks, hue }

    init(
        title: Text, initial: Int, mudlets: Int, preview: ColourPreview, otherRgb: Int,
        onPick: @escaping (Int) -> Void
    ) {
        self.title = title
        self.mudlets = mudlets
        self.preview = preview
        self.otherRgb = otherRgb
        self.onPick = onPick
        _initial = State(initialValue: initial)
        _rgb = State(initialValue: initial)
        _hsb = State(initialValue: Hsb.of(initial))
        _typed = State(initialValue: colourName(initial))
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in form(proxy) }
                .staysForAGame(typed: typed != colourName(initial))
        }
    }

    /// A row out of sight is not made, and takes no focus
    private func go(to stop: Stop?, _ proxy: ScrollViewProxy) {
        proxy.scrollTo(stop == .hue ? Row.hue : Row.picks)
        going?.cancel()
        going = Task {
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
            self.stop = stop
        }
    }

    /// The hue to the foot, so that the square over it is in sight and made
    private func goToSquare(_ proxy: ScrollViewProxy) {
        proxy.scrollTo(Row.hue, anchor: .bottom)
        going?.cancel()
        going = Task {
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
            onSquare = true
        }
    }

    /// A colour of the player's own takes the focus from the quick pick it was on, whose Return would put that one back
    private func leavePicks() {
        going?.cancel()
        if case .pick = stop { stop = nil }
    }

    private func form(_ proxy: ScrollViewProxy) -> some View {
        Form {
            Section {
                PreviewRow(rgb: rgb, preview: preview, otherRgb: otherRgb)
            }
            Section {
                QuickPicks(rgb: rgb, mudlets: mudlets, okTakesReturn: typedIsWhole, stop: $stop) { picked in
                    // One tapped takes the focus from the one that has it, whose Return would put that one back
                    if case .pick = stop { stop = .pick(picked) }
                    take(picked)
                }
                .id(Row.picks)
            } header: {
                Text(.colourDialogQuickPicks).sectionHeading().accessibilityAddTraits(.isHeader)
            }
            Section {
                SaturationBrightness(hsb: hsb, onChange: takeHsb) { back in
                    go(to: back ? ColourDialogPicks.picks(mudlets: mudlets).first.map { .pick($0) } : .hue, proxy)
                }
                .focused($onSquare)
                // The arrows come to it below the fold, at the larger text sizes, and the hue is not made there yet
                .onChange(of: onSquare) { if onSquare { proxy.scrollTo(Row.hue) } }
                HueBar(
                    hsb: hsb,
                    onHue: { takeHsb(Hsb(hue: $0, saturation: hsb.saturation, brightness: hsb.brightness)) },
                    onBack: { goToSquare(proxy) }
                )
                .focused($stop, equals: .hue)
                .id(Row.hue)
                typedName
            } header: {
                Text(.colourDialogCustom).sectionHeading().accessibilityAddTraits(.isHeader)
            } footer: {
                Text(.colourDialogNameHint).sectionFooter()
            }
            Section {
                DisclosureGroup(isExpanded: $fineTuning) {
                    ForEach(Channel.allCases) { channel in
                        ChannelSlider(channel: channel, rgb: rgb) {
                            leavePicks()
                            take($0)
                        }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(.colourDialogFineTune)
                        if !fineTuning {
                            Text(.colourDialogFineTuneSummary)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        // For its reading `stop`: a row made since the dialog opened, as the hue is where it was out of sight, takes no
        // focus asked for by a state the dialog does not read
        .onChange(of: stop) {}
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    dismiss()
                } label: {
                    Text(.colourDialogCancel)
                }
                .keyboardShortcut(.cancelAction)
            }
            ToolbarItem(placement: .confirmationAction) {
                // OK takes only a whole colour, never the last one picked while the typed name is not one
                Button(action: pick) {
                    Text(.colourDialogOk)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!typedIsWhole)
            }
        }
    }

    private var typedName: some View {
        SettingsRowLayout {
            Text(.colourDialogName)
            TextField(
                text: Binding(
                    get: { typed },
                    set: { text in
                        typed = text
                        if let parsed = parseColourName(text) {
                            rgb = parsed
                            hsb = Hsb.of(parsed, previous: hsb)
                        }
                    })
            ) {
                Text(.colourDialogName)
            }
            .focused($typing)
            .font(.body.monospaced())
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .onSubmit {
                // The field takes Return before OK's default action can, so it does OK's work here
                if typedIsWhole {
                    pick()
                } else {
                    // Return ends the field's editing after onSubmit, which still finds it focused, so the focus is
                    // asked back on the next turn: a colour not yet whole is still being typed
                    Task { @MainActor in typing = true }
                }
            }
            if !typedIsWhole {
                Label {
                    Text(.colourDialogNameRefused)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                .font(.footnote)
            }
        }
    }

    private var typedIsWhole: Bool { parseColourName(typed) != nil }

    private func pick() {
        onPick(rgb)
        dismiss()
    }

    private func take(_ colour: Int) {
        rgb = colour
        hsb = Hsb.of(colour, previous: hsb)
        typed = colourName(colour)
    }

    private func takeHsb(_ colour: Hsb) {
        leavePicks()
        hsb = colour
        rgb = colour.toRgb()
        typed = colourName(rgb)
    }
}

/// The colours the dialog offers to tap, with their names: Mudlet's sixteen ANSI colours, then two greys between its
/// #000000, #808080, #c0c0c0 and #ffffff, with Mudlet's default first where it is none of them.
enum ColourDialogPicks {
    static let palette: [(rgb: Int, name: LocalizedStringResource?)] =
        AppSetting.ansiColours.map { setting -> (rgb: Int, name: LocalizedStringResource?) in
            (rgb: setting.defaultValue, name: SettingsText.label(setting.key))
        } + [
            (rgb: 0x404040, name: LocalizedStringResource.colourDialogDarkGrey),
            (rgb: 0xD3D3D3, name: LocalizedStringResource.colourDialogLightGrey),
        ]

    static func picks(mudlets: Int) -> [Int] {
        ColourPicking.quickPicks(palette: palette.map(\.rgb), mudlets: mudlets)
    }

    /// What VoiceOver reads for `pick`: its name, or its "#rrggbb" where it has none, and that it is Mudlet's default
    /// where it is.
    static func description(
        of pick: Int, mudlets: Int, palette: [(rgb: Int, name: LocalizedStringResource?)] = Self.palette
    ) -> String {
        let name = palette.first { $0.rgb == pick }?.name
        guard pick == mudlets else { return name.map { String(localized: $0) } ?? colourName(pick) }
        return String(localized: name.map { .colourDialogMudletsNamed(String(localized: $0)) } ?? .colourDialogMudlets)
    }
}

private struct PreviewRow: View {
    let rgb: Int
    let preview: ColourPreview
    let otherRgb: Int

    @Environment(AppEngine.self) private var appEngine: AppEngine?
    @ScaledMetric(relativeTo: .body) private var bodySize: CGFloat = 17

    var body: some View {
        let colours = preview.colours(rgb: rgb, otherRgb: otherRgb)
        let ratio = MapBehindText.contrast(colours.text, colours.background)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ColourSwatch(rgb: rgb, size: 48)
                Text(.settingsTextSizeSample)
                    .font((appEngine?.fonts.current ?? .device).font(size: bodySize))
                    .foregroundStyle(SettingsBinding.colour(colours.text))
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(SettingsBinding.colour(colours.background))
            }
            // Hidden from VoiceOver: the hex field names the colour and the line under it reads the contrast, which is
            // what the preview shows
            .accessibilityHidden(true)
            Text(.colourDialogContrast(ratio.formatted(.number.precision(.fractionLength(1)))))
            if ratio < MapBehindText.minContrast {
                Label {
                    Text(.colourDialogContrastLow)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                .font(.footnote)
            }
        }
    }
}

/// A colour in a rounded square, edged so it shows on a background of its own colour.
struct ColourSwatch: View {
    let rgb: Int
    var size: CGFloat = 32
    var edge: CGFloat = 1

    var body: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(SettingsBinding.colour(rgb))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.secondary, lineWidth: edge))
            .frame(width: size, height: size)
    }
}

/// A button for each colour, read by its name; the one that is `rgb` is marked, and read as selected.
private struct QuickPicks: View {
    let rgb: Int
    let mudlets: Int
    /// OK is disabled else
    let okTakesReturn: Bool
    let stop: FocusState<ColourDialog.Stop?>.Binding
    let onPick: (Int) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 4)], spacing: 4) {
            ForEach(ColourDialogPicks.picks(mudlets: mudlets), id: \.self) { pick in
                let selected = pick == rgb
                Button {
                    onPick(pick)
                } label: {
                    ZStack {
                        ColourSwatch(rgb: pick, size: 40, edge: selected ? 3 : 1)
                        if selected {
                            Image(systemName: "checkmark")
                                .fontWeight(.bold)
                                .foregroundStyle(ColourPicking.darkMarkReads(pick) ? Color.black : Color.white)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(ReachedByKeys())
                .buttonStyle(.plain)
                .focused(stop, equals: .pick(pick))
                // Before OK's default action, which has Return too, and gets it once the colour is picked: by a press of
                // its own, not by the one that picked it held
                .onKeyPress(.return, phases: [.down, .repeat]) { press in
                    if press.phase == .repeat { return .handled }
                    if selected, okTakesReturn { return .ignored }
                    onPick(pick)
                    return .handled
                }
                // A plain button draws no pointer hover of its own
                .hoverEffect(.lift)
                .accessibilityLabel(Text(verbatim: ColourDialogPicks.description(of: pick, mudlets: mudlets)))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

// From 0 at the start of `length` to 1 at its end, the start being the right in a right-to-left layout
private func fraction(_ at: CGFloat, _ length: CGFloat, rtl: Bool) -> Float {
    let share = Float(min(max(at / max(length, 1), 0), 1))
    return rtl ? 1 - share : share
}

/// White on a dark ring, so it shows on every colour.
private struct Thumb: View {
    var body: some View {
        ZStack {
            Circle().strokeBorder(.black, lineWidth: 4)
            Circle().inset(by: 1).strokeBorder(.white, lineWidth: 2)
        }
        .frame(width: 24, height: 24)
    }
}

/// Saturation across, brightness down, for the hue `hsb` has. VoiceOver, which cannot follow a finger over a square,
/// reads both values and has actions to step each; a hardware keyboard's arrows step them too, where iOS moves focus
/// by keyboard (an iPad's, or Full Keyboard Access).
private struct SaturationBrightness: View {
    let hsb: Hsb
    let onChange: (Hsb) -> Void
    /// Tab, true for the one before
    let onTab: (Bool) -> Void

    @Environment(\.layoutDirection) private var direction

    var body: some View {
        let rtl = direction == .rightToLeft
        let pure = SettingsBinding.colour(Hsb(hue: hsb.hue, saturation: 1, brightness: 1).toRgb())
        // Drawn left to right whatever the layout, and mirrored here, so the drag's place and the thumb's agree
        GeometryReader { geometry in
            let size = geometry.size
            ZStack(alignment: .topLeading) {
                LinearGradient(
                    colors: rtl ? [pure, .white] : [.white, pure], startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                let across = CGFloat(rtl ? 1 - hsb.saturation : hsb.saturation)
                Thumb().position(x: across * size.width, y: CGFloat(1 - hsb.brightness) * size.height)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    onChange(
                        Hsb(
                            hue: hsb.hue, saturation: fraction(drag.location.x, size.width, rtl: rtl),
                            brightness: 1 - fraction(drag.location.y, size.height, rtl: false)))
                })
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(height: 160)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .padding(.vertical, 4)
        .accessibilityElement()
        .accessibilityLabel(Text(.colourDialogSaturationBrightness))
        .accessibilityValue(
            Text(
                .colourDialogSaturationBrightnessValue(
                    Int((hsb.saturation * 100).rounded()), Int((hsb.brightness * 100).rounded())))
        )
        .accessibilityAction(named: Text(.colourDialogMoreSaturated)) { onChange(hsb.stepSaturation(by: 1)) }
        .accessibilityAction(named: Text(.colourDialogLessSaturated)) { onChange(hsb.stepSaturation(by: -1)) }
        .accessibilityAction(named: Text(.colourDialogBrighter)) { onChange(hsb.stepBrightness(by: 1)) }
        .accessibilityAction(named: Text(.colourDialogDarker)) { onChange(hsb.stepBrightness(by: -1)) }
        .focusable()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            // Right is more saturated in a left-to-right layout, as the square is drawn
            let towardEnd = (press.key == .rightArrow) != rtl
            switch press.key {
            case .upArrow: onChange(hsb.stepBrightness(by: 1))
            case .downArrow: onChange(hsb.stepBrightness(by: -1))
            default: onChange(hsb.stepSaturation(by: towardEnd ? 1 : -1))
            }
            return .handled
        }
        // iPadOS's own Tab stays here, with the arrows
        .onKeyPress(keys: [.tab]) { press in
            onTab(press.modifiers.contains(.shift))
            return .handled
        }
    }
}

/// A bar of every hue, which VoiceOver reads and adjusts as a slider, as do a hardware keyboard's arrows where iOS
/// moves focus by keyboard.
private struct HueBar: View {
    let hsb: Hsb
    let onHue: (Float) -> Void
    /// Shift-Tab
    let onBack: () -> Void

    @Environment(\.layoutDirection) private var direction

    // As many steps across the bar as across the square
    private static let step = 360 / Float(Hsb.steps)
    private static let hues = (0...6).map {
        SettingsBinding.colour(Hsb(hue: Float($0) * 60, saturation: 1, brightness: 1).toRgb())
    }

    var body: some View {
        let rtl = direction == .rightToLeft
        GeometryReader { geometry in
            let size = geometry.size
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: rtl ? Self.hues.reversed() : Self.hues, startPoint: .leading, endPoint: .trailing)
                    )
                    .frame(height: 24)
                    .position(x: size.width / 2, y: size.height / 2)
                let across = CGFloat(rtl ? 1 - hsb.hue / 360 : hsb.hue / 360)
                Thumb().position(x: across * size.width, y: size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    onHue(fraction(drag.location.x, size.width, rtl: rtl) * 360)
                })
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(height: 44)
        .accessibilityElement()
        .accessibilityLabel(Text(.colourDialogHue))
        .accessibilityValue(Text(.colourDialogHueValue(Int(hsb.hue.rounded()))))
        .accessibilityAdjustableAction { adjustment in
            switch adjustment {
            case .increment: stepHue(up: true)
            case .decrement: stepHue(up: false)
            @unknown default: break
            }
        }
        .focusable()
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
            stepHue(up: (press.key == .rightArrow) != rtl)
            return .handled
        }
        // iPadOS's own Shift-Tab stays here
        .onKeyPress(keys: [.tab]) { press in
            guard press.modifiers.contains(.shift) else { return .ignored }
            onBack()
            return .handled
        }
    }

    private func stepHue(up: Bool) {
        onHue(up ? min(hsb.hue + Self.step, 360) : max(hsb.hue - Self.step, 0))
    }
}

private enum Channel: Int, CaseIterable, Identifiable {
    case red = 16
    case green = 8
    case blue = 0

    var id: Int { rawValue }

    var name: LocalizedStringResource {
        switch self {
        case .red: .colourDialogRed
        case .green: .colourDialogGreen
        case .blue: .colourDialogBlue
        }
    }
}

/// One of red, green and blue, from 0 to 255, its amount over it.
private struct ChannelSlider: View {
    let channel: Channel
    let rgb: Int
    let onChange: (Int) -> Void

    var body: some View {
        let shift = channel.rawValue
        let amount = (rgb >> shift) & 0xFF
        VStack(alignment: .leading, spacing: 4) {
            Text(.colourDialogAmount(String(localized: channel.name), amount))
                .accessibilityHidden(true)
            Slider(
                value: Binding(
                    get: { Double(amount) },
                    set: { onChange(rgb & ~(0xFF << shift) | Int($0.rounded()) << shift) }),
                in: 0...255, step: 1
            ) {
                Text(channel.name)
            }
            .accessibilityValue(Text(amount, format: .number))
        }
    }
}
