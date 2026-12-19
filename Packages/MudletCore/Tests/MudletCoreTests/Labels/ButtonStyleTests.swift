import Testing
@testable import MudletCore

/// The style sheet subset the app draws of a bar's button and of the bar
struct ButtonStyleTests {
    private let up = ButtonState()

    private func background(_ barSheet: String, _ buttonSheet: String, _ state: ButtonState = ButtonState()) -> LabelFill? {
        ButtonStyle.of(barSheet, buttonSheet, state).style.background
    }

    @Test func aButtonsOwnSheetIsOverItsBarsWhateverTheSelectors() {
        let bar = "QPushButton { background-color: #000080; color: #ffff00; font-size: 9pt }"
        let plain = ButtonStyle.of(bar, "", up).style
        #expect(plain.background == solid(0xFF00_0080))
        #expect(plain.color == 0xFFFF_FF00)
        #expect(plain.fontSizePx == 12)
        // The button's bare declaration, Qt's `* { }`, ranks below the bar's QPushButton rule within one sheet, but its
        // own sheet is over the bar's; what it does not set it still takes from the bar
        let own = ButtonStyle.of(bar, "background-color: #800000", up).style
        #expect(own.background == solid(0xFF80_0000))
        #expect(own.color == 0xFFFF_FF00)
    }

    @Test func aBarsBareDeclarationsAndWidgetRulesReachItsButtons() {
        #expect(background("background-color: #202020", "") == solid(0xFF20_2020))
        #expect(background("QWidget { background-color: #202020 }", "") == solid(0xFF20_2020))
        #expect(background("QAbstractButton { background-color: #202020 }", "") == solid(0xFF20_2020))
        #expect(background(".QPushButton { background-color: #202020 }", "") == solid(0xFF20_2020))
        // A rule for another widget, one by object name and one for a part of the button are not the button's
        #expect(background("QLabel { background: red } QToolButton { background: red } #flipButton_1 { background: red } QPushButton::menu-indicator { background: red }", "") == nil)
        // Within a sheet a rule for the button ranks over `*`, wherever it is
        #expect(background("QPushButton { background-color: #000080 } * { background-color: #202020 }", "") == solid(0xFF00_0080))
    }

    @Test func aBarsAndAButtonsSheetIsItsRulesOrItsBareDeclarationsToo() {
        let navy = solid(0xFF00_0080)
        let red = solid(0xFFFF_0000)
        // Qt reads a sheet's rules up to what is not one, so not what follows them, a `*` rule either
        #expect(background("", "* { background: navy } background: red") == navy)
        #expect(background("* { background: navy } background: red", "") == navy)
        #expect(ButtonStyle.bar("* { background: navy } background: red").background == navy)
        #expect(background("", "QPushButton { color: yellow } background: red") == nil)
        #expect(ButtonStyle.bar("QWidget { color: yellow } background: red").background == nil)
        // One that starts with bare declarations is those and none of its rules
        #expect(background("", "background: red; QPushButton { background: navy }") == red)
        #expect(ButtonStyle.bar("background: red; QWidget { background: navy }").background == red)
        // A rule with a pseudo-state after them reads as a declaration with a brace after it, which loses them all
        #expect(background("background: red; QPushButton:checked { background: navy }", "", ButtonState(checked: true)) == nil)
        // What Qt cannot read of a rule loses it and all after it, here for want of a `;`
        #expect(background("", "QPushButton { color: yellow\n background: red } QPushButton { background: navy }") == nil)
        #expect(ButtonStyle.bar("QWidget { color: yellow\n background: red } QWidget { background: navy }").background == nil)
    }

    @Test func rulesRankAsQtRanksThem() {
        let down = ButtonState(checked: true)
        // A class and a pseudo-state each count as much as each other, and more than a type, wherever the rules are
        #expect(background("", ".QPushButton { background: #000080 } QPushButton:checked { background: #006400 }", down) == solid(0xFF00_6400))
        #expect(background("", ".QPushButton { background: #000080 } QPushButton { background: #006400 }") == solid(0xFF00_0080))
        #expect(background("", "QPushButton:checked:!pressed { background: #006400 } .QPushButton:checked { background: #000080 }", down) == solid(0xFF00_6400))
        // A rule for a group ranks as the most specific of its selectors that apply
        #expect(background("", "*, QPushButton:checked { background: #006400 } QPushButton { background: #000080 }", down) == solid(0xFF00_6400))
        // Pseudo-states are read whatever their case, and a rule negating one the app does not know is skipped too
        #expect(background("", "QPushButton:CHECKED { background: #006400 }", down) == solid(0xFF00_6400))
        #expect(background("", "QPushButton:!selected { background: #006400 }") == nil)
    }

