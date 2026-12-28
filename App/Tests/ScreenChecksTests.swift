import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing
import UIKit

@testable import Mudlet

// The in-process screen checks: each shown red by a screen broken for it, then the app's screens, each in the ways the
// UI tests check them. One at a time: each shows a window of its own, made key, which another test's would cover
@MainActor
@Suite(.serialized)
struct ScreenChecksTests {
    private func found(_ view: some View) async throws -> Set<ScreenAudit.Check> {
        let (elements, bounds) = try await ScreenHost.show(view, .plain)
        #expect(!elements.isEmpty, "no accessibility elements")
        return Set(ScreenAudit.findings(elements, inside: bounds).map(\.check))
    }

    private var heading: some View { Text(verbatim: "Heading").accessibilityAddTraits(.isHeader) }

    @Test func aScreenWithAHeadingAndALabelledControlPasses() async throws {
        let screen = VStack {
            heading
            Button {
            } label: {
                Text(verbatim: "Go").frame(width: 60, height: 44)
            }
        }
        #expect(try await found(screen).isEmpty)
    }

    @Test func aControlWithNoWordsIsFound() async throws {
        let screen = VStack {
            heading
            Color.red.frame(width: 44, height: 44).accessibilityAddTraits(.isButton).onTapGesture {}
        }
        #expect(try await found(screen) == [.unlabelled])
    }

    @Test func aControlSmallerThanAFingerIsFound() async throws {
        let screen = VStack {
            heading
            Button {
            } label: {
                Color.red.frame(width: 10, height: 10)
            }
            .accessibilityLabel(Text(verbatim: "Tiny"))
        }
        #expect(try await found(screen) == [.smallTarget])
    }

    @Test func aTextFieldNamedOnlyByItsPlaceholderIsFound() async throws {
        let screen = VStack {
            heading
            TextField(text: .constant("23")) { Text(verbatim: "Port") }.frame(height: 44)
        }
        #expect(try await found(screen) == [.unlabelled])
    }

    // On frames of the test's own, as iOS draws no field as low as the lowest
    @Test func aTextFieldALineHighNeedsRoomAroundIt() {
        func checks(gap: CGFloat, width: CGFloat = 200, height: CGFloat = 20) -> [ScreenAudit.Check] {
            let window = CGRect(x: 0, y: 0, width: 400, height: 800)
            let title = ScreenAudit.Element(
                label: "Heading", value: "", traits: .header, frame: CGRect(x: 0, y: 0, width: 200, height: 20))
            let fields = (0..<2).map { row in
                ScreenAudit.Element(
                    label: "Field", value: "typed", traits: [],
                    frame: CGRect(x: 0, y: 100 + CGFloat(row) * (height + gap), width: width, height: height),
                    textEntry: true)
            }
            return ScreenAudit.findings([title] + fields, inside: window).map(\.check)
        }
        #expect(checks(gap: 30).isEmpty)
        // Their middles 23 points apart, a point too near
        #expect(checks(gap: 3) == [.smallTarget, .smallTarget])
        #expect(checks(gap: 30, width: 8) == [.smallTarget, .smallTarget])
        #expect(checks(gap: 30, height: 10) == [.smallTarget, .smallTarget])
    }

    @Test func aScreenWithNoHeadingIsFound() async throws {
        #expect(try await found(Text(verbatim: "Nothing to name it")) == [.noHeading])
    }

    @Test func controlsOverEachOtherAreFound() async throws {
        let screen = VStack {
            heading
            ZStack {
                Button {
                } label: {
                    Text(verbatim: "One").frame(width: 80, height: 44)
                }
                Button {
                } label: {
                    Text(verbatim: "Two").frame(width: 80, height: 44)
                }
                .offset(x: 40)
            }
        }
        #expect(try await found(screen) == [.overlappingControls])
    }

    @Test func aControlExactlyOverAnotherIsFound() async throws {
        let screen = VStack {
            heading
            ZStack {
                Button {
                } label: {
                    Text(verbatim: "Under").frame(width: 80, height: 44)
                }
                Button {
                } label: {
                    Text(verbatim: "Over").frame(width: 80, height: 44)
                }
            }
        }
        #expect(try await found(screen) == [.overlappingControls])
    }

