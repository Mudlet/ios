import CoreText
import MudletCore
import Observation
import SwiftUI
import os

/// A font the game's text can be drawn in, called name, or nil for the device's own and for one that gives itself no
/// name. In one not monospaced a console's columns are counted by an average character, so what a game lines up with
/// spaces does not line up.
///
/// Unchecked only for its descriptors, which are immutable.
struct ConsoleFont: Equatable, @unchecked Sendable {
    let choice: ConsoleFontChoice
    let name: String?
    let monospaced: Bool
    /// Nil for the device's own monospace, which SwiftUI draws bold and italic by itself
    private let faces: Faces?

    static let device = ConsoleFont(choice: .device, name: nil, monospaced: true, faces: nil)

    /// The descriptors of a font's faces. One the player added has a single one, from which bold and italic are made
    struct Faces {
        let regular: CTFontDescriptor
        var bold: CTFontDescriptor?
        var italic: CTFontDescriptor?
        var boldItalic: CTFontDescriptor?
    }

    // How far an upright letter leans to stand for an italic one: as Skia's, which draws Android's
    private static let slant: CGFloat = 0.25

    init(choice: ConsoleFontChoice, name: String?, monospaced: Bool, faces: Faces?) {
        self.choice = choice
        self.name = name
        self.monospaced = monospaced
        self.faces = faces
    }

    static func == (one: Self, other: Self) -> Bool {
        one.choice == other.choice && one.name == other.name && one.monospaced == other.monospaced
    }

    /// Whether bold is drawn by the text's renderer, as the font has no bold face to draw it with
    var makesBold: Bool { faces.map { $0.bold == nil } ?? false }

    /// The font at size, for measuring
    func uiFont(size: CGFloat) -> UIFont {
        faces.map { Self.face($0.regular, size: size) as UIFont }
            ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    func font(size: CGFloat) -> Font {
        faces.map { Font(Self.face($0.regular, size: size)) } ?? .system(size: size, design: .monospaced)
    }

    /// The font at size, bold, italic or both; nil for the device's own
    func styled(size: CGFloat, bold: Bool, italic: Bool) -> Font? {
        guard let faces else { return nil }
        let own =
            switch (bold, italic) {
            case (true, true): faces.boldItalic
            case (true, false): faces.bold
            case (false, true): faces.italic
            case (false, false): faces.regular
            }
        return Font(Self.face(own ?? faces.regular, size: size, slanted: own == nil && italic))
    }

    /// A run of characters shaped as a line of game text is, whose average width is a column's
    var widthSample: String {
        monospaced ? Self.monospacedSample : Self.averageSample
    }

    private static let monospacedSample = String(repeating: "M", count: 100)
    /// The printable ASCII characters, whose average width stands for a character's in a font of many widths
    static let averageSample = String((UInt8(0x20)...0x7E).map { Character(Unicode.Scalar($0)) })

    private static func face(_ descriptor: CTFontDescriptor, size: CGFloat, slanted: Bool = false) -> CTFont {
        guard slanted else { return CTFontCreateWithFontDescriptor(descriptor, size, nil) }
        var leaning = CGAffineTransform(a: 1, b: 0, c: slant, d: 1, tx: 0, ty: 0)
        return CTFontCreateWithFontDescriptor(descriptor, size, &leaning)
    }
}

/// A console's font at its text size, with the faces its bold and italic text is drawn in: SwiftUI finds none itself
/// for a font that is not registered with iOS
struct ConsoleFace: Equatable {
    let font: ConsoleFont
    let points: CGFloat
    private let bold: Font?
    private let italic: Font?
    private let boldItalic: Font?

    init(_ font: ConsoleFont, points: CGFloat) {
        self.font = font
        self.points = points
        bold = font.styled(size: points, bold: true, italic: false)
        italic = font.styled(size: points, bold: false, italic: true)
        boldItalic = font.styled(size: points, bold: true, italic: true)
    }

    static func == (one: Self, other: Self) -> Bool {
        one.font == other.font && one.points == other.points
    }

    var plain: Font { font.font(size: points) }

    /// The font of text that is bold, italic or both; nil where SwiftUI makes it from the text's own
    func styled(bold: Bool, italic: Bool) -> Font? {
        switch (bold, italic) {
        case (true, true): boldItalic
        case (true, false): self.bold
        case (false, true): self.italic
        case (false, false): nil
        }
    }