    @Test func aPushDownButtonsCheckedRuleWinsWhileItIsDownWhereverItIs() {
        let sheet = "QPushButton:checked { background-color: #006400 } QPushButton { background-color: #000080; color: white }"
        #expect(background("", sheet) == solid(0xFF00_0080))
        let down = ButtonStyle.of("", sheet, ButtonState(checked: true)).style
        #expect(down.background == solid(0xFF00_6400))
        #expect(down.color == 0xFFFF_FFFF)
        // Qt's other names for it, and its negation
        #expect(background("QPushButton:on { background: #006400 }", "", ButtonState(checked: true)) == solid(0xFF00_6400))
        #expect(background("QPushButton:!checked { background: #000080 }", "") == solid(0xFF00_0080))
        #expect(background("QPushButton:!checked { background: #000080 }", "", ButtonState(checked: true)) == nil)
        // As in the bar's sheet: the button's own sheet is still over it
        #expect(background("QPushButton:checked { background: #006400 }", "background: #800000", ButtonState(checked: true)) == solid(0xFF80_0000))
    }

    @Test func aTouchScreensStatesPickTheRules() {
        let sheet = "QPushButton:pressed { background: #111111 } QPushButton:hover { color: red } QPushButton:focus { color: red } " +
            "QPushButton:disabled { color: gray } QPushButton:!hover { font-size: 20px } QPushButton:selected { color: red }"
        let idle = ButtonStyle.of("", sheet, up).style
        #expect(idle.background == nil)
        // Nothing is under a pointer or focused on a touch screen, and a state the app does not know is skipped
        #expect(idle.color == nil)
        #expect(idle.fontSizePx == 20)
        #expect(ButtonStyle.of("", sheet, ButtonState(pressed: true)).style.background == solid(0xFF11_1111))
        #expect(ButtonStyle.of("", sheet, ButtonState(enabled: false)).style.color == 0xFF80_8080)
        #expect(ButtonStyle.of("", "QPushButton:enabled { color: green }", up).style.color == 0xFF00_8000)
        #expect(ButtonStyle.of("", "QPushButton:enabled { color: green }", ButtonState(enabled: false)).style.color == nil)
        // Open while down or pressed, as Qt reads a button's state; never unchecked, flat or default, as TFlipButton draws itself
        let open = "QPushButton:open { background: #222222 } QPushButton:closed { background: #333333 } QPushButton:unchecked { color: red } " +
            "QPushButton:off { color: red } QPushButton:flat { color: red } QPushButton:default { color: red }"
        #expect(background("", open) == solid(0xFF33_3333))
        #expect(background("", open, ButtonState(checked: true)) == solid(0xFF22_2222))
        #expect(background("", open, ButtonState(pressed: true)) == solid(0xFF22_2222))
        #expect(ButtonStyle.of("", open, up).style.color == nil)
        // Every TFlipButton is vertical, and the app's window is active while a button shows
        let placed = "QPushButton:vertical { background: #444444 } QPushButton:horizontal { color: red } QPushButton:!vertical { color: red } " +
            "QPushButton:active { font-size: 20px } QPushButton:!active { font-size: 30px }"
        let vertical = ButtonStyle.of("", placed, up).style
        #expect(vertical.background == solid(0xFF44_4444))
        #expect(vertical.color == nil)
        #expect(vertical.fontSizePx == 20)
        // A state alone is the universal selector's
        #expect(background("", ":checked { background: #006400 }", ButtonState(checked: true)) == solid(0xFF00_6400))
    }

