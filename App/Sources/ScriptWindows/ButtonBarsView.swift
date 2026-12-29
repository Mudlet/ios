import MudletCore
import SwiftUI
import UIKit

/// The game area with the profile's button bars around it (Android's ScriptButtonBars): rows above and below
/// `content`, and strips at its sides, as ButtonBarLayout places them. `content` gets what the bars leave, so that
/// Mudlet's main window is that, as the GUI's bars take their room from its main console. `fitted` is whether the game
/// screen lays the area out fitted, which decides where a side or floating bar goes. The rows wait for the keyboard to
/// go on a phone on its side, where one is all the height it leaves the game's text. A tap on a button sends
/// pressButton; the engine's next buttonBars shows what it did. `enabled` is false while no engine can be told. A
/// command's keyboard shortcut is the engine's (IEngine.pressKey runs a key binding first, the command after), not a
/// shortcut of the app's, which would take the key from a game's bindings.
struct ButtonBarsView<Content: View>: View {
    let session: ScriptWindowsSession
    let fitted: Bool
    var enabled = true
    @ViewBuilder let content: () -> Content
    @ScaledMetric(relativeTo: .body) private var stripWidth = BarMetrics.maxStripWidth
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var rowsWait: Bool { verticalSizeClass == .compact && PadConditions.shared.keyboardUp }

    var body: some View {
        GeometryReader { proxy in
            let sides = Dictionary(grouping: ButtonBarLayout.of(session.buttonBars, fitted: fitted), by: \.side)
            // No button is bigger than the game area, so that what a sheet's lengths or a long name ask has a bound
            let area = CGSize(
                width: max(proxy.size.width, BarMetrics.minButton), height: max(proxy.size.height, BarMetrics.minButton)
            )
            let rowHeight = proxy.size.height * BarMetrics.maxRowShare
            let stripMax = min(stripWidth, max(BarMetrics.maxStripWidth, proxy.size.width * BarMetrics.maxStripShare))
            VStack(spacing: 0) {
                if !rowsWait, let bars = sides[.top] {
                    BarRowView(session: session, bars: bars, maxHeight: rowHeight, area: area, enabled: enabled)
                }
                HStack(spacing: 0) {
                    if let bars = sides[.start] {
                        BarStripView(session: session, bars: bars, maxWidth: stripMax, area: area, enabled: enabled)
                    }
                    content().frame(maxWidth: .infinity, maxHeight: .infinity)
                        // Read before the bars, as on Android, which reads them after the game area's windows
                        .accessibilitySortPriority(1)
                    if let bars = sides[.end] {
                        BarStripView(session: session, bars: bars, maxWidth: stripMax, area: area, enabled: enabled)
                    }
                }
                if !rowsWait, let bars = sides[.bottom] {
                    BarRowView(session: session, bars: bars, maxHeight: rowHeight, area: area, enabled: enabled)
                }
            }
            .accessibilityElement(children: .contain)
        }
    }
}

enum BarMetrics {
    // Apple's least size of a control that a finger can hit; a button, and an empty place of a bar's grid, is never
    // smaller
    static let minButton: CGFloat = 44
    static let icon: CGFloat = 24
    // A strip at a side of the game area takes no more of its width than this at the default text size, and as the
    // player's text grows, no more than maxStripShare of it; the rows above and below no more of its height than
    // maxRowShare each. They scroll instead.
    static let maxStripWidth: CGFloat = 160
    static let maxStripShare: CGFloat = 1.0 / 3
    static let maxRowShare: CGFloat = 0.25
    // A button's room around its content and around itself, in the sheet's pixels, where its style sheet sets none
    static let padding = Edges(0, 12, 0, 12)
    static let margin = Edges(2, 2, 2, 2)
}

