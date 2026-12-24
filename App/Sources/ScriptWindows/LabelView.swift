import MudletCore
import SwiftUI
import UIKit

/// A label (Android's ScriptLabel), drawn as Qt's QLabel draws it at its scale from Mudlet's pixels: its own colour,
/// its style sheet's box, its raster image or movie frame at its own size, or its SVG fitted under its rich text. A
/// link in its text, or a linked image, is followed when tapped, and is an action for VoiceOver; its tool tip shows
/// where a pointer rests. VoiceOver reads it as `LabelReading` says, or as a gauge's part; a live one has its new text
/// said; a clickable one is a button that VoiceOver and the keyboard click at its middle. Its touches are
/// `LabelTouches`'.
// Not yet: a link's own colour, as SwiftUI draws links in the tint.
struct LabelWindowView: View {
    let session: ScriptWindowsSession
    let window: ScriptWindowInfo

    var body: some View {
        let labels = session.state.labels
        let gauge = session.state.gauges.values.first { $0.parts.contains(window.key) }
        LabelDrawing(
            session: session, window: window, label: labels[window.name], gauge: gauge,
            gaugeLabels: gaugeLabels(gauge, labels), retryImages: session.retryImages(for: window.name)
        )
        .equatable()
    }

    // A gauge's back label reads the whole gauge, so it is drawn again when any of its labels changes
    private func gaugeLabels(_ gauge: MudletCore.Gauge?, _ labels: [String: LabelInfo]) -> [String: LabelInfo] {
        guard let gauge, gauge.back.key == window.key else { return [:] }
        var parts: [String: LabelInfo] = [:]
        for part in [gauge.back, gauge.front] + (gauge.text.map { [$0] } ?? []) { parts[part.name] = labels[part.name] }
        return parts
    }
}

/// The label from what it shows alone, so that a change to another label, which changes the session's state, neither
/// parses its text and style sheet again nor decodes its images: Scripts rewrite labels many times a second. Its
/// body reads nothing of the session's observed state, which would draw it again at any change. While an image it
/// asked for is missing, the label draws again as the windows change, to ask for it.
private struct LabelDrawing: View, Equatable {
    let session: ScriptWindowsSession
    let window: ScriptWindowInfo
    let label: LabelInfo?
    let gauge: MudletCore.Gauge?
    /// A gauge's labels by name, on its back label, which reads them all
    let gaugeLabels: [String: LabelInfo]
    /// Changes while an image is missing, so that the label asks for its own again
    let retryImages: Int?

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.session === b.session && a.window == b.window && a.label == b.label && a.gauge == b.gauge
            && a.gaugeLabels == b.gaugeLabels && a.retryImages == b.retryImages
    }

    var body: some View {
        // MudletCore's, named in full: SwiftUI has a LabelStyle too
        let style = MudletCore.LabelStyle.parse(label?.styleSheet ?? "")
        let rich: RichText? = label.flatMap { label in
            label.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil : RichText.parse(label.text, baseSizePx: Float(LabelInfo.fontPx(style, window)))
        }
        let toolTip =
            label.map {
                $0.toolTip.isEmpty ? "" : RichText.parse($0.toolTip, baseSizePx: Float(LabelInfo.defaultFontPx)).plain
            }
            ?? ""
        GeometryReader { proxy in
            let geometry = window.geometry
            LabelBody(
                session: session, window: window, label: label, style: style, rich: rich,
                sx: geometry.width > 0 ? proxy.size.width / CGFloat(geometry.width) : 1,
                sy: geometry.height > 0 ? proxy.size.height / CGFloat(geometry.height) : 1)
        }
        .clipped()
        .environment(\.labelImageRetry, retryImages)
        // A style sheet's left and right, and Qt's alignments, are the screen's, whatever the app's language
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(!(label?.clickThrough ?? false))
        .modifier(ToolTip(text: toolTip))
        .modifier(
            LabelAccessibility(
                session: session, gauge: gauge, gaugeLabels: gaugeLabels, window: window, label: label,
                reading: LabelReading.of(window: window.name, label: label, rich: rich, toolTip: toolTip))
        )
        .modifier(LiveAnnouncements(text: label?.liveText(rich) ?? "", region: LiveRegion(label?.liveRegion ?? "")))
    }
}