    /// How far beside itself bold text is drawn again, in a font with no bold face; nil in one with its own
    var boldOffset: CGFloat? { font.makesBold ? points / 24 : nil }
}

extension EnvironmentValues {
    /// The font of the console the view is in, nil outside one
    @Entry var consoleFace: ConsoleFace?
}

extension View {
    /// Draws a console's lines in face
    func consoleFace(_ face: ConsoleFace) -> some View {
        font(face.plain).environment(\.consoleFace, face)
    }
}

/// The fonts to choose from for the game's text, and the one chosen (`AppSetting.consoleFont`), as Android's
/// `ConsoleFonts`: the device's own monospace, the two monospaced ones Mudlet's desktop app has, from the app's
/// bundle, and those the player added (`FontStore`).
///
/// None is registered with iOS, so an added one takes no other font's name. A character a font lacks is drawn in
/// Menlo, or in the font iOS draws it in where that lacks it too, as wide as those have it: Bitstream Vera Sans Mono
/// has no Greek, Cyrillic nor box drawing, and Menlo, made from it, is exactly as wide.
@MainActor
@Observable
final class ConsoleFonts {
    /// What came of the last font added or removed
    enum Outcome: Equatable {
        case adding
        /// A font added, called name, or nil for one that gives itself none
        case added(String?)
        case removed(String?)
        case refused(FontStore.Refusal)
    }

    /// For the list of fonts to say, which may have closed meanwhile; nil once it has
    private(set) var outcome: Outcome?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let store: FontStore
    /// The fonts opened, nil for one that cannot be
    @ObservationIgnored private var opened: [ConsoleFontChoice: ConsoleFont?] = [:]
    /// Read by what draws an added font, so that it is drawn again as one is added or removed
    private var changes = 0

    nonisolated private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "ConsoleFonts")

    nonisolated static var folder: URL {
        URL.applicationSupportDirectory.appending(path: FontStore.folderName, directoryHint: .isDirectory)
    }

    init(settings: AppSettings, folder: URL = ConsoleFonts.folder) {
        self.settings = settings
        store = FontStore(folder: folder) { FontFace.draws($0) }
    }

    /// The font chosen, or the device's while that one is lost
    var current: ConsoleFont { chosen ?? .device }

    /// Whether the font chosen is gone or cannot be opened, as after a restore that did not bring it
    var lost: Bool { chosen == nil }

    private var chosen: ConsoleFont? {
        ConsoleFontChoice(id: settings[AppSetting.consoleFont]).flatMap(find)
    }

    /// The player knows that the font is lost: the device's is the choice from now on
    func lostTold() {
        if lost { choose(.device) }
    }

    func choose(_ choice: ConsoleFontChoice) {
        settings.set(AppSetting.consoleFont, choice.id)
    }

    /// The device's font, Mudlet's and those added
    func choices() -> [ConsoleFontChoice] {
        _ = changes
        return [.device] + ConsoleFontChoice.mudlets + store.ids().map { .added($0) }
    }

    /// The font of choice, or nil for one that is not there or cannot be opened
    func find(_ choice: ConsoleFontChoice) -> ConsoleFont? {
        _ = changes
        if let font = opened[choice] { return font }
        let font = open(choice)
        opened[choice] = .some(font)
        return font
    }

    /// The font a script's window in the family name is drawn in (`ConsoleFontChoice.forWindow`)
    func forWindow(_ name: String) -> ConsoleFont {
        ConsoleFontChoice.forWindow(name, chosen: current.choice).flatMap(find) ?? .device
    }

    /// Adds the font at url, from a file picker, and chooses it, unless the player chose another while it was copied;
    /// outcome says how it went
    @discardableResult
    func add(_ url: URL) -> Task<Void, Never>? {
        guard outcome != .adding else { return nil }
        outcome = .adding
        let before = settings[AppSetting.consoleFont]
        return Task {
            let added = await Task.detached(priority: .userInitiated) { [store] in
                // A file from the picker is outside the app's sandbox until this
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                return Result { () throws(FontStore.Refusal) in try store.add(url) }
            }.value
            switch added {
            case .success(let id):
                let choice = ConsoleFontChoice.added(id)
                opened[choice] = nil
                changes += 1
                if settings[AppSetting.consoleFont] == before { choose(choice) }
                outcome = .added(find(choice)?.name)
            case .failure(let refusal):
                // Nothing of the file: its name is the player's
                Self.log.warning("A font was not added: \(String(describing: refusal), privacy: .public)")
                outcome = .refused(refusal)
            }
        }
    }

    /// Removes the font added as id, but not while another is copied; the device's is chosen where that one was
    func remove(_ id: String) {
        guard outcome != .adding else { return }
        let choice = ConsoleFontChoice.added(id)
        let name = find(choice)?.name
        guard store.remove(id) else { return }
        if settings[AppSetting.consoleFont] == choice.id { choose(.device) }
        opened[choice] = nil
        changes += 1
        outcome = .removed(name)
    }

    /// Forgets outcome as the list that says it closes; a font still being added goes on
    func outcomeTold() {
        if outcome != .adding { outcome = nil }
    }

    /// Opens the fonts again as they are next drawn, as a start of the app does, for tests
    func forgetOpened() {
        opened = [:]
        changes += 1
    }

    private func open(_ choice: ConsoleFontChoice) -> ConsoleFont? {
        switch choice {
        case .device: .device
        case .bitstreamVeraSansMono: bundled(choice, "VeraMono", "VeraMoBd", "VeraMoIt", "VeraMoBI")
        case .ubuntuMono: bundled(choice, "UbuntuMono-R", "UbuntuMono-B", "UbuntuMono-RI", "UbuntuMono-BI")
        case .added(let id): store.file(id).flatMap { added(choice, at: $0) }
        }
    }

