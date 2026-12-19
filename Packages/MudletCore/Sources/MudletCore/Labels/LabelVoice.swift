// What VoiceOver hears of a label besides its reading (`LabelReading`): its live text and how it is said, as Android's
// ScriptLabel.kt's AnnounceChanges() and labelReading() have them, and a gauge's links and the part its click goes
// to, as Qt's hit-testing gives a click to the gauge's labels on the desktop

extension LiveRegion {
    /// Whether its announcement cuts off what VoiceOver is saying, as an assertive region's does; a polite one's waits
    /// for it to finish, as ARIA's and Qt's polite live regions do
    public var interrupts: Bool { self == .assertive }
}

extension LabelInfo {
    /// The text a live label announces, its text read as rich: none while a raster image or movie frame is drawn in
    /// its place, which `LabelReading` leaves unread too
    public func liveText(_ rich: RichText?) -> String {
        raster == nil ? rich?.plain ?? "" : ""
    }
}

/// A link and the label whose text holds it: a gauge's are offered on its back label, which a screen reader reads as
/// the whole gauge
public struct LinkInLabel: Sendable, Hashable {
    /// The label whose text holds it, which follows it
    public var label: String
    public var link: RichText.Link

    public init(label: String, _ link: RichText.Link) {
        self.label = label
        self.link = link
    }
}

extension Gauge {
    /// The links in its labels' text, its text label's first, each followed as its label's reading offers it: none
    /// of a click-through label's, nor of a hidden one's, which is not drawn
    public func links(_ labels: [String: LabelInfo]) -> [LinkInLabel] {
        [text, front, back].compactMap { $0 }.filter(\.shown).flatMap { part -> [LinkInLabel] in
            guard let label = labels[part.name] else { return [] }
            let blank = label.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let rich = blank ? nil : RichText.parse(label.text, baseSizePx: Float(LabelInfo.defaultFontPx))
            return LabelReading.of(window: part.name, label: label, rich: rich, toolTip: "").links.map {
                LinkInLabel(label: part.name, $0)
            }
        }
    }

    /// The part of it a screen reader's or keyboard's click goes to, where one takes clicks, as Qt gives a click to the
    /// topmost shown widget under it that takes mouse events: its text label, which Geyser draws over the whole of
    /// it, unless hidden or click-through, and nil where that has no click callback, as a QLabel without one passes
    /// the click to its parent, not to a label under it; else its front or its back, whichever has one, front first,
    /// as a click lands on either, by where the front's edge is: not by that edge, so that the gauge stays a button
    /// as its value moves
    public func clicked(_ labels: [String: LabelInfo]) -> ScriptWindowInfo? {
        let parts = [text, front, back].compactMap { $0 }.filter { $0.shown && labels[$0.name]?.clickThrough != true }
        if let text, parts.first?.key == text.key { return labels[text.name]?.accessibleButton == true ? text : nil }
        return parts.first { labels[$0.name]?.accessibleButton == true }
    }
}
