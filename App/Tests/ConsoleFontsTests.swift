import CoreText
import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing
import UIKit

@testable import Mudlet

/// Fonts of the game's text over a folder of the test's own, in place of the player's
@MainActor
private final class TestFonts {
    let settings = AppSettings(store: MemorySettingsStore())
    let fonts: ConsoleFonts
    let folder = FileManager.default.temporaryDirectory.appending(path: "fonts-\(UUID().uuidString)")
    let files = FileManager.default.temporaryDirectory.appending(path: "font-files-\(UUID().uuidString)")

    init() throws {
        fonts = ConsoleFonts(settings: settings, folder: folder)
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.removeItem(at: files)
    }

    var stored: [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    /// One of the app's fonts, as a file of the player's
    static func carried(_ name: String) throws -> URL {
        try #require(Bundle.main.url(forResource: name, withExtension: "ttf"), "the app lacks \(name)")
    }

    func file(_ name: String, _ data: Data) throws -> URL {
        let file = files.appending(path: name)
        try data.write(to: file)
        return file
    }

    /// Adds the font as its list does, whatever comes of it
    @discardableResult
    func add(_ file: URL) async throws -> ConsoleFonts.Outcome {
        fonts.outcomeTold()
        let adding = try #require(fonts.add(file), "another font is being added")
        await adding.value
        return try #require(fonts.outcome)
    }

    /// The font at file, added and chosen
    func added(_ file: URL) async throws -> ConsoleFont {
        guard case .added = try await add(file) else {
            throw FontNotAdded(outcome: fonts.outcome)
        }
        return fonts.current
    }

    /// A font of iOS's that is not monospaced
    static func proportional() throws -> URL {
        let file = ["Georgia", "Verdana", "TrebuchetMS", "ArialMT"].lazy.compactMap { name -> URL? in
            let font = CTFontCreateWithName(name as CFString, 12, nil)
            return CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL
        }.first { $0.pathExtension.lowercased() == "ttf" && FileManager.default.isReadableFile(atPath: $0.path) }
        return try #require(file, "iOS has no font file to add")
    }

    struct FontNotAdded: Error {
        let outcome: ConsoleFonts.Outcome?
    }
}

/// The game's text drawn in each font, as `ConsoleLineText` draws a line of it
@MainActor
struct ConsoleFontDrawingTests {
    private let test: TestFonts
    private let points: CGFloat = 20

    init() throws { test = try TestFonts() }

    private func size(_ text: String, _ attributes: TextAttributes = [], in font: ConsoleFont) -> CGSize {
        let line = ConsoleLineText(
            text: text, runs: [ColorRun(start: 0, length: text.utf16.count, attributes: attributes)],
            colors: ConsoleColors(), blinkText: false
        )
        .fixedSize()
        .consoleFace(ConsoleFace(font, points: points))
        let unlimited = CGFloat.greatestFiniteMagnitude
        return UIHostingController(rootView: line).sizeThatFits(in: CGSize(width: unlimited, height: unlimited))
    }