    @Test func paddingAndMarginAreTheAppsUnlessASheetSetsThem() {
        let none = ButtonStyle.of("color: red", "background: blue", up)
        #expect(none.padding == nil)
        #expect(none.margin == nil)
        let zero = ButtonStyle.of("padding: 0px", "margin: 0", up)
        #expect(zero.padding == .zero)
        #expect(zero.margin == .zero)
        #expect(ButtonStyle.of("padding: 5px", "padding: 1px 2px", up).padding == Edges(1, 2, 1, 2))
        // A value that is not a length leaves it unset
        #expect(ButtonStyle.of("", "padding: wide", up).padding == nil)
        // One in a unit Qt does not read a box in is 0, set
        #expect(ButtonStyle.of("padding: 5px", "padding: 30pt", up).padding == .zero)
    }

    @Test func aShorthandSetsWhatItDoesNotNameBackToNoneAcrossRules() {
        let bar = "QPushButton { background: #000080 url(tile.png); border: 2px solid red; border-radius: 4px }"
        let down = ButtonStyle.of(bar, "QPushButton:checked { background: #006400; border: none }", ButtonState(checked: true)).style
        #expect(down.background == solid(0xFF00_6400))
        #expect(down.backgroundImage == nil)
        #expect(down.drawnBorderWidth == 0)
        #expect(down.borderColor == nil)
        // What the shorthands do not cover stays
        #expect(down.borderRadius == 4)
        // `background-image: none` in a rule over it does not take the bar's image away, as it does not in Qt
        let tiled = ButtonStyle.of(bar, "QPushButton:checked { background-image: none; background-color: #006400 }", ButtonState(checked: true)).style
        #expect(tiled.background == solid(0xFF00_6400))
        #expect(tiled.backgroundImage == "tile.png")
    }

    @Test func aSizeOfNothingKeepsTheBarsAndARadiusBelowNothingIsNone() {
        let style = ButtonStyle.of("QPushButton { font-size: 9pt; border-radius: 6px }", "font-size: 0px; border-radius: -3px", up).style
        #expect(style.fontSizePx == 12)
        #expect(style.borderRadius == 0)
    }

    @Test func theAppsButtonIsDrawnOnlyWhereTheSheetsLeaveItsNativeFrame() {
        func of(_ bar: String, _ button: String) -> ButtonStyle { ButtonStyle.of(bar, button, up) }
        #expect(of("color: red", "background-image: url(tile.png); padding: 4px").nativeBorder)
        #expect(of("color: red", "").appFill)
        // A style for the top edge but `native`, a radius, or a border image, is a frame of the sheets', and the bar's
        // reach the button; each as Qt 6.4.2 draws a QPushButton
        let gone = [
            "border: none", "border: 2px solid red", "border-style: solid", "border-top: 3px solid red", "border-top-style: solid",
            "border-radius: 4px", "border-radius: 0", "border-top-left-radius: 0", "border-image: url(b.png)",
        ]
        for sheet in gone {
            #expect(!of("", sheet).nativeBorder, "\(sheet)")
            #expect(!of("", sheet).appFill, "\(sheet)")
            #expect(!of("QWidget { \(sheet) }", "").nativeBorder, "\(sheet)")
            #expect(of("", sheet).style.drawsBox, "\(sheet)")
        }
        // Qt keeps its native frame under the other edges' styles, the border's colour and width, and a negative radius
        let kept = [
            "border-color: red", "border-left-color: red", "border-width: 0", "border-width: 3px; border-color: red", "border-left: 3px solid red",
            "border-bottom-style: solid", "border-style: native", "border: native", "border: 3px native red", "border-top-style: native", "border-radius: -3px",
        ]
        for sheet in kept {
            #expect(of("", sheet).nativeBorder, "\(sheet)")
            #expect(of("", sheet).appFill, "\(sheet)")
            #expect(of("QWidget { \(sheet) }", "").nativeBorder, "\(sheet)")
            #expect(!of("", sheet).style.drawsBox, "\(sheet)")
            #expect(of("", sheet).style.drawnBorderWidth == 0, "\(sheet)")
        }
        // A background of the sheets' is drawn instead of the app's, frame or not
        let filled = of("", "background: #000080")
        #expect(filled.nativeBorder)
        #expect(!filled.appFill)
        // A rule that does not apply sets nothing
        #expect(of("QPushButton:pressed { border: none }", "").nativeBorder)
        // `border-image: none` makes no frame, and takes away the one a rule before it made, as Qt draws them
        #expect(of("", "border-image: none").appFill)
        let unframed = of("QPushButton { border-image: url(frame.png) }", "border-image: none")
        #expect(unframed.appFill)
        #expect(unframed.style.borderImage == nil)
    }