extension EnvironmentValues {
    /// `ScriptWindowsSession.retryImages(for:)` of the label drawn: each view that asks for an image declares it, so
    /// that it draws again, as `LabelDrawing` does, rather than SwiftUI finding its own inputs unchanged
    @Entry var labelImageRetry: Int? = nil
}

/// The colour Qt draws a label's text and border in where its sheet sets none: the console's foreground
private let labelForeground = 0xFFC0_C0C0
/// The colour Qt draws a link in where the text sets none
private let linkColour = 0xFF4A_A3FF
/// A background image tiled more often than this is not drawn, as each frame would draw every tile
private let maxTiles: CGFloat = 4096

/// What a label draws, sx by sy points to each of its Mudlet pixels: its own colour, then its style sheet's margin,
/// background, border and padding, then its raster image, or its SVG under its text
private struct LabelBody: View {
    let session: ScriptWindowsSession
    let window: ScriptWindowInfo
    let label: LabelInfo?
    let style: MudletCore.LabelStyle
    let rich: RichText?
    let sx: CGFloat
    let sy: CGFloat
    @Environment(\.labelImageRetry) private var imageRetry

    var body: some View {
        // Read so that it draws again, asking for a missing image again, when this changes
        let _ = imageRetry
        let scale = min(sx, sy)
        let border = CGFloat(style.drawnBorderWidth) * scale
        let shape = RoundedRectangle(cornerRadius: max(CGFloat(style.borderRadius) * scale, 0))
        let inner = Edges(
            style.padding.top + style.drawnBorderWidth, style.padding.right + style.drawnBorderWidth,
            style.padding.bottom + style.drawnBorderWidth, style.padding.left + style.drawnBorderWidth)
        ZStack {
            // The colour setBackgroundColor() gave the label fills it, margin and all, only where its sheet draws no
            // box of its own, as Qt's style sheets decide for a QLabel
            if !style.drawsBox, let own = Color(argb: window.backgroundArgb) {
                own
            }
            ZStack {
                LabelFillView(fill: style.background, shape: shape)
                if let path = style.backgroundImage {
                    TiledImage(session: session, label: window.name, path: path, scale: scale).clipShape(shape)
                }
                if let path = style.borderImage, let png = session.image(path, for: window.name)?.png,
                    let image = UIImage(data: png)
                {
                    Image(uiImage: image).resizable().clipShape(shape)
                }
                if border > 0 {
                    shape.strokeBorder(
                        Color(argb: style.borderColor ?? style.color ?? labelForeground) ?? .clear, lineWidth: border)
                }
                LabelContentView(session: session, label: label, style: style, rich: rich, sx: sx, sy: sy)
                    .padding(insets(inner))
            }
            .padding(insets(style.margin))
        }
    }

    private func insets(_ edges: Edges) -> EdgeInsets {
        EdgeInsets(
            top: max(CGFloat(edges.top) * sy, 0), leading: max(CGFloat(edges.left) * sx, 0),
            bottom: max(CGFloat(edges.bottom) * sy, 0), trailing: max(CGFloat(edges.right) * sx, 0))
    }
}

/// A style sheet's background: one colour, or a linear gradient across the box
private struct LabelFillView: View {
    let fill: LabelFill?
    let shape: RoundedRectangle

    var body: some View {
        switch fill {
        case .solid(let argb):
            shape.fill(Color(argb: argb) ?? .clear)
        case .gradient(let gradient):
            shape.fill(
                LinearGradient(
                    stops: gradient.stops.map {
                        SwiftUI.Gradient.Stop(color: Color(argb: $0.argb) ?? .clear, location: CGFloat($0.position))
                    },
                    startPoint: UnitPoint(x: CGFloat(gradient.x1), y: CGFloat(gradient.y1)),
                    endPoint: UnitPoint(x: CGFloat(gradient.x2), y: CGFloat(gradient.y2))))
        case nil:
            EmptyView()
        }
    }
}

/// A `background-image`, tiled from the top left, each tile at its own size in Mudlet's pixels
private struct TiledImage: View {
    let session: ScriptWindowsSession
    let label: String
    let path: String
    let scale: CGFloat
    @Environment(\.labelImageRetry) private var imageRetry