/// Bars side by side in a row across the game area, as high as they are up to maxHeight, scrolling when they do not fit
struct BarRowView: View {
    let session: ScriptWindowsSession
    let bars: [PlacedBar]
    let maxHeight: CGFloat
    let area: CGSize
    let enabled: Bool
    @State private var contentHeight: CGFloat = BarMetrics.minButton

    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(bars, id: \.bar.id) { bar in
                    BarGridView(
                        session: session, placed: bar, area: area,
                        room: CGSize(width: area.width, height: max(maxHeight, BarMetrics.minButton)), enabled: enabled)
                }
            }
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                contentHeight = $0
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: min(contentHeight, max(maxHeight, BarMetrics.minButton)))
        .background(Color(uiColor: .secondarySystemBackground))
    }
}

/// Bars one above the other in a strip at a side of the game area, as wide as they are up to maxWidth, scrolling when
/// they do not fit
struct BarStripView: View {
    let session: ScriptWindowsSession
    let bars: [PlacedBar]
    let maxWidth: CGFloat
    let area: CGSize
    let enabled: Bool
    @State private var contentWidth: CGFloat = BarMetrics.minButton

    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(bars, id: \.bar.id) { bar in
                    BarGridView(
                        session: session, placed: bar, area: area,
                        room: CGSize(width: max(maxWidth, BarMetrics.minButton), height: area.height), enabled: enabled)
                }
            }
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                contentWidth = $0
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .frame(width: min(contentWidth, maxWidth))
        .background(Color(uiColor: .secondarySystemBackground))
    }
}

/// A bar's buttons in its grid, each column as wide as its widest button, drawn on what the bar's own style sheet
/// draws. VoiceOver reads it as one group named by the bar.
struct BarGridView: View {
    let session: ScriptWindowsSession
    let placed: PlacedBar
    let area: CGSize
    /// What the bar has of the area: a side strip's width or a row's height, up to which its border is shrunk
    let room: CGSize
    let enabled: Bool
    @State private var images = EngineImages()

    var body: some View {
        let barStyle = MudletCore.ButtonStyle.bar(placed.bar.styleSheet)
        let border = MudletCore.ButtonStyle.barBorder(
            barStyle, width: Float(room.width - BarMetrics.minButton),
            height: Float(room.height - BarMetrics.minButton))
        // Each button has what the bar's border leaves of its room, so the border never takes the room from a column
        // of buttons; a bar of several columns in a side strip, or rows in a row, scrolls within it
        let inner = CGSize(
            width: max(room.width - 2 * CGFloat(border), BarMetrics.minButton),
            height: max(room.height - 2 * CGFloat(border), BarMetrics.minButton))
        let sheetImages = [barStyle.backgroundImage, barStyle.borderImage].compactMap { $0 }
        let cells = Dictionary(
            placed.cells.map { (GridPlace(row: $0.row, column: $0.column), $0) },
            uniquingKeysWith: { first, _ in first })
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(0..<placed.rows, id: \.self) { row in
                GridRow {
                    ForEach(0..<placed.columns, id: \.self) { column in
                        if let cell = cells[GridPlace(row: row, column: column)] {
                            BarButtonView(
                                session: session, button: cell.button, bar: placed.bar, barStyle: barStyle,
                                number: (placed.cells.firstIndex(of: cell) ?? 0) + 1, area: inner, enabled: enabled)
                        } else {
                            Color.clear.frame(width: BarMetrics.minButton, height: BarMetrics.minButton)
                        }
                    }
                }
            }
        }
        .modifier(BarFrame(style: barStyle, border: CGFloat(border), images: images))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(placed.bar.name.isEmpty ? Text(.barsBarUnnamed) : Text(.barsBar(placed.bar.name)))
        .task(id: EngineImages.Request(paths: [sheetImages], enabled: enabled, freed: session.timesFreed)) {
            images.load(sheetImages, from: session)
        }
    }

    private struct GridPlace: Hashable {
        var row: Int
        var column: Int
    }
}

/// What a bar draws of its own style sheet: its background, images and border around its buttons, the border in the
/// sheet's text colour, else the app's, where the sheet names none, as wide as ButtonStyle.barBorder leaves it
struct BarFrame: ViewModifier {
    let style: MudletCore.LabelStyle
    let border: CGFloat
    let images: EngineImages

