import Foundation

// What the game screen draws and reads of a label apart from its drawing: Android's ui/game/ScriptLabel.kt, its
// labelReading(), AnnounceChanges(), rasterRequest(), fontPx() and fontFamily().

/// How a screen reader is told of a label's new text, as setLabelLiveRegion() gave it
public enum LiveRegion: Sendable, Hashable {
    case off, polite, assertive

    /// From LabelInfo.liveRegion; anything but "polite" and "assertive" is off
    public init(_ wire: String) {
        switch wire {
        case "polite": self = .polite
        case "assertive": self = .assertive
        default: self = .off
        }
    }

    /// What to say when a label's text goes from `before` to `now`, as the desktop says a live label's new text
    /// (`TLabel::announceTextChange()`): the new text, where it changed and is not blank while the region is live;
    /// never the text a label had when first drawn, which has no `before`
    public func announcement(from before: String?, to now: String) -> String? {
        guard self != .off, let before, before != now,
            !now.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return now
    }
}

extension LabelInfo.AccessibleValue {
    /// How far value is from min to max, as a whole percentage, as a screen reader says it, from 0 to 100; 0 for an
    /// empty or unbounded range or a value that is no number. A script can give setLabelAccessibleValue any numbers,
    /// which Android refuses outside a finite range, and converting an infinite or NaN Double to Int stops the app
    public var percent: Int {
        let range = max - min
        guard range > 0, range.isFinite, value.isFinite else { return 0 }
        return Int((Swift.min(Swift.max((value - min) / range, 0), 1) * 100).rounded())
    }
}

/// The kind of the device's fonts nearest to a family a script names
public enum FontKind: Sendable, Hashable {
    case monospace, sansSerif, serif, cursive

    /// By words in the name; nil for none like it, the label's default then. Mono comes before sans, so Mudlet's own
    /// Bitstream Vera Sans Mono is monospace, and serif (and slab) before Roboto and Ubuntu, so Roboto Serif and Roboto
    /// Slab are serif, and Roboto and Ubuntu, a proportional font Mudlet bundles, sans serif.
    public static func of(_ family: String) -> FontKind? {
        let name = family.lowercased()
        func has(_ words: String...) -> Bool { words.contains { name.contains($0) } }
        if has("mono", "courier", "consol", "fixed") { return .monospace }
        if has("sans") { return .sansSerif }
        if has("serif", "slab", "times", "georgia") { return .serif }
        if has("roboto", "ubuntu") { return .sansSerif }
        if has("cursive", "comic", "script", "dancing", "coming soon") { return .cursive }
        return nil
    }
}

/// An image the engine draws for a label (`ScriptWindowsSession.image(_:size:frame:)`)
public struct LabelImageRequest: Sendable, Hashable {
    public var path: String
    public var size: Size
    public var frame: Int?

    public init(_ path: String, size: Size = .zero, frame: Int? = nil) {
        self.path = path
        self.size = size
        self.frame = frame
    }
}

extension LabelInfo {
    /// Qt's default font, where neither a label's style sheet nor its window sets one: 10 pt, in Mudlet's pixels
    public static let defaultFontPx = 10 * pxPerPt

    // LabelStyle.pxPerPt's 96 / 72 in Double: from its Float, a 9 pt window font would be 12.0000003 pixels
    private static let pxPerPt = 96.0 / 72

    /// The raster image or movie frame shown in place of its text: a movie's first frame while it plays, as the app
    /// does not animate it, and the frame it stopped at once paused; nil for none, and for an SVG, which is drawn
    /// under the text
    public var raster: LabelImageRequest? {
        if !movie.isEmpty {
            return LabelImageRequest(
                movie, size: movieSize.isEmpty ? .zero : movieSize,
                frame: moviePaused && movieFrame >= 0 ? movieFrame : nil)
        }
        return !image.isEmpty && !svg ? LabelImageRequest(image) : nil
    }

    /// The size of its text in Mudlet's pixels: its style sheet's, else its window's font's, else Qt's
    public static func fontPx(_ style: LabelStyle, _ window: ScriptWindowInfo) -> Double {
        style.fontSizePx.map(Double.init) ?? (window.fontSize > 0 ? window.fontSize * pxPerPt : defaultFontPx)
    }
}