    @Test func aRowUnderABarIsCoveredUnlessItsListScrollsItClear() {
        // A row from 700 to 780, a bar 50 high from `bar` down, in a list shown from 100 to `foot`
        func covered(
            up: CGFloat, down: CGFloat = 0, bar: CGFloat = 760, foot: CGFloat = 860, scrolls: Bool = true
        ) -> Bool {
            let shown = CGRect(x: 0, y: 100, width: 400, height: foot - 100)
            let row = ScreenAudit.Element(
                label: "Row", value: "", traits: .button, frame: CGRect(x: 0, y: 700, width: 400, height: 80),
                travels: scrolls ? [ScreenAudit.Travel(up: up, down: down, shown: shown)] : [])
            let over = ScreenAudit.Element(
                label: "Bar", value: "", traits: .button, frame: CGRect(x: 20, y: bar, width: 360, height: 50))
            let window = CGRect(x: 0, y: 0, width: 400, height: 860)
            return ScreenAudit.findings([row, over], inside: window).contains { $0.check == .overlappingControls }
        }
        #expect(!covered(up: 20))
        #expect(covered(up: 10), "a last row its list does not scroll clear")
        #expect(covered(up: 0, scrolls: false), "a row that does not scroll")
        #expect(!covered(up: 0, down: 60, bar: 690), "one that scrolls down from under it")
        #expect(covered(up: 0, down: 200, bar: 740, foot: 780), "no room under a bar at the foot")
    }

    @Test func aRowUnderABarAtTheTopIsCoveredWhereItHasNowhereToGo() {
        let shown = CGRect(x: 0, y: 100, width: 400, height: 700)
        let row = ScreenAudit.Element(
            label: "First", value: "", traits: .button, frame: CGRect(x: 0, y: 100, width: 400, height: 60),
            travels: [ScreenAudit.Travel(up: 900, down: 0, shown: shown)])
        let bar = ScreenAudit.Element(
            label: "Search", value: "", traits: .searchField, frame: CGRect(x: 20, y: 90, width: 360, height: 50))
        let checks = ScreenAudit.findings([row, bar], inside: CGRect(x: 0, y: 0, width: 400, height: 860)).map(\.check)
        #expect(checks.contains(.overlappingControls))
    }

    @Test func aListInsideAnotherIsCoveredByWhatScrollsWithIt() {
        let outer = ScreenAudit.Travel(up: 900, down: 0, shown: CGRect(x: 0, y: 100, width: 400, height: 700))
        let inner = ScreenAudit.Travel(up: 0, down: 0, shown: CGRect(x: 0, y: 200, width: 400, height: 200))
        let over = ScreenAudit.Element(
            label: "Over", value: "", traits: .button, frame: CGRect(x: 0, y: 300, width: 400, height: 60),
            travels: [outer])
        let inside = ScreenAudit.Element(
            label: "Inside", value: "", traits: .button, frame: CGRect(x: 0, y: 320, width: 400, height: 60),
            travels: [outer, inner])
        let checks = ScreenAudit.findings([over, inside], inside: CGRect(x: 0, y: 0, width: 400, height: 860))
            .map(\.check)
        #expect(checks.contains(.overlappingControls))
    }

    @Test func onlyAListHasFartherToScroll() async throws {
        let screen = List(0..<60, id: \.self) { row in Button("Row \(row)") {} }
            .safeAreaInset(edge: .bottom) {
                ScrollView(.horizontal) { HStack { Button("Kind") {}.frame(height: 100) } }
            }
        let (elements, bounds) = try await ScreenHost.show(screen, .plain, ready: "Row 0")
        let row = try #require(elements.first { $0.label == "Row 0" }?.travels.last)
        #expect(row.up > 100 && row.down < 1, "\(row)")
        let kind = try #require(elements.first { $0.label == "Kind" })
        #expect(kind.travels.isEmpty, "it scrolls sideways alone")
        #expect(!ScreenAudit.findings(elements, inside: bounds).contains { $0.check == .overlappingControls })
    }