    func body(content: Content) -> some View {
        if style == MudletCore.LabelStyle() {
            content
        } else {
            let radius = CGFloat(style.borderRadius)
            content
                .padding(border)
                .background {
                    StyleFrame(
                        fill: style.background, border: border,
                        borderColour: Color(argb: style.borderColor ?? style.color) ?? .primary,
                        radius: radius, backgroundImage: style.backgroundImage.flatMap { images[$0] },
                        borderImage: style.borderImage.flatMap { images[$0] })
                }
                .clipShape(RoundedRectangle(cornerRadius: radius))
        }
    }
}

/// A button of a bar: its icon and name, or "Button n of <bar>" for VoiceOver with only an icon, "Button n" in a bar
/// with no name. A push-down one is a toggle, on with a checkmark while down; a folder opens a menu of its entries.
/// Drawn with its own style sheet over its bar's, on the bar drawn as barStyle, with the app's own look where they set
/// none, and no bigger than area: its margin, border and padding shrink to leave its content a button's least size,
/// and a longer name is cut, shown whole by the large content viewer at the largest text sizes.
struct BarButtonView: View {
    let session: ScriptWindowsSession
    let button: BarButton
    let bar: ButtonBar
    let barStyle: MudletCore.LabelStyle
    /// Its place among its bar's buttons, from 1
    let number: Int
    let area: CGSize
    let enabled: Bool
    @State private var images = EngineImages()
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let unnamed =
            bar.name.isEmpty ? Text(.barsEntryUnnamed(number)) : Text(.barsButtonUnnamed(number, bar.name))
        Group {
            if button.menu {
                Menu {
                    FolderEntries(
                        folder: button, folderName: button.name.isEmpty ? nil : button.name, images: images
                    ) { [session, button] picked in
                        // As the GUI: the entry picked runs, then the folder's own script, once its menu has closed
                        session.pressButton(picked.id)
                        session.pressButton(button.id)
                    }
                } label: {
                    BarButtonLabel(button: button, images: images)
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .accessibilityHint(Text(.barsFolderHint))
            } else {
                Button {
                    session.pressButton(button.id)
                } label: {
                    BarButtonLabel(button: button, images: images)
                }
                .accessibilityAddTraits(button.pushDown ? .isToggle : [])
                .modifier(ToggleValue(on: button.pushDown ? button.checked : nil))
            }
        }
        .buttonStyle(
            BarButtonStyle(button: button, barSheet: bar.styleSheet, barStyle: barStyle, area: area, images: images)
        )
        .disabled(!enabled)
        .modifier(UnnamedLabel(unnamed: button.name.isEmpty ? unnamed : nil))
        .accessibilityShowsLargeContentViewer()
        .task(
            id: EngineImages.Request(paths: [icons, sheetImages], enabled: enabled, freed: session.timesFreed)
        ) {
            images.load(icons, from: session, iconSide: BarMetrics.icon, scale: displayScale)
            images.load(sheetImages, from: session)
        }
    }

    // The icons of the button and of every entry of its menu
    private var icons: [String] {
        var paths = [button.icon]
        func add(_ folder: BarButton) {
            for entry in ButtonBarLayout.menuOf(folder) {
                paths.append(entry.icon)
                if entry.menu { add(entry) }
            }
        }
        if button.menu { add(button) }
        return paths.filter { !$0.isEmpty }
    }