    var body: some View {
        let _ = imageRetry
        GeometryReader { proxy in
            if scale > 0, let image = session.image(path, for: label), image.size.width > 0, image.size.height > 0,
                CGFloat(image.size.width) * scale >= 1, CGFloat(image.size.height) * scale >= 1,
                proxy.size.width / (CGFloat(image.size.width) * scale) * proxy.size.height
                    / (CGFloat(image.size.height) * scale) <= maxTiles,
                // A UIImage's scale is its pixels to a point: each of the file's pixels is scale points
                let tile = UIImage(data: image.png, scale: 1 / scale)
            {
                Image(uiImage: tile).resizable(resizingMode: .tile)
            }
        }
    }
}

/// Inside the label's padding: its raster image at its own size, or its SVG and its text, placed by its alignment
private struct LabelContentView: View {
    let session: ScriptWindowsSession
    let label: LabelInfo?
    let style: MudletCore.LabelStyle
    let rich: RichText?
    let sx: CGFloat
    let sy: CGFloat
    @Environment(\.labelImageRetry) private var imageRetry

    var body: some View {
        let _ = imageRetry
        let alignment = Alignment(
            horizontal: horizontal(style.hAlign),
            vertical: style.vAlign == .top ? .top : style.vAlign == .bottom ? .bottom : .center)
        ZStack {
            if let label, label.svg, !label.image.isEmpty {
                LabelSvgView(session: session, label: label)
            }
            if let raster = label?.raster {
                if let image = session.image(raster.path, size: raster.size, frame: raster.frame, for: label?.name),
                    let drawn = UIImage(data: image.png)
                {
                    Image(uiImage: drawn)
                        .resizable()
                        .frame(width: CGFloat(image.size.width) * sx, height: CGFloat(image.size.height) * sy)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
                }
            } else if let rich, let label {
                LabelTextView(
                    session: session, label: label.name, rich: rich, style: style, scale: min(sx, sy),
                    followable: !label.clickThrough
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            }
        }
    }
}

/// Qt's alignment across, justified text drawn from the left as a label's line is never wrapped
private func horizontal(_ align: HAlign?) -> HorizontalAlignment {
    switch align {
    case .center: .center
    case .right: .trailing
    default: .leading
    }
}

/// A label's SVG, under its text as Qt draws it: fitted to the label keeping its shape, centred, sheared and turned
/// by its rotation about the centre, and tinted. The engine draws it at the size it is shown, once its own size says
/// what that is.
private struct LabelSvgView: View {
    let session: ScriptWindowsSession
    let label: LabelInfo
    @Environment(\.displayScale) private var displayScale
    @Environment(\.labelImageRetry) private var imageRetry

    var body: some View {
        let _ = imageRetry
        GeometryReader { proxy in
            if let natural = session.image(label.image, for: label.name), natural.size.width > 0,
                natural.size.height > 0,
                case let fit = min(
                    proxy.size.width / CGFloat(natural.size.width), proxy.size.height / CGFloat(natural.size.height)),
                fit > 0, fit.isFinite
            {
                let w = CGFloat(natural.size.width) * fit
                let h = CGFloat(natural.size.height) * fit
                let pixels = Size(
                    width: Int(min(max((w * displayScale).rounded(), 1), 4096)),
                    height: Int(min(max((h * displayScale).rounded(), 1), 4096)))
                let image = session.image(label.image, size: pixels) ?? natural
                if let drawn = UIImage(data: image.png, scale: displayScale) {
                    tinted(Image(uiImage: drawn).resizable())
                        .frame(width: w, height: h)
                        .transformEffect(shear(w, h))
                        .rotationEffect(.degrees(label.svgRotation))
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
        }
    }

    @ViewBuilder private func tinted(_ image: Image) -> some View {
        if label.svgTint >= ColorRun.rgbFlag {
            image.renderingMode(.template)
                .foregroundStyle(Color(rgb: label.svgTint).opacity(Double(min(max(label.svgTintAlpha, 0), 255)) / 255))
        } else {
            image
        }
    }

    // About the image's centre, as Mudlet's TLabel shears it
    private func shear(_ w: CGFloat, _ h: CGFloat) -> CGAffineTransform {
        CGAffineTransform(translationX: -w / 2, y: -h / 2)
            .concatenating(
                CGAffineTransform(a: 1, b: CGFloat(label.svgShearY), c: CGFloat(label.svgShearX), d: 1, tx: 0, ty: 0)
            )
            .concatenating(CGAffineTransform(translationX: w / 2, y: h / 2))
    }
}

/// A label's rich text, unwrapped as QLabel draws it, each of its lines (`RichText.lines`) aligned as its block says,
/// with its images in the line on its baseline, a linked one followed when tapped as its link's text is: the engine's
/// files, or a `data:` URL's, which the app decodes as Qt's QTextDocument does; a web URL, which QTextDocument does not
/// fetch either, is not asked for. Its sizes are the script's pixels at the label's scale, not Dynamic Type's, as the
/// script laid the label out for them (Android's choice too); a player who needs them larger zooms.
private struct LabelTextView: View {
    let session: ScriptWindowsSession
    let label: String
    let rich: RichText
    let style: MudletCore.LabelStyle
    let scale: CGFloat
    let followable: Bool

    @Environment(\.labelImageRetry) private var imageRetry

    // A link's target as a URL a Text can carry: a script's href need not be a valid URL, so it is found by its place
    private static let linkScheme = "mudlet-label-link"

    var body: some View {
        let _ = imageRetry
        let hrefs = rich.hrefs
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rich.lines.enumerated()), id: \.offset) { _, line in
                self.line(line, hrefs: hrefs)
                    .fixedSize()
                    .frame(
                        maxWidth: .infinity,
                        alignment: Alignment(horizontal: horizontal(line.align ?? style.hAlign), vertical: .center))
            }
        }
        .foregroundStyle(Color(argb: style.color ?? labelForeground) ?? .clear)
        .tint(Color(argb: linkColour))
        // The label is one element to VoiceOver, but XCTest's accessibility audit names this text by itself too
        .modifier(ProbedIdentifier())
        .environment(
            \.openURL,
            OpenURLAction { url in
                guard url.scheme == Self.linkScheme,
                    let index = Int(url.absoluteString.dropFirst(Self.linkScheme.count + 1)),
                    hrefs.indices.contains(index)
                else { return .discarded }
                // Called on the main thread, whether or not the SDK's handler says so
                MainActor.assumeIsolated { session.followLabelLink(label, href: hrefs[index]) }
                return .handled
            })
    }