    // The field floats at a phone's foot, and takes what is tapped over it
    @Test(arguments: ScriptEditorDesign.allCases, ScreenHost.Variant.allCases)
    func aScriptNoticeIsClearOfTheSearchField(_ design: ScriptEditorDesign, _ variant: ScreenHost.Variant)
        async throws
    {
        let context = try ScreenHost.context()
        context.engine.settings.set(AppSetting.scriptEditorDesign, design)
        let engine = context.game.engine
        let library = ScriptLibrary(engine: engine)
        let key = try #require(library.add(.alias, parent: 0, folder: false, name: "Before"))
        var item = try #require(library.item(key))
        item.name = "After"
        library.edit(item)
        library.apply(key)
        if let added = library.notices.first { library.shown(added) }
        let screen = ScriptLibraryView(
            library: library, variables: LuaVariables(engine: engine), errors: ErrorConsole(engine: engine)
        )
        .environment(context.engine)
        // Else it goes after 8 seconds, which a slow simulator may take to show it
        .environment(\.toastStaysForTests, true)
        let (elements, bounds) = try await ScreenHost.show(screen, variant, ready: "Saved")
        #expect(elements.contains { $0.label == "Undo" }, "\(elements)")
        let findings = ScreenAudit.findings(elements, inside: bounds).filter { $0.check == .overlappingControls }
        #expect(findings.isEmpty, "\(findings)")
    }

    // A new timer starts off, as on the desktop: a player who made one and saved it is told, and can switch it on there
    @Test(arguments: ScriptEditorDesign.allCases)
    func aNewTimersPageAndItsSavedNoticeSayItIsOff(_ design: ScriptEditorDesign) async throws {
        let context = try ScreenHost.context()
        context.engine.settings.set(AppSetting.scriptEditorDesign, design)
        let engine = context.game.engine
        let library = ScriptLibrary(engine: engine)
        let key = try #require(library.add(.timer, parent: 0, folder: false, name: "Tick"))
        if let added = library.notices.first { library.shown(added) }
        var item = try #require(library.item(key))
        item.timer.time = 2_000
        library.edit(item)
        library.apply(key)
        let screen = ScriptLibraryView(
            library: library, variables: LuaVariables(engine: engine), errors: ErrorConsole(engine: engine),
            start: [.item(key)]
        )
        .environment(context.engine)
        .environment(\.toastStaysForTests, true)
        let (elements, _) = try await ScreenHost.show(screen, .plain, ready: "Saved")
        #expect(elements.contains { $0.label == "Saved “Tick”, which is switched off" }, "\(elements)")
        // On its second tab in Workbench
        guard design != .workbench else { return }
        #expect(elements.contains { $0.label.contains("It is off, and does nothing until") }, "\(elements)")
    }

    // The whole label, 120 points across or more, and not its text, some 35, which has the label's identifier too, for
    // the UI tests' audit
    @Test func aScriptsLabelIsOneElement() async throws {
        let make = try #require(UITestScreens.screens["scriptLabels"])
        let (elements, _) = try await ScreenHost.show(make(try ScreenHost.context()), .plain, ready: "heal")
        for name in ["heal", "north", "south", "east", "first"] {
            let widths = elements.filter { $0.label == name }.map(\.frame.width)
            #expect(widths.count == 1 && widths.allSatisfy { $0 > 100 }, "\(name): \(widths)")
        }
    }

    // Beside a name in letters this large they leave it a letter's width in an iPad's library
    @Test(arguments: ["scriptsWorkbench", "scriptsRecipes"], [ScreenHost.Variant.plain, .largestText])
    func aScriptsSwitchIsUnderItsNameAtTheLargestText(_ name: String, _ variant: ScreenHost.Variant) async throws {
        // Not called on #require's own result, which crashes Xcode 26.5's compiler
        let make = try #require(UITestScreens.screens[name])
        let (elements, _) = try await ScreenHost.show(make(try ScreenHost.context()), variant, ready: "Combat")
        let row = try #require(elements.first { $0.label.hasPrefix("Combat,") }, "\(elements)")
        let itsSwitch = try #require(elements.first { $0.label == "Combat" }, "\(elements)")
        let under = itsSwitch.frame.minY >= row.frame.maxY - 1
        #expect(under == (variant == .largestText), "\(row) \(itsSwitch)")
    }