    // The images its sheets draw, in every state
    private var sheetImages: [String] {
        var paths: [String] = []
        for checked in [false, true] {
            for pressed in [false, true] {
                let style = MudletCore.ButtonStyle.of(
                    bar.styleSheet, button.styleSheet,
                    ButtonState(checked: checked, pressed: pressed, enabled: enabled)
                ).style
                paths += [style.backgroundImage, style.borderImage].compactMap { $0 }
            }
        }
        var seen = Set<String>()
        return paths.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

/// VoiceOver's value of a push-down button, on while it is down; nil for any other button
private struct ToggleValue: ViewModifier {
    let on: Bool?

    func body(content: Content) -> some View {
        if let on {
            content.accessibilityValue(on ? Text(.barsButtonOn) : Text(.barsButtonOff))
        } else {
            content
        }
    }
}

/// VoiceOver's name of a button with no name of its own
private struct UnnamedLabel: ViewModifier {
    let unnamed: Text?

    func body(content: Content) -> some View {
        if let unnamed {
            content.accessibilityLabel(unnamed)
        } else {
            content
        }
    }
}

/// What a bar's button shows: a checkmark while a push-down one is down, its icon, its name, and a folder's arrow
private struct BarButtonLabel: View {
    let button: BarButton
    let images: EngineImages

    var body: some View {
        HStack(spacing: 8) {
            if button.pushDown && button.checked {
                Image(systemName: "checkmark").accessibilityHidden(true)
            }
            if !button.icon.isEmpty {
                EngineIcon(image: images.icon(button.icon))
            }
            if !button.name.isEmpty {
                Text(verbatim: button.name).lineLimit(1).truncationMode(.tail)
            }
            if button.menu {
                Image(systemName: "chevron.down").imageScale(.small).accessibilityHidden(true)
            }
        }
    }
}

/// An icon of the engine's at an icon's size, or room for it until it comes; decorative
struct EngineIcon: View {
    let image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Color.clear
            }
        }
        .frame(width: BarMetrics.icon, height: BarMetrics.icon)
        .accessibilityHidden(true)
    }
}

/// A bar's button drawn as its style sheets ask in the state it is in, pressed included
private struct BarButtonStyle: SwiftUI.ButtonStyle {
    let button: BarButton
    let barSheet: String
    let barStyle: MudletCore.LabelStyle
    let area: CGSize
    let images: EngineImages

    func makeBody(configuration: Configuration) -> some View {
        BarButtonBody(
            configuration: configuration, button: button, barSheet: barSheet, barStyle: barStyle, area: area,
            images: images)
    }
}