    /// A line as one Text, or with images, its pieces side by side on their baseline, as a Text cannot carry an
    /// image's link and a label's line is never wrapped
    @ViewBuilder private func line(_ line: RichText.Line, hrefs: [String]) -> some View {
        if line.hasImage {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                ForEach(Array(line.pieces.enumerated()), id: \.offset) { _, piece in
                    switch piece {
                    case .text(let spans):
                        text(spans)
                    case .image(let image, let link):
                        if let drawn = inline(image) {
                            if followable, let link, hrefs.indices.contains(link) {
                                Image(uiImage: drawn)
                                    .contentShape(Rectangle())
                                    .onTapGesture { session.followLabelLink(label, href: hrefs[link]) }
                            } else {
                                Image(uiImage: drawn)
                            }
                        }
                    }
                }
            }
        } else {
            text(
                line.pieces.flatMap { piece -> [RichText.LinkedSpan] in
                    if case .text(let spans) = piece { spans } else { [] }
                })
        }
    }

    private func text(_ spans: [RichText.LinkedSpan]) -> Text {
        var plain = AttributedString()
        for linked in spans {
            var span = linked.span
            // An empty line's height is its font's, which an empty Text does not take
            if spans.count == 1, span.text.isEmpty { span.text = "\u{200B}" }
            plain += run(span, link: followable ? linked.link.flatMap { URL(string: "\(Self.linkScheme):\($0)") } : nil)
        }
        return Text(plain)
    }

    private func run(_ span: RichText.Span, link: URL?) -> AttributedString {
        let spanStyle = span.style
        var run = AttributedString(span.text)
        let size = max(CGFloat(spanStyle.drawnSizePx) * scale, 1)
        run[AttributeScopes.SwiftUIAttributes.FontAttribute.self] = font(spanStyle, size: size)
        if let color = Color(argb: spanStyle.color) {
            run.foregroundColor = color
        } else if spanStyle.href != nil {
            run.foregroundColor = Color(argb: linkColour)
        }
        if let background = Color(argb: spanStyle.background) { run.backgroundColor = background }
        // Drawn as a link whether or not it is followed, as QLabel draws one whatever its text interaction
        if spanStyle.underline || spanStyle.href != nil { run.underlineStyle = Text.LineStyle.single }
        if spanStyle.strike { run.strikethroughStyle = Text.LineStyle.single }
        if spanStyle.raise != 0 {
            run[AttributeScopes.SwiftUIAttributes.BaselineOffsetAttribute.self] = CGFloat(spanStyle.raise) * size
        }
        if let link { run.link = link }
        return run
    }

    private func font(_ spanStyle: RichText.Style, size: CGFloat) -> Font {
        let weight: Font.Weight? =
            spanStyle.bold ? .bold : style.fontWeight.map { fontWeight($0) }
        let kind: FontKind? = (spanStyle.family ?? style.fontFamily).flatMap { FontKind.of($0) }
        var font: Font
        switch kind {
        case .monospace: font = .system(size: size, weight: weight, design: .monospaced)
        case .serif: font = .system(size: size, weight: weight, design: .serif)
        case .cursive: font = Font.custom("Snell Roundhand", fixedSize: size).weight(weight ?? .regular)
        case .sansSerif, nil: font = .system(size: size, weight: weight, design: .default)
        }
        if spanStyle.italic || style.italic == true { font = font.italic() }
        return font
    }

    private func fontWeight(_ css: Int) -> Font.Weight {
        switch css {
        case ..<150: .ultraLight
        case ..<250: .thin
        case ..<350: .light
        case ..<450: .regular
        case ..<550: .medium
        case ..<650: .semibold
        case ..<750: .bold
        case ..<850: .heavy
        default: .black
        }
    }

    /// An inline image at its size in points, or a blank of that size while its file has not come; nil for none
    private func inline(_ image: RichText.Image) -> UIImage? {
        var decoded: UIImage?
        var pixels: (Int, Int)?
        if let bytes = image.data() {
            decoded = UIImage(data: Data(bytes), scale: 1)
            if let decoded { pixels = (Int(decoded.size.width), Int(decoded.size.height)) }
        } else if !image.path.contains("://"), let file = session.image(image.path, for: label) {
            decoded = UIImage(data: file.png, scale: 1)
            pixels = (file.size.width, file.size.height)
        }
        guard let extent = image.size(pixels?.0, pixels?.1) else { return nil }
        let size = CGSize(width: CGFloat(extent.0) * scale, height: CGFloat(extent.1) * scale)
        guard size.width >= 1, size.height >= 1 else { return nil }
        return UIGraphicsImageRenderer(size: size).image { _ in
            decoded?.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

/// The label's tool tip where a pointer rests on it, and none where it has none
private struct ToolTip: ViewModifier {
    let text: String

    func body(content: Content) -> some View {
        if text.isEmpty {
            content
        } else {
            content.help(Text(verbatim: text))
        }
    }
}

/// A gauge's part as `GaugeAccessibility` reads it; any other label as its reading says: one element by its name,
/// its text or progress as its value, its links as actions, and where it is a button, its click and right-click
private struct LabelAccessibility: ViewModifier {
    let session: ScriptWindowsSession
    let gauge: MudletCore.Gauge?
    let gaugeLabels: [String: LabelInfo]
    let window: ScriptWindowInfo
    let label: LabelInfo?
    let reading: LabelReading

    func body(content: Content) -> some View {
        if let gauge {
            content.modifier(
                GaugeAccessibility(session: session, gauge: gauge, labels: gaugeLabels, window: window, label: label))
        } else if reading.hidden || reading.name.isEmpty {
            content.accessibilityHidden(true)
        } else {
            content
                .accessibilityElement(children: LabelProbe.mode == "contain" ? .contain : .ignore)
                .accessibilityLabel(Text(verbatim: reading.name))
                .accessibilityValue(value)
                .accessibilityIdentifier(AccessibilityIDs.scriptLabel)
                .accessibilityActions {
                    linkActions(reading.links.map { LinkInLabel(label: window.name, $0) }, session: session)
                }
                .modifier(LabelClick(session: session, clicked: reading.button ? window : nil))
        }
    }

    private var value: Text {
        guard let progress = reading.value else { return Text(verbatim: reading.text ?? "") }
        guard let text = reading.text else { return Text(.windowsGaugePercent(progress.percent)) }
        return Text(.windowsLabelTextAndValue(text, String(localized: .windowsGaugePercent(progress.percent))))
    }
}

/// VoiceOver reads a gauge once, on its back label, as a progress bar: the accessible value Mudlet has, else the
/// front's share of the back. The value is said as Mudlet rounds it, not as the progress bar would. Its labels' links
/// are its actions, and where the part a click lands on takes clicks, it is a button that clicks it.
private struct GaugeAccessibility: ViewModifier {
    let session: ScriptWindowsSession
    let gauge: MudletCore.Gauge
    /// Its labels, by name
    let labels: [String: LabelInfo]
    let window: ScriptWindowInfo
    let label: LabelInfo?

    func body(content: Content) -> some View {
        if gauge.back.key == window.key {
            let percent = label?.accessibleValue?.percent ?? gauge.percent
            let clicked = gauge.clicked(labels)
            content
                .accessibilityRepresentation {
                    // The value on the progress bar itself: outside, the bar's own percentage may be the one read
                    ProgressView(value: Double(min(max(percent, 0), 100)), total: 100) {
                        Text(
                            verbatim: label.flatMap { $0.accessibleName.isEmpty ? nil : $0.accessibleName }
                                ?? gauge.name)
                    }
                    .accessibilityValue(Text(.windowsGaugePercent(percent)))
                    .accessibilityActions { linkActions(gauge.links(labels), session: session) }
                }
                .modifier(LabelClick(session: session, clicked: clicked))
        } else {
            content.accessibilityHidden(true)
        }
    }
}

/// Each link of a label's text as an action, followed by the label whose text it is
@MainActor private func linkActions(_ links: [LinkInLabel], session: ScriptWindowsSession) -> some View {
    ForEach(Array(links.enumerated()), id: \.offset) { _, link in
        Button {
            session.followLabelLink(link.label, href: link.link.href)
        } label: {
            Text(.windowsLabelFollowLink(link.link.text.isEmpty ? link.link.href : link.link.text))
        }
    }
}

/// A label that takes clicks as a button, which VoiceOver's activation, Full Keyboard Access, and Return or Space where
/// the keyboard has focused it click at its middle with Mudlet's left button, as Android's TalkBack does; and an action
/// that clicks it with the right one, as Android's long press does. Nothing for nil.
private struct LabelClick: ViewModifier {
    let session: ScriptWindowsSession
    /// The label clicked
    let clicked: ScriptWindowInfo?
    // When the left button last clicked it from here
    @State private var lastClick: ContinuousClock.Instant?

    func body(content: Content) -> some View {
        if let clicked {
            content
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { click(clicked) }
                .accessibilityAction(named: Text(.windowsLabelRightClick)) {
                    session.click(clicked, button: PointerEvent.rightButton)
                }
                // With a hardware keyboard alone: on a phone without one, SwiftUI gives a view that can have the keyboard's
                // focus it as a menu opens over the game, and iOS puts its on-screen keyboard up for it
                .focusable(PadConditions.shared.hardwareKeyboard, interactions: .activate)
                .onKeyPress(keys: [.return, .space]) { _ in
                    click(clicked)
                    return .handled
                }
        } else {
            content
        }
    }

    // One key may reach both the activation and onKeyPress, where Full Keyboard Access is on and the label also has
    // the keyboard's focus: a script's toggle would toggle twice, so a second click so soon after is the same one
    private func click(_ label: ScriptWindowInfo) {
        let now = ContinuousClock.now
        if let lastClick, now - lastClick < .milliseconds(250) { return }
        lastClick = now
        session.click(label, button: PointerEvent.leftButton)
    }
}

/// Has VoiceOver say a live label's new text, as the desktop does (`TLabel::announceTextChange()`): an assertive
/// one's at once, over what it is saying, and a polite one's after it
private struct LiveAnnouncements: ViewModifier {
    let text: String
    let region: LiveRegion

    func body(content: Content) -> some View {
        content.onChange(of: text) { before, now in
            guard let said = region.announcement(from: before, to: now) else { return }
            // Default priority would cut off what VoiceOver is saying too; low waits for it
            let priority: UIAccessibilityPriority = region.interrupts ? .high : .low
            UIAccessibility.post(
                notification: .announcement,
                argument: NSAttributedString(
                    string: said,
                    attributes: [
                        .accessibilitySpeechAnnouncementPriority: priority.rawValue,
                        .accessibilitySpeechQueueAnnouncement: !region.interrupts,
                    ]))
        }
    }
}

@MainActor enum LabelProbe { static var mode = "with" }

private struct ProbedIdentifier: ViewModifier {
    func body(content: Content) -> some View {
        if LabelProbe.mode == "without" {
            content
        } else {
            content.accessibilityIdentifier(AccessibilityIDs.scriptLabel)
        }
    }
}