    // As on Android, the moves a row's menu has are VoiceOver's actions too, without a drag or a touch held, and One page,
    // which lists folders after the items, steps an item over items alone
    @Test(arguments: [
        "scriptsMovesFolder", "scriptsWorkbenchMoves", "scriptsOnePageMoves", "scriptsRecipesMoves",
    ])
    func voiceOverMovesAnItem(_ name: String) async throws {
        let make = try #require(UITestScreens.screens[name])
        let context = try ScreenHost.context()
        let fake = try #require(context.game.engine as? FakeEngine)
        func order() -> [String] { (fake.scripts.items[.trigger] ?? []).filter { $0.parent == 0 }.map(\.name) }
        _ = try await ScreenHost.show(make(context), .plain, ready: "Greet") { elements in
            func actions(_ row: String) -> [UIAccessibilityCustomAction] {
                // Not its switch, called the same, which has none; a heading has the folders it is in first
                elements.filter { $0.label.hasPrefix(row) || $0.label.contains("› \(row)") }.flatMap(\.actions)
            }
            // SwiftUI gives them the last first
            func moves(_ row: String) -> Set<String> {
                Set(actions(row).map { $0.name }.filter { $0.hasPrefix("Move") })
            }
            let onePage = name == "scriptsOnePageMoves"
            #expect(moves("Greet") == (onePage ? ["Move to…", "Move Down"] : ["Move to…", "Move Up", "Move Down"]))
            #expect(moves("shared") == ["Move to…", "Move Up"], "a package's folder, not past a module's")
            #expect(moves("synced").isEmpty, "a module's stays")
            let down = try #require(actions("Greet").first { $0.name == "Move Down" })
            #expect(down.actionHandler?(down) == true)
        }
        #expect(order() == ["Combat", "Wave", "Greet", "shared", "synced"])
    }

    // "Can-cel" on two lines otherwise, in the 44 points a button has at least; "Cancel" is some 53 across
    @Test func theMapDownloadsCancelIsOnOneLine() async throws {
        let make = try #require(UITestScreens.screens["mapAutoDownload"])
        let (elements, _) = try await ScreenHost.show(make(try ScreenHost.context()), .plain, ready: "No map yet")
        let cancel = try #require(elements.first { $0.label == "Cancel" }, "\(elements)")
        #expect(cancel.frame.width > 48, "\(cancel)")
    }