    @Test func theTextIsTheSheetsWhereItReadsOnTheAppsColourInEitherTheme() {
        let light = 0xFFE0_E0E0
        let dark = 0xFF30_3030
        let onLight = 0xFF1A_1A1A
        let onDark = 0xFFEE_EEEE
        let bare = LabelStyle()
        let navy = ButtonStyle.of("", "color: #000080", up)
        #expect(navy.text(bar: bare, appColour: light, appText: onLight) == 0xFF00_0080)
        #expect(navy.text(bar: bare, appColour: dark, appText: onDark) == onDark)
        let yellow = ButtonStyle.of("", "color: #ffff00", up)
        #expect(yellow.text(bar: bare, appColour: light, appText: onLight) == onLight)
        #expect(yellow.text(bar: bare, appColour: dark, appText: onDark) == 0xFFFF_FF00)
        #expect(ButtonStyle.of("", "", up).text(bar: bare, appColour: dark, appText: onDark) == onDark)
        // With nothing of the sheets' on it the app's own pair is the theme's to choose, whatever its contrast
        #expect(ButtonStyle.of("", "", up).text(bar: bare, appColour: 0xFF80_8080, appText: 0xFF90_9090) == 0xFF90_9090)
        // A see-through fill of the sheets' shows the app's colour through it
        #expect(ButtonStyle.of("", "background: rgba(255, 255, 255, 20); color: #000080", up).text(bar: bare, appColour: dark, appText: onDark) == onDark)
        // A see-through `color` is read as it is drawn, mixed into what it is on
        #expect(ButtonStyle.of("", "color: rgba(0, 0, 0, 40)", up).text(bar: bare, appColour: light, appText: onLight) == onLight)
        #expect(ButtonStyle.of("", "color: rgba(0, 0, 0, 221)", up).text(bar: bare, appColour: light, appText: onLight) == 0xDD00_0000)
    }

    @Test func onASeeThroughColourOverTheAppsTheTextIsWhateverReads() {
        let light = 0xFFE0_E0E0
        let dark = 0xFF30_3030
        let onLight = 0xFF1A_1A1A
        let onDark = 0xFFEE_EEEE
        let black = 0xFF00_0000
        let white = 0xFFFF_FFFF
        let bare = LabelStyle()
        // Under half see-through black, the bar's and then the button's, the app's light colour is a dark grey, where
        // its own dark text no longer reads; under the one layer it is a mid grey, where black just does
        let dim = "QWidget { background-color: rgba(0, 0, 0, 120) }"
        #expect(ButtonStyle.of(dim, "border: none", up).text(bar: ButtonStyle.bar(dim), appColour: light, appText: onLight) == white)
        #expect(ButtonStyle.of("", "background-color: rgba(0, 0, 0, 120)", up).text(bar: bare, appColour: light, appText: onLight) == black)
        // And under half see-through white its dark colour is a mid grey
        #expect(ButtonStyle.of("", "background-color: rgba(255, 255, 255, 127)", up).text(bar: bare, appColour: dark, appText: onDark) == black)
        // A colour of the sheets' that does not read there is not swapped for one of the app's that reads worse
        #expect(ButtonStyle.of(dim, "border: none; color: #707070", up).text(bar: ButtonStyle.bar(dim), appColour: light, appText: onLight) == white)
        // Theirs where it reads, and the app's where that still does
        #expect(ButtonStyle.of(dim, "border: none; color: #ffff00", up).text(bar: ButtonStyle.bar(dim), appColour: light, appText: onLight) == 0xFFFF_FF00)
        #expect(ButtonStyle.of("", "background-color: rgba(255, 255, 255, 20)", up).text(bar: bare, appColour: dark, appText: onDark) == onDark)
    }