    private func font(_ choice: ConsoleFontChoice) throws -> ConsoleFont { try #require(test.fonts.find(choice)) }

    @Test func aLineIsAsWideAndHighAsItsColumnsAndRowInEachFont() async throws {
        var fonts = try [font(.device), font(.bitstreamVeraSansMono), font(.ubuntuMono)]
        fonts.append(try await test.added(TestFonts.carried("UbuntuMono-R")))
        let text = "You see a brass lantern here. 0123456789"
        for font in fonts {
            let cell = ConsoleMetrics.cell(font, points: points)
            let drawn = size(text, in: font)
            #expect(abs(drawn.width - cell.width * CGFloat(text.count)) < 1, "\(font.choice): \(drawn), \(cell)")
            #expect(abs(drawn.height - cell.height) < 0.51, "\(font.choice): \(drawn), \(cell)")
            let two = size(text + "\n" + text, in: font)
            #expect(abs(two.height - drawn.height - cell.height) < 0.51, "\(font.choice): \(two), \(cell)")
        }
        let device = ConsoleMetrics.cell(fonts[0], points: points).width
        // Half as wide as high, where the device's is three fifths
        #expect(ConsoleMetrics.cell(fonts[2], points: points).width < device * 0.9)
        #expect(ConsoleMetrics.cell(fonts[3], points: points) == ConsoleMetrics.cell(fonts[2], points: points))
    }

    @Test func boldAndItalicKeepToTheFontsColumns() async throws {
        var fonts = try [font(.device), font(.bitstreamVeraSansMono), font(.ubuntuMono)]
        fonts.append(try await test.added(TestFonts.carried("UbuntuMono-R")))
        let text = "The guard attacks you with a halberd!"
        for font in fonts {
            let plain = size(text, in: font)
            for style in [TextAttributes.bold, .italic, [.bold, .italic]] {
                let styled = size(text, style, in: font)
                #expect(abs(styled.width - plain.width) < 1, "\(font.choice) \(style): \(styled), \(plain)")
                #expect(abs(styled.height - plain.height) < 0.51, "\(font.choice) \(style): \(styled), \(plain)")
            }
        }
    }

    @Test func whatAFontLacksKeepsToItsColumns() throws {
        let plain = "plain text of 22 chars"
        let box = "\u{250C}" + String(repeating: "\u{2500}", count: 20) + "\u{2510}"
        let cyrillic = String(repeating: "\u{456}", count: 22)
        // Vera has neither, Ubuntu Mono both
        for choice in [ConsoleFontChoice.bitstreamVeraSansMono, .ubuntuMono] {
            let font = try font(choice)
            for text in [box, cyrillic] {
                let drawn = size(text, in: font)
                let columns = size(plain, in: font)
                #expect(abs(drawn.width - columns.width) < 1, "\(choice) \(text): \(drawn), \(columns)")
                #expect(abs(drawn.height - columns.height) < 0.51, "\(choice) \(text): \(drawn), \(columns)")
            }
        }
    }

    @Test func aFontOfManyWidthsHasTheColumnsOfItsAverageCharacter() async throws {
        let font = try await test.added(TestFonts.proportional())
        #expect(!font.monospaced)
        let cell = ConsoleMetrics.cell(font, points: points)
        let sample = ConsoleFont.averageSample
        #expect(abs(size(sample, in: font).width - cell.width * CGFloat(sample.count)) < 1)
        #expect(size("iiii", in: font).width < size("WWWW", in: font).width)
    }

    // Two characters some fonts join into one sign are two columns to a game
    @Test func noCharactersAreJoined() async throws {
        let font = try await test.added(TestFonts.proportional())
        #expect(abs(size("fifi", in: font).width - size("f", in: font).width * 2 - size("i", in: font).width * 2) < 2)
    }

    /// The pixels of a line in each colour's place: those of its background and those of its text
    private func pixels(_ attributes: TextAttributes, in font: ConsoleFont) throws -> (
        background: Int, text: Int, corners: [Bool]
    ) {
        let text = "Hallo"
        let run = ColorRun(
            start: 0, length: text.utf16.count, fg: ColorRun.rgb(0xFFFFFF), bg: ColorRun.rgb(0x0000FF),
            attributes: attributes)
        let line = ConsoleLineText(text: text, runs: [run], colors: ConsoleColors(), blinkText: false)
            .fixedSize()
            .consoleFace(ConsoleFace(font, points: points))
        let renderer = ImageRenderer(content: line)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        try #require(drawn)
        func isBackground(_ pixel: Int) -> Bool { bytes[pixel * 4] < 60 && bytes[pixel * 4 + 2] > 200 }
        func isText(_ pixel: Int) -> Bool { bytes[pixel * 4] > 150 && bytes[pixel * 4 + 2] > 200 }
        let all = 0..<image.width * image.height
        // A pixel inside each corner, as a line's height may end within one
        let corners = [
            (2, 2), (image.width - 3, 2), (2, image.height - 3), (image.width - 3, image.height - 3),
        ].map { isBackground($0.1 * image.width + $0.0) }
        return (all.count(where: isBackground), all.count(where: isText), corners)
    }

    @Test func boldIsHeavierAndReadableOverABackgroundInAFontWithNoBoldFace() async throws {
        let own = try font(.ubuntuMono)
        let made = try await test.added(TestFonts.carried("UbuntuMono-R"))
        #expect(!own.makesBold && made.makesBold)
        for font in [own, made] {
            let plain = try pixels([], in: font)
            let bold = try pixels(.bold, in: font)
            #expect(plain.text > 0)
            #expect(Double(bold.text) > Double(plain.text) * 1.1, "\(font.choice): \(bold), \(plain)")
            // Covered by the text alone, to each corner
            #expect(bold.background > plain.background / 2, "\(font.choice): \(bold), \(plain)")
            #expect(bold.corners == [true, true, true, true], "\(font.choice)")
            #expect(plain.corners == bold.corners, "\(font.choice)")
        }
    }

    @Test func aWindowIsInMudletsFontItsScriptAskedFor() throws {
        #expect(test.fonts.forWindow("Ubuntu Mono").choice == .ubuntuMono)
        // The engine's own for each window no script gave one
        #expect(test.fonts.forWindow("Bitstream Vera Sans Mono").choice == .device)
        test.fonts.choose(.bitstreamVeraSansMono)
        #expect(test.fonts.forWindow("Bitstream Vera Sans Mono").choice == .bitstreamVeraSansMono)
        #expect(test.fonts.forWindow("Papyrus").choice == .device)

        let ubuntu = ConsoleFace(test.fonts.forWindow("Ubuntu Mono"), points: 13)
        let row = WindowText.Row(text: "ab", runs: [ColorRun(start: 0, length: 1, attributes: .bold)])
        let text = ConsoleWindowView.attributed(row, face: ubuntu)
        let fonts = text.runs.map { $0.attributes[AttributeScopes.SwiftUIAttributes.FontAttribute.self] }
        #expect(fonts == [ubuntu.styled(bold: true, italic: false), nil])
    }
}

/// The fonts to pick from, and what the player adds
@MainActor
struct ConsoleFontsTests {
    private let test: TestFonts