/// What a screen reader is told of a label that is no gauge's (`GaugeAccessibility` reads those), as Android's
/// docs/phase-f.md, "Touch and TalkBack", has it: a button by its accessible name, else its text, else its tool tip,
/// else its window's name; a label with an accessible value as a progress bar, its text after its name where the name
/// does not say it; a live or named one by its name and, live, its text; one with text by its text, images left out;
/// one with links by its tool tip, else an image's `alt`, else the link's target, else its window's name; a picture, in
/// its text or of its own, by its tool tip, as desktop reads a `QLabel` showing one, where Android reads nothing of a
/// picture of its own; and one of only a colour, white space or a picture with no tool tip, not live and with no link,
/// not at all. A raster image or movie is drawn in place of the text, which is then not read, nor its links followed,
/// as with desktop's `QLabel`, where Android still reads them. Its links are actions but for a click-through label's,
/// which the desktop's screen readers cannot reach either.
public struct LabelReading: Sendable, Hashable {
    /// Nothing is read: no button, value or name, not live, no link to follow, and only a colour, white space, or a
    /// picture with no tool tip
    public var hidden: Bool
    /// What it is read as
    public var name: String
    /// Its text, said after its name
    public var text: String?
    /// As a progress bar
    public var value: LabelInfo.AccessibleValue?
    public var button: Bool
    public var links: [RichText.Link]

    public init(
        hidden: Bool = false, name: String = "", text: String? = nil, value: LabelInfo.AccessibleValue? = nil,
        button: Bool = false, links: [RichText.Link] = []
    ) {
        self.hidden = hidden
        self.name = name
        self.text = text
        self.value = value
        self.button = button
        self.links = links
    }

    public static let decoration = LabelReading(hidden: true)

    /// The label named window, showing label, its text read as rich, its tool tip's text as toolTip
    public static func of(window: String, label: LabelInfo?, rich: RichText?, toolTip: String) -> LabelReading {
        guard let label else { return .decoration }
        // A raster image or movie frame is drawn in place of the text, as a QLabel given a pixmap or movie drops it:
        // its links go with it
        let rich = label.raster == nil ? rich : nil
        let plain = rich?.plain ?? ""
        let images = rich?.images ?? []
        let links = label.clickThrough ? [] : rich?.links ?? []
        // A click-through label takes no click, as Qt gives it no mouse event, so its click callback never runs
        let button = label.accessibleButton && !label.clickThrough
        let accessibleName = label.accessibleName
        let live = LiveRegion(label.liveRegion) != .off
        func blank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        func besides(_ name: String) -> String? {
            guard !blank(plain),
                plain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    != name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            else { return nil }
            return plain
        }
        let readAs = [accessibleName, plain, toolTip].first { !$0.isEmpty } ?? ""
        if let value = label.accessibleValue, !button {
            return LabelReading(
                name: readAs.isEmpty ? window : readAs, text: besides(readAs), value: value, links: links)
        }
        if button {
            return LabelReading(
                name: readAs.isEmpty ? window : readAs,
                text: live && !accessibleName.isEmpty ? besides(accessibleName) : nil, button: true, links: links)
        }
        if accessibleName.isEmpty {
            if !blank(plain) { return LabelReading(name: plain, links: links) }
            func some(_ text: String?) -> String? { text.flatMap { blank($0) ? nil : $0 } }
            // A link stays, to be followed: read by its tool tip, an image's alt, where it goes, else the window's name
            if let first = links.first {
                let alt = images.lazy.compactMap { some($0.alt) }.first
                return LabelReading(name: some(toolTip) ?? alt ?? some(first.href) ?? window, links: links)
            }
            // A picture, in its text or of its own, is read by its tool tip, as desktop reads a QLabel showing one
            let pictured = !images.isEmpty || !label.image.isEmpty || !label.movie.isEmpty
            if pictured, let tip = some(toolTip) { return LabelReading(name: tip) }
            // Though blank, so that its first text is a change VoiceOver hears
            if live { return LabelReading(name: plain) }
            return .decoration
        }
        return LabelReading(name: accessibleName, text: live ? besides(accessibleName) : nil, links: links)
    }
}
