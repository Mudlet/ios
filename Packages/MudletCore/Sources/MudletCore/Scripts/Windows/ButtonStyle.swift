// The style sheets of Mudlet's button bars and their buttons, as the app draws them: Android's
// protocol/ButtonStyle.kt, over LabelStyle.

/// What a bar's button is in, of what its style sheet's pseudo-states name: `checked` while a push-down button is down,
/// `pressed` while it is touched or its menu is open, and `enabled` while there is an engine to press it
public struct ButtonState: Sendable, Hashable {
    public var checked: Bool
    public var pressed: Bool
    public var enabled: Bool

    public init(checked: Bool = false, pressed: Bool = false, enabled: Bool = true) {
        self.checked = checked
        self.pressed = pressed
        self.enabled = enabled
    }
}

/// The room around a button's content, in the sheet's pixels: its `margin`, its `border`'s width and its `padding`
public struct ButtonRoom: Sendable, Hashable {
    public var margin: Edges
    public var border: Double
    public var padding: Edges

    public init(margin: Edges, border: Double, padding: Edges) {
        self.margin = margin
        self.border = border
        self.padding = padding
    }
}

/// What the app draws of a bar's button: `style`, the label style sheet's subset, from the button's own sheet over its
/// bar's, and the `padding` and `margin` those set; nil where they set none, which keeps the app's own spacing.
/// `nativeBorder` is whether the sheets leave the button its native frame, as `LabelStyle.nativeFrame` has it.
public struct ButtonStyle: Sendable, Hashable {
    public var style: LabelStyle
    public var padding: Edges?
    public var margin: Edges?
    public var nativeBorder: Bool

    public init(style: LabelStyle, padding: Edges?, margin: Edges?, nativeBorder: Bool) {
        self.style = style
        self.padding = padding
        self.margin = margin
        self.nativeBorder = nativeBorder
    }

    /// Whether the app draws its own button's colour under it: where the desktop draws its native button, with no
    /// background colour of the sheets'; a `background-image` alone is drawn over it, as over the desktop's. A sheet
    /// with a border of its own fills only with its background, so what is around the button shows through the rest.
    public var appFill: Bool { nativeBorder && style.background == nil }

    /// The room the button's margin, border and padding take where there is `width` by `height` of the sheet's pixels
    /// for them, with `padding` and `margin` where the sheets set none. Where they ask for more than there is, those
    /// across, or those down, all shrink by the same share to what there is: a sheet's lengths are made for a
    /// desktop's window, and a button whose content they push off the screen could be neither read nor touched.
    public func room(width: Double, height: Double, padding: Edges, margin: Edges) -> ButtonRoom {
        let inside = self.padding ?? padding
        let outside = self.margin ?? margin
        let border = style.drawnBorderWidth
        let across = Self.share(width, outside.left, outside.right, border, border, inside.left, inside.right)
        let down = Self.share(height, outside.top, outside.bottom, border, border, inside.top, inside.bottom)
        return ButtonRoom(
            margin: outside.shrunk(across: across, down: down), border: border * min(across, down),
            padding: inside.shrunk(across: across, down: down))
    }

    /// The colour of the button's text, 0xAARRGGBB, on the bar whose sheet `bar(_:)` read as `bar`. `appColour` is the
    /// opaque colour the app draws under the sheets': its button's where `appFill`, or else its bar's, and `appText`
    /// the app's text on it.
    ///
    /// Where the sheets drew what the text is on, a colour or an image, the text is in the sheets' `color`, as on the
    /// desktop, or, on a colour of theirs without one, in black or white, whichever reads on it. Where what it is on is
    /// the app's, which changes with the system's light or dark theme and which the sheets never saw, their `color` is
    /// drawn only where it reads on it, and the app's `appText` where it does not. Where a mostly see-through colour
    /// of the sheets' tints the app's, the text is on neither's colour: `appText` too is drawn only where it reads, and
    /// black or white where it does not.
    public func text(on bar: LabelStyle, appColour: Int, appText: Int) -> Int {
        let barFill = appFill ? nil : bar.background
        let under = barFill.map { Self.over($0, appColour) } ?? appColour
        let backdrop = style.background.map { Self.over($0, under) } ?? under
        let sheetsColour = Self.opaque(style.background) || Self.opaque(barFill)
        let sheetsImage =
            style.backgroundImage != nil || style.borderImage != nil
            || (!appFill && (bar.backgroundImage != nil || bar.borderImage != nil))
        let tinted = style.background != nil || barFill != nil
        func reads(_ argb: Int) -> Bool {
            Self.contrast(Self.blend(under: backdrop, argb), backdrop) >= Self.minContrast
        }
        if sheetsColour { return style.color ?? Self.blackOrWhite(backdrop) }
        if sheetsImage { return style.color ?? appText }
        if let colour = style.color, reads(colour) { return colour }
        return !tinted || reads(appText) ? appText : Self.blackOrWhite(backdrop)
    }
}