    init() throws { test = try TestFonts() }

    private var chosen: String { test.settings[AppSetting.consoleFont] }

    @Test func theDevicesFontIsTheFirstAndMudletsTwoOpen() throws {
        #expect(test.fonts.current == .device)
        #expect(!test.fonts.lost)
        #expect(test.fonts.choices() == [.device, .bitstreamVeraSansMono, .ubuntuMono])
        for choice in test.fonts.choices() {
            let font = try #require(test.fonts.find(choice), "\(choice)")
            #expect(font.monospaced && !font.makesBold)
            #expect(font.name == choice.mudletName)
        }
    }

    @Test func aFontFileIsAddedChosenAndRemoved() async throws {
        #expect(try await test.add(TestFonts.carried("VeraMono")) == .added("Bitstream Vera Sans Mono"))
        let choice = test.fonts.current.choice
        #expect(chosen == choice.id && chosen.hasPrefix("added:"))
        #expect(test.fonts.choices().last == choice)
        #expect(test.stored.count == 1)

        guard case .added(let id) = choice else {
            Issue.record("\(choice)")
            return
        }
        test.fonts.remove(id)
        #expect(test.fonts.outcome == .removed("Bitstream Vera Sans Mono"))
        #expect(chosen == ConsoleFontChoice.device.id, "the device's own, as the one chosen is gone")
        #expect(test.stored.isEmpty)
        #expect(!test.fonts.lost)
        test.fonts.outcomeTold()
        #expect(test.fonts.outcome == nil)
    }

    @Test func aFontPickedWhileAnotherIsCopiedStays() async throws {
        let adding = try #require(test.fonts.add(try TestFonts.carried("VeraMono")))
        // A list that closes meanwhile takes nothing from it, and no second one starts
        test.fonts.outcomeTold()
        #expect(test.fonts.outcome == .adding)
        #expect(test.fonts.add(try TestFonts.carried("UbuntuMono-R")) == nil)
        test.fonts.choose(.ubuntuMono)
        await adding.value
        #expect(test.fonts.outcome == .added("Bitstream Vera Sans Mono"))
        #expect(chosen == ConsoleFontChoice.ubuntuMono.id)
        #expect(test.stored.count == 1)
    }