private struct BarButtonBody: View {
    let configuration: SwiftUI.ButtonStyleConfiguration
    let button: BarButton
    let barSheet: String
    let barStyle: MudletCore.LabelStyle
    let area: CGSize
    let images: EngineImages
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let down = button.pushDown && button.checked
        let look = MudletCore.ButtonStyle.of(
            barSheet, button.styleSheet,
            ButtonState(checked: down, pressed: configuration.isPressed, enabled: isEnabled))
        let style = look.style
        let traits = UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light)
        // Where the sheets draw a frame of their own, the bar shows through what they do not fill, as on the desktop
        let appColour: UIColor = !look.appFill ? .secondarySystemBackground : down ? .systemBlue : .systemGray5
        let appText: UIColor = look.appFill && down ? .white : .label
        let appArgb = appColour.argb(traits)
        let fill: LabelFill? = style.background ?? (look.appFill ? LabelFill.solid(appArgb) : nil)
        let content = look.text(bar: barStyle, appColour: appArgb, appText: appText.argb(traits))
        let room = look.room(
            width: Float(area.width - BarMetrics.minButton), height: Float(area.height - BarMetrics.minButton),
            padding: BarMetrics.padding, margin: BarMetrics.margin)
        let styled = !look.appFill || style.backgroundImage != nil
        let radius: CGFloat = styled ? CGFloat(style.borderRadius) : 8
        BoundedLayout(width: area.width, height: area.height) {
            label(look: look, room: room, fill: fill, content: content, radius: radius)
        }
    }

    private func label(
        look: MudletCore.ButtonStyle, room: ButtonRoom, fill: LabelFill?, content: Int, radius: CGFloat
    ) -> some View {
        let style = look.style
        let border = CGFloat(room.border)
        let inner = room.padding
        let margin = room.margin
        return configuration.label
            .font(font(style))
            .foregroundStyle(Color(argb: content) ?? .primary)
            .padding(
                EdgeInsets(
                    top: CGFloat(inner.top) + border, leading: CGFloat(inner.left) + border,
                    bottom: CGFloat(inner.bottom) + border, trailing: CGFloat(inner.right) + border)
            )
            .frame(minWidth: BarMetrics.minButton, maxWidth: .infinity, minHeight: BarMetrics.minButton)
            .background {
                StyleFrame(
                    fill: fill, border: border,
                    borderColour: Color(argb: style.borderColor ?? content) ?? .primary,
                    radius: radius, backgroundImage: style.backgroundImage.flatMap { images[$0] },
                    borderImage: style.borderImage.flatMap { images[$0] })
            }
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.5)
            .padding(
                EdgeInsets(
                    top: CGFloat(margin.top), leading: CGFloat(margin.left), bottom: CGFloat(margin.bottom),
                    trailing: CGFloat(margin.right))
            )
    }

    // The sheet's font, its size in its pixels taken as points at the default text size and following the player's,
    // as the app's own text does
    private func font(_ style: MudletCore.LabelStyle) -> Font {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        let base = UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits).pointSize
        let size = style.fontSizePx.map {
            UIFontMetrics(forTextStyle: .body).scaledValue(for: CGFloat($0), compatibleWith: traits)
        }
        var font: Font =
            if let family = style.fontFamily {
                .custom(family, fixedSize: size ?? base)
            } else {
                .system(size: size ?? base)
            }
        if let weight = style.fontWeight { font = font.weight(Self.weight(weight)) }
        if style.italic == true { font = font.italic() }
        return font
    }

    // CSS's weights, 1 to 1000, to the nearest of the system's nine
    private static func weight(_ css: Int) -> Font.Weight {
        let weights: [Font.Weight] = [.ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black]
        return weights[min(max((css + 50) / 100, 1), 9) - 1]
    }
}