    private func bundled(
        _ choice: ConsoleFontChoice, _ regular: String, _ bold: String, _ italic: String, _ boldItalic: String
    ) -> ConsoleFont? {
        func face(_ file: String, _ standIn: String) -> CTFontDescriptor? {
            Bundle.main.url(forResource: file, withExtension: "ttf")
                .flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }
                .flatMap { FontFace.descriptor($0, standIn: standIn) }
        }
        guard let regular = face(regular, "Menlo-Regular"), let bold = face(bold, "Menlo-Bold"),
            let italic = face(italic, "Menlo-Italic"), let boldItalic = face(boldItalic, "Menlo-BoldItalic")
        else {
            Self.log.fault("The app lacks its font \(choice.id, privacy: .public)")
            return nil
        }
        return ConsoleFont(
            choice: choice, name: choice.mudletName, monospaced: true,
            faces: ConsoleFont.Faces(regular: regular, bold: bold, italic: italic, boldItalic: boldItalic))
    }

    private func added(_ choice: ConsoleFontChoice, at file: URL) -> ConsoleFont? {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe), let read = FontFile(data),
            let descriptor = FontFace.descriptor(data, standIn: "Menlo-Regular")
        else { return nil }
        return ConsoleFont(
            choice: choice, name: read.name, monospaced: FontFace.monospaced(descriptor),
            faces: ConsoleFont.Faces(regular: descriptor))
    }
}

/// CoreText's side of a font file: its descriptor, and whether text can be drawn in it
enum FontFace {
    // A trial's text size, and how far from it a sound font's widths and heights stay
    private static let trialSize: CGFloat = 100
    private static let trialWidths: ClosedRange<CGFloat> = 5...300
    private static let trialHeights: ClosedRange<CGFloat> = 20...500
    private static let trialText = "Mudlet"
    // A thousandth of the size: a font's own rounding of its widths
    private static let sameWidth: CGFloat = 0.1

    /// The font in data, with standIn's characters for those it lacks, and with no two of its characters joined into
    /// one sign, as a programming font joins them: desktop's console draws each by itself
    static func descriptor(_ data: Data, standIn: String) -> CTFontDescriptor? {
        guard let font = CTFontManagerCreateFontDescriptorFromData(data as CFData) else { return nil }
        let apart = ["liga", "clig", "calt"].map {
            [kCTFontOpenTypeFeatureTag: $0, kCTFontOpenTypeFeatureValue: 0] as [CFString: Any]
        }
        let attributes: [CFString: Any] = [
            kCTFontCascadeListAttribute: [CTFontDescriptorCreateWithNameAndSize(standIn as CFString, 0)],
            kCTFontFeatureSettingsAttribute: apart,
        ]
        return CTFontDescriptorCreateCopyWithAttributes(font, attributes as CFDictionary)
    }

    static func monospaced(_ descriptor: CTFontDescriptor) -> Bool {
        let widths = asciiWidths(CTFontCreateWithFontDescriptor(descriptor, trialSize, nil))
        guard let least = widths.min(), let most = widths.max() else { return false }
        return most - least < sameWidth
    }

    /// Whether text comes out in the font in data, and not in another that iOS draws in its place, of a size that text
    /// has
    static func draws(_ data: Data) -> Bool {
        guard let descriptor = CTFontManagerCreateFontDescriptorFromData(data as CFData) else { return false }
        let font = CTFontCreateWithFontDescriptor(descriptor, trialSize, nil)
        let letters = Array(trialText.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: letters.count)
        guard CTFontGetGlyphsForCharacters(font, letters, &glyphs, letters.count) else { return false }
        let widths = asciiWidths(font)
        let ascent = CTFontGetAscent(font)
        let height = ascent + CTFontGetDescent(font)
        guard trialWidths.contains(widths.reduce(0, +) / CGFloat(widths.count)), trialHeights.contains(height) else {
            return false
        }
        let text = line(trialText, font)
        let width = min(max(Int(CTLineGetTypographicBounds(text, nil, nil, nil)), 1), 2000)
        guard
            let context = CGContext(
                data: nil, width: width, height: Int(height), bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return false }
        context.setFillColor(gray: 1, alpha: 1)
        context.textPosition = CGPoint(x: 0, y: height - ascent)
        CTLineDraw(text, context)
        guard let pixels = context.data else { return false }
        return UnsafeRawBufferPointer(start: pixels, count: width * Int(height)).contains { $0 != 0 }
    }

    private static func asciiWidths(_ font: CTFont) -> [CGFloat] {
        ConsoleFont.averageSample.map { CGFloat(CTLineGetTypographicBounds(line(String($0), font), nil, nil, nil)) }
    }

    private static func line(_ text: String, _ font: CTFont) -> CTLine {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }
}