    @Test func aFileThatIsNoSoundFontIsRefusedAndChangesNothing() async throws {
        let vera = try Data(contentsOf: TestFonts.carried("VeraMono"))
        let endless = try test.file("endless.ttf", vera)
        // Sparse: only its length is on the disk
        let handle = try FileHandle(forWritingTo: endless)
        try handle.truncate(atOffset: UInt64(FontStore.maxBytes) + 1)
        try handle.close()
        for (file, why) in [
            (try test.file("notes.ttf", Data("You see a brass lantern here.".utf8)), FontStore.Refusal.notAFont),
            (try test.file("short.ttf", vera.prefix(vera.count / 2)), .damaged),
            (try test.file("empty.otf", Data()), .notAFont),
            (endless, .tooLarge),
            (test.files.appending(path: "gone.ttf"), .notCopied),
        ] {
            #expect(try await test.add(file) == .refused(why), "\(file.lastPathComponent)")
            #expect(chosen == ConsoleFontChoice.device.id, "\(file.lastPathComponent)")
            #expect(test.stored.isEmpty, "\(file.lastPathComponent)")
        }
    }

    @Test func aFontWithNoLettersIsRefused() async throws {
        let font = CTFontCreateWithName("ZapfDingbatsITC" as CFString, 12, nil)
        try #require(CTFontCopyPostScriptName(font) as String == "ZapfDingbatsITC", "iOS has no font of symbols alone")
        let file = try #require(CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL)
        #expect(try await test.add(file) == .refused(.damaged))
        #expect(chosen == ConsoleFontChoice.device.id)
        #expect(test.stored.isEmpty)
    }

    @Test func aFontDamagedInsideIsRefusedOrDrawnButNeverEndsTheApp() async throws {
        let vera = try Data(contentsOf: TestFonts.carried("VeraMono"))
        // Past the list of tables, which is checked by itself
        let tablesEnd = 12 + 16 * (Int(vera[4]) << 8 | Int(vera[5]))
        // A generator of its own, so that a damage that ends the app is the same the next time
        var state: UInt64 = 1
        func random(_ below: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(below))
        }
        for number in 0..<25 {
            var damaged = vera
            for _ in 0...random(400) {
                damaged[tablesEnd + random(damaged.count - tablesEnd)] = UInt8(random(256))
            }
            try await test.add(test.file("damaged\(number).ttf", damaged))
            // Drawn in whatever was taken of it
            let line = ConsoleLineText(
                text: "damaged \(number)", runs: [ColorRun(start: 0, length: 7, attributes: [.bold, .italic])],
                colors: ConsoleColors(), blinkText: false
            ).consoleFace(ConsoleFace(test.fonts.current, points: 14))
            #expect(ImageRenderer(content: line).cgImage != nil, "\(number)")
        }
    }