/// Its content no bigger than width by height: offered that at most, where SwiftUI offers it more or, as a scroll view
/// does, leaves its size to it, so that a long name is cut rather than drawn past the game area
private struct BoundedLayout: Layout {
    let width: CGFloat
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let size = view.sizeThatFits(bounded(proposal, view))
        return CGSize(width: min(size.width, width), height: min(size.height, height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }

    // Where SwiftUI leaves a length to the view, its ideal one, as long as that fits
    private func bounded(_ proposal: ProposedViewSize, _ view: LayoutSubview) -> ProposedViewSize {
        let ideal = proposal.width == nil || proposal.height == nil ? view.sizeThatFits(.unspecified) : .zero
        return ProposedViewSize(
            width: min(proposal.width ?? ideal.width, width), height: min(proposal.height ?? ideal.height, height))
    }
}

/// What a style sheet draws behind a button or a bar: its fill, a colour or a gradient, its background image tiled
/// from the top left as Qt draws one, its border image stretched over the whole, and its border
struct StyleFrame: View {
    let fill: LabelFill?
    let border: CGFloat
    let borderColour: Color
    let radius: CGFloat
    let backgroundImage: UIImage?
    let borderImage: UIImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        ZStack(alignment: .topLeading) {
            switch fill {
            case .solid(let argb):
                shape.fill(Color(argb: argb) ?? .clear)
            case .gradient(let gradient):
                shape.fill(
                    LinearGradient(
                        stops: gradient.stops.map {
                            Gradient.Stop(color: Color(argb: $0.argb) ?? .clear, location: CGFloat($0.position))
                        },
                        startPoint: UnitPoint(x: CGFloat(gradient.x1), y: CGFloat(gradient.y1)),
                        endPoint: UnitPoint(x: CGFloat(gradient.x2), y: CGFloat(gradient.y2))))
            case nil:
                Color.clear
            }
            if let backgroundImage {
                Image(uiImage: backgroundImage).resizable(resizingMode: .tile)
            }
            if let borderImage {
                Image(uiImage: borderImage).resizable()
            }
            if border > 0 {
                shape.inset(by: border / 2).stroke(borderColour, lineWidth: border)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The entries of a folder's menu, a folder among them its own submenu. A push-down entry is a toggle, checked while
/// down. picked gets the entry picked; an entry with no name is "Button n of <folder>" to VoiceOver.
struct FolderEntries: View {
    let folder: BarButton
    /// The folder's name, or nil for one with none
    let folderName: String?
    let images: EngineImages
    let picked: @MainActor @Sendable (BarButton) -> Void

    var body: some View {
        ForEach(Array(ButtonBarLayout.menuOf(folder).enumerated()), id: \.offset) { index, entry in
            let title = entryTitle(entry, number: index + 1)
            if entry.menu {
                Menu {
                    FolderEntries(
                        folder: entry, folderName: entry.name.isEmpty ? nil : entry.name, images: images,
                        picked: picked)
                } label: {
                    EntryLabel(title: title, icon: images.icon(entry.icon))
                }
            } else if entry.pushDown {
                Toggle(isOn: Binding(get: { entry.checked }, set: { [picked] _ in picked(entry) })) {
                    EntryLabel(title: title, icon: images.icon(entry.icon))
                }
            } else {
                Button {
                    picked(entry)
                } label: {
                    EntryLabel(title: title, icon: images.icon(entry.icon))
                }
            }
        }
    }

    private func entryTitle(_ entry: BarButton, number: Int) -> Text {
        if !entry.name.isEmpty { return Text(verbatim: entry.name) }
        if let folderName { return Text(.barsButtonUnnamed(number, folderName)) }
        return Text(.barsEntryUnnamed(number))
    }
}

/// A menu entry's title and the engine's icon for it
struct EntryLabel: View {
    let title: Text
    let icon: UIImage?

    var body: some View {
        if let icon {
            Label {
                title
            } icon: {
                Image(uiImage: icon)
            }
        } else {
            title
        }
    }
}

/// The engine's images a view draws, by path: icons, and style sheets' images at their own size. Taken from the
/// session outside a view's body, as the session keeps what it gives, which a body would then be redrawn for.
struct EngineImages {
    private var images: [String: UIImage] = [:]
    private var icons: [String: UIImage] = [:]

    /// The id of the task a view loads its images in: their paths, whether there is an engine to ask, and how often it
    /// was free again (`ScriptWindowsSession.timesFreed`), so that an image that did not come while it could not be
    /// asked is asked for again once it can
    struct Request: Hashable {
        let paths: [[String]]
        let enabled: Bool
        let freed: Int
    }

    /// A style sheet's image at its own size
    subscript(path: String) -> UIImage? { images[path] }

    func icon(_ path: String) -> UIImage? { icons[path] }

    /// Loads paths' images not yet held: icons iconSide points square, made at the screen's scale, so that one drawn at
    /// its own size, as a menu draws an entry's, is that size, or else images at their own size
    @MainActor
    mutating func load(
        _ paths: [String], from session: ScriptWindowsSession, iconSide: CGFloat? = nil, scale: CGFloat = 1
    ) {
        let pixels = iconSide.map { Int(($0 * scale).rounded()) }
        let size = pixels.map { Size(width: $0, height: $0) } ?? .zero
        for path in paths where !path.isEmpty && (iconSide == nil ? images[path] : icons[path]) == nil {
            guard let png = session.image(path, size: size)?.png,
                let image = UIImage(data: png, scale: iconSide == nil ? 1 : scale)
            else { continue }
            if iconSide == nil { images[path] = image } else { icons[path] = image }
        }
    }
}

extension UIColor {
    /// This colour as the app draws it under traits, 0xAARRGGBB, made opaque
    func argb(_ traits: UITraitCollection) -> Int {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func byte(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return 0xFF00_0000 | byte(red) << 16 | byte(green) << 8 | byte(blue)
    }
}
