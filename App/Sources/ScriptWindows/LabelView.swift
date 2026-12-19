import MudletCore
import SwiftUI
import UIKit

/// A label (Android's ScriptLabel), drawn as Qt's QLabel draws it at its scale from Mudlet's pixels: its own colour,
/// its style sheet's box, its raster image or movie frame at its own size, or its SVG fitted under its rich text. A
/// link in its text is followed when tapped, and is an action for VoiceOver; its tool tip shows where a pointer rests.
/// VoiceOver reads it as `LabelReading` says, or as a gauge's part; a live one has its new text said.
// Not yet: touches as Mudlet's pointer events, which a clickable label's VoiceOver button needs to press it; a
// clickable label's 44-point touch area; the tool tip on a long press; a link's own colour, as SwiftUI draws links in
// the tint; a movie's animation.
struct LabelWindowView: View {
    let session: ScriptWindowsSession
    let window: ScriptWindowInfo

    var body: some View {
        let label = session.state.labels[window.name]
        let gauge = session.state.gauges.values.first { $0.parts.contains(window.key) }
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
        // A style sheet's left and right, and Qt's alignments, are the screen's, whatever the app's language
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(!(label?.clickThrough ?? false))
        .modifier(ToolTip(text: toolTip))
        .modifier(
            LabelAccessibility(
                gauge: gauge, window: window, label: label,
                reading: LabelReading.of(window: window.name, label: label, rich: rich, toolTip: toolTip),
                follow: { session.followLabelLink(window.name, href: $0) })
        )
        .modifier(LiveAnnouncements(text: rich?.plain ?? "", region: LiveRegion(label?.liveRegion ?? "")))
    }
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

    var body: some View {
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
                    TiledImage(session: session, path: path, scale: scale).clipShape(shape)
                }
                if let path = style.borderImage, let png = session.image(path)?.png, let image = UIImage(data: png) {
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
    let path: String
    let scale: CGFloat

    var body: some View {
        GeometryReader { proxy in
            if scale > 0, let image = session.image(path), image.size.width > 0, image.size.height > 0,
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

    var body: some View {
        let alignment = Alignment(
            horizontal: horizontal(style.hAlign),
            vertical: style.vAlign == .top ? .top : style.vAlign == .bottom ? .bottom : .center)
        ZStack {
            if let label, label.svg, !label.image.isEmpty {
                LabelSvgView(session: session, label: label)
            }
            if let raster = label?.raster {
                if let image = session.image(raster.path, size: raster.size, frame: raster.frame),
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

    var body: some View {
        GeometryReader { proxy in
            if let natural = session.image(label.image), natural.size.width > 0, natural.size.height > 0,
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

/// A label's rich text, unwrapped as QLabel draws it, a line for each of its blocks aligned as it says, with its
/// images in the line on its baseline: the engine's files, or a `data:` URL's, which the app decodes as Qt's
/// QTextDocument does; a web URL, which QTextDocument does not fetch either, is not asked for. Its sizes are the
/// script's pixels at the label's scale, not Dynamic Type's, as the script laid the label out for them (Android's
/// choice too); a player who needs them larger zooms.
private struct LabelTextView: View {
    let session: ScriptWindowsSession
    let label: String
    let rich: RichText
    let style: MudletCore.LabelStyle
    let scale: CGFloat
    let followable: Bool

    // A link's target as a URL a Text can carry: a script's href need not be a valid URL, so it is found by its place
    private static let linkScheme = "mudlet-label-link"

    var body: some View {
        let hrefs = rich.blocks.flatMap { $0.spans.compactMap(\.style.href) }
        // Each block's first link's place among them all
        let starts = rich.blocks.reduce(into: [0]) { starts, block in
            starts.append((starts.last ?? 0) + block.spans.filter { $0.style.href != nil }.count)
        }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rich.blocks.enumerated()), id: \.offset) { index, block in
                line(block, firstLink: starts[index])
                    .fixedSize()
                    .multilineTextAlignment(textAlignment(block.align ?? style.hAlign))
                    .frame(
                        maxWidth: .infinity,
                        alignment: Alignment(horizontal: horizontal(block.align ?? style.hAlign), vertical: .center))
            }
        }
        .foregroundStyle(Color(argb: style.color ?? labelForeground) ?? .clear)
        .tint(Color(argb: linkColour))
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

    private func textAlignment(_ align: HAlign?) -> TextAlignment {
        switch align {
        case .center: .center
        case .right: .trailing
        default: .leading
        }
    }

    /// A block's spans as one Text: with images, as an interpolation, as `Text + Text` is deprecated from iOS 26
    private func line(_ block: RichText.Block, firstLink: Int) -> Text {
        var linkIndex = firstLink
        var pieces: [Text] = []
        var plain = AttributedString()
        var hasImage = false
        for span in block.spans {
            var link: URL?
            if span.style.href != nil {
                if followable { link = URL(string: "\(Self.linkScheme):\(linkIndex)") }
                linkIndex += 1
            }
            if let image = span.style.image {
                hasImage = true
                pieces.append(Text(plain))
                plain = AttributedString()
                if let drawn = inline(image) { pieces.append(Text(Image(uiImage: drawn))) }
            } else {
                plain += run(span, link: link)
            }
        }
        guard hasImage else { return Text(plain) }
        pieces.append(Text(plain))
        var interpolation = LocalizedStringKey.StringInterpolation(literalCapacity: 0, interpolationCount: pieces.count)
        for piece in pieces { interpolation.appendInterpolation(piece) }
        return Text(LocalizedStringKey(stringInterpolation: interpolation))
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
        } else if !image.path.contains("://"), let file = session.image(image.path) {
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
/// its text or progress as its value, a button where it is one, and its links as actions
private struct LabelAccessibility: ViewModifier {
    let gauge: MudletCore.Gauge?
    let window: ScriptWindowInfo
    let label: LabelInfo?
    let reading: LabelReading
    let follow: @MainActor (String) -> Void

    func body(content: Content) -> some View {
        if gauge != nil {
            content.modifier(GaugeAccessibility(gauge: gauge, window: window, label: label))
        } else if reading.hidden || reading.name.isEmpty {
            content.accessibilityHidden(true)
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: reading.name))
                .accessibilityValue(value)
                .accessibilityAddTraits(reading.button ? .isButton : [])
                .accessibilityActions {
                    ForEach(Array(reading.links.enumerated()), id: \.offset) { _, link in
                        Button {
                            follow(link.href)
                        } label: {
                            Text(.windowsLabelFollowLink(link.text.isEmpty ? link.href : link.text))
                        }
                    }
                }
        }
    }

    private var value: Text {
        guard let progress = reading.value else { return Text(verbatim: reading.text ?? "") }
        guard let text = reading.text else { return Text(.windowsGaugePercent(progress.percent)) }
        return Text(.windowsLabelTextAndValue(text, String(localized: .windowsGaugePercent(progress.percent))))
    }
}

/// Has VoiceOver say a live label's new text, as the desktop does (`TLabel::announceTextChange()`): an assertive
/// one's at once, over what it is saying
private struct LiveAnnouncements: ViewModifier {
    let text: String
    let region: LiveRegion

    func body(content: Content) -> some View {
        content.onChange(of: text) { before, now in
            guard let said = region.announcement(from: before, to: now) else { return }
            let priority: UIAccessibilityPriority = region == .assertive ? .high : .default
            UIAccessibility.post(
                notification: .announcement,
                argument: NSAttributedString(
                    string: said, attributes: [.accessibilitySpeechAnnouncementPriority: priority.rawValue]))
        }
    }
}