    // As the app starts again, or a restore brought the setting alone
    @Test(arguments: [false, true])
    func aFontGoneOrDamagedSinceGivesWayToTheDevicesOwnWhichIsSaidUntilRead(damaged: Bool) async throws {
        _ = try await test.added(TestFonts.carried("UbuntuMono-R"))
        let id = chosen
        let file = try #require(test.stored.first)
        if damaged {
            try Data(contentsOf: file).prefix(1000).write(to: file, options: .atomic)
        } else {
            try FileManager.default.removeItem(at: file)
        }
        test.fonts.forgetOpened()
        #expect(test.fonts.lost)
        #expect(test.fonts.current == .device)

        let screen = NoticeScreen(engine: engine)
        defer { screen.close() }
        let lost = String(localized: .fontLost)
        try await until("the loss is not said") { screen.said.message?.text == lost }
        // A newer message takes its place, and it comes back after that one
        screen.said.message = ToastMessage("not connected")
        try await Task.sleep(for: .milliseconds(300))
        #expect(chosen == id, "the choice, until its loss was read")
        screen.said.message = nil
        try await until("the loss is not said again") { screen.said.message?.text == lost }
        #expect(chosen == id)
        // A sheet over the screen, under which the toast goes by itself
        screen.cover()
        screen.said.message = nil
        try await Task.sleep(for: .milliseconds(700))
        #expect(chosen == id, "the choice, as nobody read it under the sheet")
        #expect(screen.said.message == nil)
        screen.uncover()
        try await until("the loss is not said once the sheet is gone") { screen.said.message?.text == lost }
        // The player leaves the app with the toast up, which goes while they are away
        NotificationCenter.default.post(name: UIScene.didEnterBackgroundNotification, object: nil)
        try await Task.sleep(for: .milliseconds(300))
        screen.said.message = nil
        try await until("the loss is not said to a player who is back") { screen.said.message?.text == lost }
        #expect(chosen == id, "the choice, as nobody read it in the background")
        // The player is back before it goes: it starts afresh, and is read once closed
        let before = screen.said.message
        NotificationCenter.default.post(name: UIScene.didEnterBackgroundNotification, object: nil)
        try await Task.sleep(for: .milliseconds(300))
        NotificationCenter.default.post(name: UIScene.willEnterForegroundNotification, object: nil)
        try await until("the loss does not start afresh for a player who is back") {
            screen.said.message?.text == lost && screen.said.message != before
        }
        #expect(chosen == id)
        screen.said.message = nil
        try await until("the choice is still the lost font") { chosen == ConsoleFontChoice.device.id }
        try await Task.sleep(for: .milliseconds(300))
        #expect(screen.said.message == nil)
        #expect(!test.fonts.lost)
    }

    private var engine: AppEngine {
        AppEngine(
            passwords: PasswordStore(items: MemorySecrets()), control: FakeEngineControl(host: nil, profiles: []),
            settings: test.settings, fonts: test.fonts, repositoryFetch: AppEngine.noRepository)
    }

    // A script may lay out its interface anew at each size it is told
    @Test func aPinchOfTheTextResizesMudletsWindowOnceItRests() async throws {
        let game = FakeEngine()
        let session = ScriptWindowsSession(engine: game, profile: "Pinched")
        session.mainArea(
            MainArea(
                size: Size(width: 800, height: 600), grid: Size(width: 80, height: 24),
                textRect: Rect(x: 0, y: 0, width: 800, height: 600)))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        window.windowScene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        window.rootViewController = UIHostingController(
            rootView: ScriptWindowsArea(session: session) {
                Color.clear
            } overConsole: {
                Color.clear
            }.environment(engine))
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        // On a busy Mac a step can take as long as a rest: those pinches say nothing
        var pinched = false
        for _ in 0..<10 where !pinched {
            test.settings[AppSetting.textSize] = 14
            try await Task.sleep(for: .seconds(1))
            let before = try #require(game.mainWindowSize)
            var sizes: [Size?] = []
            pinched = true
            for points in 15...22 {
                let began = ContinuousClock.now
                test.settings[AppSetting.textSize] = points
                try await Task.sleep(for: .milliseconds(50))
                sizes.append(game.mainWindowSize)
                if ContinuousClock.now - began > .milliseconds(120) { pinched = false }
            }
            if pinched { #expect(sizes.allSatisfy { $0 == before }, "\(before), \(sizes)") }
            try await until("Mudlet's window is as it was") { game.mainWindowSize != before }
        }
        #expect(pinched, "no pinch was quick enough to tell")
    }

    /// A screen that says the lost font in its toast
    @MainActor
    fileprivate final class NoticeScreen {
        @MainActor @Observable
        final class Said {
            var message: ToastMessage?
        }

        private struct Screen: View {
            @Bindable var said: Said

            var body: some View { Color.clear.lostFontNotice(in: $said.message) }
        }

        let said = Said()
        private let window: UIWindow

        init(engine: AppEngine) {
            window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
            window.windowScene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            window.rootViewController = UIHostingController(rootView: Screen(said: said).environment(engine))
            window.isHidden = false
        }

        func cover() { window.rootViewController?.present(UIViewController(), animated: false) }

        func uncover() { window.rootViewController?.dismiss(animated: false) }

        func close() {
            window.isHidden = true
            window.rootViewController = nil
        }
    }
}