    @Test func onWhatTheSheetsDrewTheTextIsTheirsOrBlackOrWhite() {
        let dark = 0xFF30_3030
        let onDark = 0xFFEE_EEEE
        func text(_ bar: String, _ button: String, on: LabelStyle = LabelStyle()) -> Int {
            ButtonStyle.of(bar, button, up).text(bar: on, appColour: dark, appText: onDark)
        }
        #expect(text("", "background: white") == 0xFF00_0000)
        // Black on a mid grey just light enough for it, white on one just too dark
        #expect(text("", "background: #808080") == 0xFF00_0000)
        #expect(text("", "background: #707070") == 0xFFFF_FFFF)
        // Their colour, as on the desktop, even where it reads badly
        #expect(text("", "background: #000080; color: #111111") == 0xFF11_1111)
        // An image of theirs, whatever it shows: their colour, or the app's text without one
        #expect(text("", "border-image: url(b.png)") == onDark)
        #expect(text("", "border-image: url(b.png); color: #111111") == 0xFF11_1111)
        #expect(text("", "background-image: url(t.png); color: #111111") == 0xFF11_1111)
        // The bar's image shows behind a frame of the sheets', and not behind the app's button
        let tiled = "QWidget { background-image: url(t.png) }"
        #expect(text(tiled, "background: none; border: none; color: #111111", on: ButtonStyle.bar(tiled)) == 0xFF11_1111)
        #expect(text(tiled, "background: none; color: #111111", on: ButtonStyle.bar(tiled)) == onDark)
    }

    @Test func aFrameOfTheSheetsShowsTheBarBehindTheText() {
        let light = 0xFFE0_E0E0
        let onLight = 0xFF1A_1A1A
        let barSheet = "QWidget { background: #202020 }"
        let bar = ButtonStyle.bar(barSheet)
        // The button's own `background: none` leaves the bar's colour to the bar; with no frame of its own the app's
        // button is drawn over it, so the bar is not what the text is on: yellow reads on the bar, not on the button
        let native = ButtonStyle.of(barSheet, "background: none; color: #ffff00", up)
        #expect(native.appFill)
        #expect(native.text(bar: bar, appColour: light, appText: onLight) == onLight)
        #expect(ButtonStyle.of(barSheet, "background: none", up).text(bar: bar, appColour: light, appText: onLight) == onLight)
        // With one, the bar is: white on its dark grey, and the sheets' colour there as they set it
        let framed = ButtonStyle.of(barSheet, "background: none; border: none", up)
        #expect(!framed.appFill)
        #expect(framed.text(bar: bar, appColour: light, appText: onLight) == 0xFFFF_FFFF)
        #expect(ButtonStyle.of(barSheet, "background: none; border: none; color: #000080", up).text(bar: bar, appColour: light, appText: onLight) == 0xFF00_0080)
        // On a bar of the app's colour the sheets' colour is drawn only where it reads
        #expect(ButtonStyle.of("", "border: none; color: #ffff00", up).text(bar: LabelStyle(), appColour: light, appText: onLight) == onLight)
    }

    @Test func noLengthOfAButtonsOrABarsIsLongerThanAScreenCouldShow() {
        let huge = ButtonStyle.of("", "padding: 50000px; margin: 0 60000px; border: 1000000px solid red; font-size: 100000px", up)
        #expect(huge.padding == Edges(4096, 4096, 4096, 4096))
        #expect(huge.margin == Edges(0, 4096, 0, 4096))
        #expect(huge.style.drawnBorderWidth == 4096)
        #expect(huge.style.fontSizePx == 4096)
        #expect(ButtonStyle.bar("border: 70000px solid red").drawnBorderWidth == 4096)
        #expect(ButtonStyle.of("", "padding: 1px 2px 3px 4px", up).padding == Edges(1, 2, 3, 4))
        // A radius of 39 digits is a float, and infinite once a screen's density multiplies it, which no corner may be
        let round = "border-radius: 2" + String(repeating: "0", count: 38) + "px"
        #expect(ButtonStyle.of("", round, up).style.borderRadius == 4096)
        #expect(ButtonStyle.of("QPushButton { \(round) }", "", up).style.borderRadius == 4096)
        #expect(ButtonStyle.bar("\(round); background: red").borderRadius == 4096)
    }