extension ButtonStyle {
    /// The style of a button with the sheet `buttonSheet` on a bar with `barSheet`, in `state`, as Mudlet's
    /// `TFlipButton` has it: the bar's sheet is on the bar's widgets, around the button, so its rules for a
    /// `QPushButton` and its bare declarations, which Qt reads as `* { }`, reach the button; the button's own sheet
    /// wins over its bar's whatever the rules' selectors, as Qt ranks a widget's own sheet over one it inherits.
    public static func of(bar barSheet: String, button buttonSheet: String, state: ButtonState) -> ButtonStyle {
        let states = states(state)
        let declarations =
            LabelStyle.declarations(barSheet, selectors: buttonSelectors, states: states)
            + LabelStyle.declarations(buttonSheet, selectors: buttonSelectors, states: states)
        // Told apart from a sheet's, of 0 too, as the parser bounds every length it reads and so never gives one NaN
        let unset = Edges(top: .nan, right: .nan, bottom: .nan, left: .nan)
        var read = LabelStyle.of(declarations, start: LabelStyle(padding: unset, margin: unset))
        let padding = read.padding.top.isNaN ? nil : read.padding
        let margin = read.margin.top.isNaN ? nil : read.margin
        read.padding = padding ?? .zero
        read.margin = margin ?? .zero
        return ButtonStyle(style: read, padding: padding, margin: margin, nativeBorder: read.nativeFrame)
    }

    /// What a bar draws of its own `sheet`: the widget Mudlet fills a bar with is a plain `QWidget`, so its bare
    /// declarations and its `QWidget` and `*` rules, ranked as a button's are, in the states of one at rest.
    public static func bar(_ sheet: String) -> LabelStyle {
        LabelStyle.of(LabelStyle.declarations(sheet, selectors: barSelectors, states: states(ButtonState())))
    }

    /// The pseudo-states Qt gives a `TFlipButton` by name, of those a touch screen has: it draws itself with a style
    /// option of its own, which is never `:off` or `:unchecked`, `:flat` or `:default`, nor horizontal, so always
    /// `:vertical`; it is `:active` while its window is, as the app's is while it is shown; and nothing is under a
    /// pointer or focused. A state not named here leaves its rule out.
    private static func states(_ state: ButtonState) -> [String: Bool] {
        let open = state.checked || state.pressed
        return [
            "checked": state.checked,
            "on": state.checked,
            "unchecked": false,
            "off": false,
            "pressed": state.pressed,
            "open": open,
            "closed": !open,
            "enabled": state.enabled,
            "disabled": !state.enabled,
            "hover": false,
            "focus": false,
            "flat": false,
            "default": false,
            "vertical": true,
            "horizontal": false,
            "active": true,
        ]
    }

    // TFlipButton has no Q_OBJECT, so Qt's selectors know it as a QPushButton
    private static let buttonSelectors: Set<String> = [
        "QPushButton", ".QPushButton", "QAbstractButton", "QWidget", "*",
    ]
    private static let barSelectors: Set<String> = ["QWidget", "*"]

    /// The share of the lengths `asked` that `room` has for them, counting none below 0: 1 where it has it all
    private static func share(_ room: Double, _ asked: Double...) -> Double {
        let sum = asked.reduce(0) { $0 + max($1, 0) }
        return sum > room ? max(room, 0) / sum : 1
    }

    // Over this relative luminance black stands out from a colour more than white does
    private static let blackOrWhiteLuminance = 0.179
    // WCAG's least contrast for text: Android's MapBehindText.MIN_CONTRAST
    private static let minContrast = 4.5

    private static func blackOrWhite(_ on: Int) -> Int {
        LabelStyle.luminance(on) > blackOrWhiteLuminance ? 0xFF00_0000 : 0xFFFF_FFFF
    }

    // WCAG's contrast ratio of two colours, from 1 to 21: Android's MapBehindText.contrast
    private static func contrast(_ a: Int, _ b: Int) -> Double {
        let la = LabelStyle.luminance(a)
        let lb = LabelStyle.luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    // A fill mostly see-through shows what is under it more than its own colour
    private static func opaque(_ fill: LabelFill?) -> Bool {
        guard let fill else { return false }
        let alphas = colours(fill).map { Double($0 >> 24 & 0xFF) / 255 }
        return alphas.reduce(0, +) / Double(alphas.count) >= 0.5
    }

    private static func colours(_ fill: LabelFill) -> [Int] {
        switch fill {
        case .solid(let argb): [argb]
        case .gradient(let g): g.stops.map(\.argb)
        }
    }

    /// `fill` drawn on the opaque `under`, as one 0xRRGGBB colour: a gradient's colours averaged
    private static func over(_ fill: LabelFill, _ under: Int) -> Int {
        let drawn = colours(fill).map { blend(under: under, $0) }
        var rgb = 0
        for shift in [16, 8, 0] {
            let average = Double(drawn.reduce(0) { $0 + ($1 >> shift & 0xFF) }) / Double(drawn.count)
            rgb |= roundToInt(average) << shift
        }
        return rgb
    }

    /// `argb` drawn at its own alpha on the opaque `under`
    private static func blend(under: Int, _ argb: Int) -> Int {
        LabelStyle.blend(under: under, over: argb, alpha: Float(argb >> 24 & 0xFF) / 255)
    }
}

extension Edges {
    fileprivate func shrunk(across: Double, down: Double) -> Edges {
        Edges(top: top * down, right: right * across, bottom: bottom * down, left: left * across)
    }
}