    // As the library's kinds, scrolled out of their bar at its foot, lie under the item open beside it on an iPad
    @Test func whatIsScrolledOutOfABarIsNotOverWhatIsBesideIt() async throws {
        let screen = VStack {
            heading
            HStack(spacing: 0) {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(0..<5) { kind in
                            Button {
                            } label: {
                                Text(verbatim: "Kind \(kind)").frame(width: 80, height: 44)
                            }
                        }
                    }
                }
                .frame(width: 130, height: 44)
                Button {
                } label: {
                    Text(verbatim: "Beside").frame(width: 200, height: 44)
                }
            }
        }
        let (elements, bounds) = try await ScreenHost.show(screen, .plain, ready: "Beside")
        let beside = try #require(elements.first { $0.label == "Beside" })
        #expect(elements.contains { $0.label.hasPrefix("Kind") && $0.frame.intersects(beside.frame) }, "\(elements)")
        let findings = ScreenAudit.findings(elements, inside: bounds)
        #expect(findings.isEmpty, "\(findings)")
    }

    // VoiceOver reaches it all the same
    @Test func whatIsScrolledOutOfABarStillNeedsWordsAndRoom() {
        func checks(_ first: (String, CGRect), _ second: (String, CGRect)) -> [ScreenAudit.Check] {
            let kinds = [first, second].map { label, frame in
                ScreenAudit.Element(
                    label: label, value: "", traits: [.button, .header], frame: frame,
                    shown: CGRect(x: 0, y: 700, width: 130, height: 44))
            }
            return ScreenAudit.findings(kinds, inside: CGRect(x: 0, y: 0, width: 400, height: 800)).map(\.check)
        }
        let keys = CGRect(x: 200, y: 700, width: 80, height: 44)
        #expect(checks(("Keys", keys), ("Buttons", keys.offsetBy(dx: 90, dy: 0))).isEmpty)
        #expect(checks(("Keys", keys), ("Buttons", keys.offsetBy(dx: 60, dy: 0))) == [.overlappingControls])
        let tiny = CGRect(x: 300, y: 710, width: 10, height: 10)
        #expect(checks(("Keys", keys), ("", tiny)) == [.unlabelled, .smallTarget])
    }

    // The strip's two lines, over the kinds' bar in Workbench, and the one being written the last of them
    @Test(arguments: ["scripts", "scriptsWorkbench", "scriptsOnePage", "scriptsRecipes"])
    func theGamesLastLinesAreAtTheScriptLibrarysFoot(_ name: String) async throws {
        let context = try ScreenHost.context()
        for text in ["First", "Second"] {
            context.game.line(text, runs: [], isPrompt: false, time: 0, lineId: 0)
        }
        // Not called on #require's own result, which crashes Xcode 26.5's compiler
        let make = try #require(UITestScreens.screens[name])
        let (elements, bounds) = try await ScreenHost.show(make(context), .plain, ready: "Back to the game")
        let strip = try #require(elements.first { $0.label == "Back to the game" })
        #expect(strip.value == "First\nSecond")
        #expect(strip.traits.contains(.button))
        #expect(strip.frame.height >= 44)
        #expect(strip.frame.midY > bounds.midY)
    }

    @Test func whatTheGameConcealsInALinkIsBlankInTheStripToo() throws {
        let context = try ScreenHost.context()
        let game = context.game
        try #require(game.engine as? FakeEngine).links[7] = ConsoleLink(concealed: true)
        let line = FakeText("The answer is ").plus("north", link: 7)
        game.line(line.text, runs: line.runs, isPrompt: false, time: 0, lineId: 0)
        let newest = try #require(GameStrip.last(1, of: game).last)
        for link in GameStrip.shown(newest, links: game.links).links { game.links.request(link) }
        #expect(GameStrip.shown(newest, links: game.links).text == "The answer is      ")
    }

    @Test func voiceOverReadsNoneOfWhatTheGameConceals() async throws {
        let context = try ScreenHost.context()
        let hidden = FakeText("The answer is ").plus("north", attributes: .concealed)
        let screen = VStack {
            ConsoleLineView(
                line: ConsoleLine(id: 0, text: hidden.text, runs: hidden.runs, isPrompt: false, lineId: 0, time: 0),
                colors: ConsoleColors(), links: context.game.links, timeStamps: false, blinkText: false,
                actions: ConsoleLineActions())
            Text(verbatim: "Ready")
        }
        let (elements, _) = try await ScreenHost.show(screen, .plain, ready: "Ready")
        #expect(elements.contains { $0.label.hasPrefix("The answer is") })
        #expect(!elements.contains { $0.label.contains("north") })
    }

    // No screen of UITestScreens shows a script's own map with its buttons
    @Test(arguments: ScreenHost.Variant.allCases)
    func theButtonsOverAScriptsMapAreAFingersSize(_ variant: ScreenHost.Variant) async throws {
        let context = try ScreenHost.context()
        try #require(context.game.engine as? FakeEngine).map = FakeMapSession(map: .demo)
        let screen = VStack {
            heading
            ScriptMapView(model: context.game.mapModel, rect: CGRect(x: 0, y: 0, width: 360, height: 600))
        }
        let (elements, bounds) = try await ScreenHost.show(screen, variant, ready: "Edit the map")
        let findings = ScreenAudit.findings(elements, inside: bounds)
        #expect(findings.isEmpty, "\(findings)")
    }

    // 148 points is what the panel of a small map in a phone's corner leaves its buttons: 44 each and 8 between them
    @Test(arguments: [false, true])
    func theButtonsOverAMapInACornerFitOneRow(_ editing: Bool) async throws {
        let context = try ScreenHost.context()
        try #require(context.game.engine as? FakeEngine).map = FakeMapSession(map: .demo)
        let model = context.game.mapModel
        let screen = VStack {
            MapPanel(model: model, maxInfoHeight: 100, notices: false).frame(width: 156)
            MapCanvas(model: model).modifier(AskForMap(model: model))
        }
        .onAppear { if editing { model.run { () throws(EngineRefusal) in try model.engine.setMapViewOnly(false) } } }
        let (elements, _) = try await ScreenHost.show(screen, .plain, ready: "Edit the map")
        let labels = ["Zoom out of the map", "Zoom in on the map", "Edit the map"]
        let buttons = elements.filter { labels.contains($0.label) }
        #expect(buttons.count == 3)
        #expect(Set(buttons.map { $0.frame.midY.rounded() }).count == 1, "\(buttons)")
        #expect(model.frame?.viewOnly == !editing)
        let edit = try #require(buttons.last)
        // The values UIKit gives a switch, which VoiceOver reads as on and off
        #expect(edit.traits.contains(.toggleButton), "\(edit.traits)")
        #expect(edit.value == (editing ? "1" : "0"))
    }

    // Each field's name stays beside what is in it, and VoiceOver says it once, as the field's own
    @Test(
        arguments: [
            ("mapRoomDetails", ["Name", "Symbol", "Weight"]), ("mapRoomExits", ["Room it leads to"]),
            ("mapRoomArea", ["Area name"]),
        ], ScreenHost.Variant.allCases)
    func aRoomsFieldsKeepTheirNames(_ screen: (name: String, fields: [String]), _ variant: ScreenHost.Variant)
        async throws
    {
        let make = try #require(UITestScreens.screens[screen.name])
        // Higher than the window, or the largest text's rows below it are not made
        let sheet = make(try ScreenHost.context()).frame(height: 6000, alignment: .top)
        let (elements, bounds) = try await ScreenHost.show(sheet, variant, ready: screen.fields[0])
        for name in screen.fields {
            let named = elements.filter { $0.label == name }
            #expect(named.count == 1 && named.allSatisfy(\.textEntry), "\(name): \(elements)")
            guard variant != .largestText, let field = named.first?.field else { continue }
            // Its name's room, as a field with none starts at the row's own edge, some 40 points in
            let before = variant == .plain ? field.minX : bounds.maxX - field.maxX
            #expect(before > 60, "\(name) beside it: \(field)")
        }
    }

    // On a phone as narrow as any: at the largest of the usual sizes a compass's box had no room for "southwest", which
    // was cut to "southwe…"
    @Test(arguments: [DynamicTypeSize.large, .xxLarge, .xxxLarge, .accessibility5])
    func aRoomsWaysAreEachWhole(_ size: DynamicTypeSize) async throws {
        let make = try #require(UITestScreens.screens["mapRoomExits"])
        // Higher than the window, or the largest text's rows below it are not made
        let sheet = make(try ScreenHost.context()).dynamicTypeSize(size).frame(width: 375, height: 3000)
        let (elements, _) = try await ScreenHost.show(sheet, .plain, ready: "northwest")
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
        let font = UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits)
        let none = ", no exit"
        let ways = elements.filter { $0.label.hasSuffix(none) && $0.traits.contains(.button) }
        #expect(ways.count == 11, "\(elements)")
        for way in ways {
            let word = String(way.label.dropLast(none.count))
            let width = (word as NSString).size(withAttributes: [.font: font]).width
            // The box's 4 points on each side, and one for what SwiftUI rounds
            #expect(way.frame.width >= width + 8 - 1, "\(word), \(width) wide, in \(way.frame)")
        }
    }

    // A prompt alone names a field only while it is empty: with text in it, VoiceOver says the text and not what it is
    @Test(arguments: [SettingsPage.display, .input, .logging])
    func aSettingsFieldSaysItsName(_ page: SettingsPage) async throws {
        let context = try ScreenHost.context()
        let fake = try #require(context.game.engine as? FakeEngine)
        // The fake takes only the settings it holds
        fake.configValues[AppSetting.logNameFormat.key] = .string(LogNameFormat.dateAndTime.mudletValue)
        // The log's name has its field with this alone
        try context.game.settings.change(AppSetting.logNameFormat, to: .named)
        // Higher than the window, so that every row is made
        let screen = NavigationStack { SettingsPageView(page: page, owner: context.game.settings) }
            .environment(context.engine).frame(height: 4000)
        try await everyFieldSaysItsName(screen, "\(page)")
    }

    @Test func aColoursNameSaysWhatItIs() async throws {
        let make = try #require(UITestScreens.screens["colourDialog"])
        try await everyFieldSaysItsName(make(try ScreenHost.context()), "the colour dialog")
    }

    @Test func aScriptWindowsCommandLineSaysItsName() async throws {
        let session = try ScreenHost.context().game.scriptWindows
        let screen = VStack {
            heading
            WindowCommandLineView(session: session, name: "chat")
        }
        try await everyFieldSaysItsName(screen, "the command line")
    }

    private func everyFieldSaysItsName(_ screen: some View, _ name: String) async throws {
        let (elements, _) = try await ScreenHost.show(screen, .plain)
        let fields = elements.filter(\.textEntry)
        #expect(!fields.isEmpty, "\(name): \(elements)")
        #expect(!fields.contains { $0.label.isEmpty }, "\(name): \(fields.map { ($0.label, $0.value) })")
    }

    // Each with the start of a label it shows once it has loaded, near its top, and one for the largest text where
    // that one is below the screen: a list makes no rows far below it, and there the report's introduction fills it.
    // What is below the screen is not checked, loaded or not, as the UI tests' audit checks what is on it
    @Test(
        arguments: [
            ("about", "Version", nil), ("changelog", "No release notes yet", nil),
            ("report", "Share", "Below is everything a report holds"),
            ("profileEditor", "Address", nil), ("newProfile", "Address", nil), ("listedGame", "Close", nil),
            ("fontList", "Device default", nil),
            ("switcher", "Open games", nil), ("certificate", "Certificate not trusted", nil),
            ("certificateOthers", "Certificate not trusted", nil), ("selfTest", "Self-test", nil),
            ("mapFile", "Rooms", nil), ("mapRoomDetails", "Kitchen", nil), ("mapRoomExits", "Exits of Kitchen", nil),
            ("mapRoomArea", "Rename the area", nil),
            ("scripts", "Scripts", nil), ("scriptsWorkbench", "Combat", nil), ("scriptsWorkbenchItem", "Lua", nil),
            ("scriptsOnePage", "Triggers", nil), ("scriptsOnePageItem", "You hit", nil),
            ("scriptsRecipes", "Triggers", nil), ("scriptsRecipesItem", "When", nil),
            ("scriptsRecipesThen", "Part 2 of 3", nil), ("scriptsOnePageMoves", "Triggers", nil),
            ("variables", "Variables", nil), ("errorConsole", "Error Console", nil),
            ("triggerFromLine", "Make a Trigger", nil),
            ("repositoryPackage", "Reads the game aloud", "Enable accessibility"),
            ("packages", "Delete old profiles", "Packages"), ("packagesExplore", "Enable accessibility", "Packages"),
            ("packagesUpdates", "Generic Mapper", "Packages"), ("packageDetail", "Commands", nil),
            ("history", "Command history", nil), ("map", "Find a room", nil), ("mapAutoDownload", "No map yet", nil),
            ("game", "Welcome to Fake MUD!", nil), ("gameScriptWindows", "say hello", nil),
            ("gameLinkNotSent", "This link sends", nil),
            ("consoleStyles", "Overlined", nil), ("remotePairing", "Pairing link", nil),
            ("remoteScan", "Point the camera at the QR code", nil),
            ("remoteScanDenied", "Mudlet is not allowed to use the camera", nil),
            ("remoteGame", "Connected to Mudlet on your PC", nil),
            ("remoteFailed", "Mudlet on your PC is not answering", nil),
        ] as [(String, String, String?)])
    func theScreenPassesEachCheck(_ name: String, ready: String, readyLargest: String?) async throws {
        let findings = try await ScreenHost.check(name, ready: ready, readyLargest: readyLargest)
        #expect(findings.isEmpty, "\(name): \(findings.joined(separator: "; "))")
    }
}