    @Test func aButtonsRoomShrinksToWhatItsPlaceHas() {
        let appPadding = Edges(0, 12, 0, 12)
        let appMargin = Edges(2, 2, 2, 2)
        func room(_ sheet: String, _ width: Float, _ height: Float) -> ButtonRoom {
            ButtonStyle.of("", sheet, up).room(width: width, height: height, padding: appPadding, margin: appMargin)
        }
        // The app's own spacing where the sheets set none, and the sheets' as they set it where the place has the room
        #expect(room("color: red", 312, 400) == ButtonRoom(margin: appMargin, border: 0, padding: appPadding))
        #expect(
            room("margin: 10px 20px; border: 3px solid red; padding: 1px 2px 3px 4px", 312, 400)
                == ButtonRoom(margin: Edges(10, 20, 10, 20), border: 3, padding: Edges(1, 2, 3, 4))
        )
        #expect(room("border: 3px", .infinity, .nan) == ButtonRoom(margin: appMargin, border: 0, padding: appPadding))
        // Qt draws its native button where the top edge is native, and none of the others' border
        #expect(room("background: blue; border: 6px solid red; border-top-style: native", 312, 400) == ButtonRoom(margin: appMargin, border: 0, padding: appPadding))
        // Across, 800 are asked of 200, so each gets a quarter; down there is room for all 220
        #expect(
            room("margin: 10px 100px; border: 100px solid red; padding: 0 200px", 200, 400)
                == ButtonRoom(margin: Edges(10, 25, 10, 25), border: 25, padding: Edges(0, 50, 0, 50))
        )
        // Lengths at their longest take no more than there is, either way, and nothing where there is nothing
        for (width, height) in [(Float(312), Float(500)), (500, 312), (0, 0), (-48, 100)] {
            let huge = room("margin: 99999px; border: 99999px solid red; padding: 99999px", width, height)
            let across = huge.margin.left + huge.margin.right + 2 * huge.border + huge.padding.left + huge.padding.right
            let down = huge.margin.top + huge.margin.bottom + 2 * huge.border + huge.padding.top + huge.padding.bottom
            #expect(across <= max(width, 0) + 0.01, "\(across) of \(width)")
            #expect(down <= max(height, 0) + 0.01, "\(down) of \(height)")
            #expect([huge.border, huge.margin.left, huge.margin.top, huge.padding.right, huge.padding.bottom].allSatisfy { $0 >= 0 }, "\(huge)")
        }
        let wide = room("margin: 0 99999px; padding: 0 99999px", 312, 500)
        #expect(abs(wide.margin.left + wide.margin.right + wide.padding.left + wide.padding.right - 312) <= 0.01)
        // A margin below nothing gives the rest no room: the padding's 200 are asked of 150 across, and fit down
        #expect(room("margin: -50px; padding: 100px", 150, 200) == ButtonRoom(margin: Edges(-50, -37.5, -50, -37.5), border: 0, padding: Edges(100, 75, 100, 75)))
    }

    @Test func aBarDrawsItsWidgetsRulesButNotAButtonsOnes() {
        let bar = ButtonStyle.bar(
            "* { background-color: #202020; border: 1px solid white } QPushButton { background-color: #000080 } QWidget:hover { background: red } " +
                "QWidget { border-radius: 4px }"
        )
        #expect(bar.background == solid(0xFF20_2020))
        #expect(bar.drawnBorderWidth == 1)
        #expect(bar.borderRadius == 4)
        #expect(ButtonStyle.bar("background: #202020").background == solid(0xFF20_2020))
        // Ranked as a button's sheet is: the widget's rule over `*` wherever it is, and nothing is under a pointer
        #expect(ButtonStyle.bar("QWidget { background: #202020 } * { background: red }").background == solid(0xFF20_2020))
        #expect(ButtonStyle.bar("QWidget:!hover { background: #202020 }").background == solid(0xFF20_2020))
    }

    @Test func aBarsBorderTakesNoMoreThanThereIs() {
        func border(_ sheet: String, _ width: Float, _ height: Float) -> Float {
            ButtonStyle.barBorder(ButtonStyle.bar(sheet), width: width, height: height)
        }
        #expect(border("border: 3px solid red", 312, 400) == 3)
        #expect(border("border: 3px", 312, 400) == 0)
        // Its two sides across and its two down each take no more than there is, the less of the two
        #expect(border("border: 100px solid red", 100, 400) == 50)
        #expect(border("border: 100px solid red", 400, 40) == 20)
        for (width, height) in [(Float(0), Float(0)), (-48, 100), (100, -48)] {
            #expect(border("border: 99999px solid red", width, height) == 0)
        }
        #expect(border("border: 3px solid red", .infinity, .nan) == 3)
    }
}
