import MudletCore
import SwiftUI

/// The script windows over and around the main console, where WindowLayout puts them (Android's ScriptWindowsArea):
/// each window drawn by its kind, docked user windows under a title row with a close button, MXP frames' tab headers
/// above the page in front, and the page the switcher opened in a pane over the console. A script's mapper window with
/// room beside it for its panel is drawn in its corner of area, the game area less the switcher's row, grown when
/// small, over the windows it grows among (WindowLayout.mapperCorner). The game screen gives it the layout for its area
/// and tells the session what Mudlet is to be told of it.
struct ScriptWindowsView: View {
    let session: ScriptWindowsSession
    let layout: WindowLayout
    let area: LayoutRect
    /// Closes the page open in the pane
    let closePage: () -> Void

    var body: some View {
        let mapperCorner = layout.mapperCorner(in: area)
        let windows = layout.drawn(mapperCorner: mapperCorner)
        let place = WindowPlace(
            windows: windows, controls: layout.dockHeaders.map(\.rect) + layout.frameTabs.map(\.rect), bounds: area)
        ZStack(alignment: .topLeading) {
            ForEach(windows, id: \.placed.window.key) { drawn in
                if let mapperCorner, drawn.placed.window.key == mapperCorner.key {
                    ScriptMapperWindow(window: drawn.placed.window, corner: mapperCorner.corner)
                } else {
                    DrawnWindowView(session: session, drawn: drawn, place: place)
                }
            }
            ForEach(layout.dockHeaders, id: \.window.key) { header in
                DockHeaderView(title: header.window.dock?.title ?? header.window.name) {
                    session.closeUserWindow(header.window.name)
                }
                .placed(header.rect)
            }
            ForEach(layout.frameTabs, id: \.frame.key) { strip in
                FrameTabsView(session: session, strip: strip).placed(strip.rect)
            }
            if let pane = layout.pane {
                PaneView(session: session, layout: layout, pane: pane, close: closePage)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlayPreferenceValue(LabelToolTip.self) { LabelToolTipView(shown: $0) }
        .task(id: session.toolTip) {
            guard session.toolTip != nil, (try? await Task.sleep(for: .seconds(4))) != nil else { return }
            session.showToolTip(nil)
        }
    }
}

extension View {
    /// This view at rect, in the game area's points from its top left
    func placed(_ rect: LayoutRect) -> some View {
        frame(width: max(rect.w, 0), height: max(rect.h, 0)).offset(x: rect.x, y: rect.y)
    }

    /// This view as placed: drawn whole at its full rect, and clipped to its rect, the part its parents show. Shaped,
    /// it takes touches over that part alone, as clipping leaves them to the whole; else where it draws, clipped or not
    func placed(_ placed: PlacedWindow, shaped: Bool = true) -> some View {
        self.placed(placed, touches: ShapedForTouches(shaped: shaped))
    }

    /// The same, taking touches as `touches` says, in the points of the part shown
    func placed(_ placed: PlacedWindow, touches: some ViewModifier) -> some View {
        frame(width: max(placed.full.w, 0), height: max(placed.full.h, 0))
            .offset(x: placed.full.x - placed.rect.x, y: placed.full.y - placed.rect.y)
            .frame(width: max(placed.rect.w, 0), height: max(placed.rect.h, 0), alignment: .topLeading)
            .clipped()
            .modifier(touches)
            .offset(x: placed.rect.x, y: placed.rect.y)
    }
}

private struct ShapedForTouches: ViewModifier {
    let shaped: Bool

    func body(content: Content) -> some View {
        if shaped { content.contentShape(.rect) } else { content }
    }
}

/// A window and, for a scroll box, the windows that scroll in it; page, one of the page open in the pane, outside any
/// scroll box, as Android's
struct DrawnWindowView: View {
    let session: ScriptWindowsSession
    let drawn: DrawnWindow
    let place: WindowPlace
    var page = false

    var body: some View {
        let placed = drawn.placed
        if let content = placed.content {
            let scrolls = content.w > placed.full.w + 0.5 || content.h > placed.full.h + 0.5
            let inside = WindowPlace(
                windows: drawn.scrolled, bounds: LayoutRect(0, 0, content.w, content.h), inBox: place.inBox || scrolls)
            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    ForEach(drawn.scrolled, id: \.placed.window.key) { inner in
                        DrawnWindowView(session: session, drawn: inner, place: inside)
                    }
                }
                .frame(width: content.w, height: content.h, alignment: .topLeading)
            }
            // Along an axis with nothing to scroll, a drag is a label's in it
            .scrollBounceBehavior(.basedOnSize, axes: [.horizontal, .vertical])
            // A box cut by its parent too: its windows are placed from its full rect's top left
            .placed(placed)
        } else if placed.window.kind == WindowKind.label {
            WindowContentView(session: session, window: placed.window, page: page)
                .placed(placed, touches: LabelTouches(session: session, placed: placed, place: place))
        } else {
            // A window cut by its parent shows the part of it inside. A mapper takes touches where its map and panel
            // draw, leaving the rest to what is under it
            let kind = placed.window.kind
            let shaped =
                WindowKind.consoles.contains(kind) || kind == WindowKind.textBox || kind == WindowKind.commandLine
            WindowContentView(session: session, window: placed.window, page: page).placed(placed, shaped: shaped)
        }
    }
}

/// What a window shows, by its kind; page, as a window of the page open in the pane
struct WindowContentView: View {
    let session: ScriptWindowsSession
    let window: ScriptWindowInfo
    var page = false

    var body: some View {
        switch window.kind {
        case WindowKind.miniConsole, WindowKind.userWindow, WindowKind.mxpFrame:
            ConsoleWindowView(session: session, window: window)
        case WindowKind.label:
            LabelWindowView(session: session, window: window)
        case WindowKind.textBox:
            TextBoxView(session: session, window: window)
        case WindowKind.commandLine:
            WindowCommandLineView(session: session, name: window.name)
        case WindowKind.mapper:
            ScriptMapperWindow(window: window, page: page)
        default:
            // A scroll box draws only what is in it
            Color.clear
        }
    }
}

/// A docked user window's title row, with its close button. The title is cut to one line, as the row's height is the
/// layout's, so at the largest text sizes a long press shows it whole. VoiceOver moves to the title each time
/// `focusOn` is a window not focused before, as the pane gives it, and not when a script renames the window
struct DockHeaderView: View {
    let title: String
    var focusOn: WindowKey?
    let close: () -> Void
    /// The window whose title has VoiceOver's focus: a value, not a flag, so each new window moves it, where setting a
    /// flag already true would not
    @AccessibilityFocusState private var focusedOn: WindowKey?

    var body: some View {
        HStack {
            Text(verbatim: title)
                .font(.subheadline.bold())
                .lineLimit(1)
                // Taller than the row, it would be over the window's first line
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityAddTraits(.isHeader)
                .accessibilityShowsLargeContentViewer()
                // A header given nothing to focus matches no window, so a focus of nil never lands on it
                .accessibilityFocused($focusedOn, equals: focusOn ?? WindowKey("", ""))
            Spacer()
            Button(action: close) {
                // As wide as a touch, but only as high as the layout's row: taller, it would take the taps of the
                // window under the header
                Image(systemName: "xmark")
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .frame(minWidth: 44, maxHeight: .infinity)
                    .contentShape(.rect)
                    .accessibilityLabel(Text(.windowsClose(title)))
            }
            .accessibilityShowsLargeContentViewer {
                Label {
                    Text(.windowsClose(title))
                } icon: {
                    Image(systemName: "xmark")
                }
            }
        }
        .padding(.horizontal, 8)
        .background(.bar)
        .task(id: focusOn) {
            guard focusOn != nil else { return }
            // Set as the view appears, the focus can come before VoiceOver has the title in its tree, and be lost
            guard (try? await Task.sleep(for: .milliseconds(150))) != nil else { return }
            focusedOn = focusOn
        }
    }
}

/// An MXP frame's tab header: a tap brings that page forward, which the engine's windows then show
struct FrameTabsView: View {
    let session: ScriptWindowsSession
    let strip: FrameTabStrip

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(Array(strip.tabs.pages.enumerated()), id: \.offset) { index, page in
                    let title = index < strip.tabs.titles.count ? strip.tabs.titles[index] : page
                    Button {
                        session.selectFrameTab(page)
                    } label: {
                        let selected = index == strip.tabs.current
                        // The tab in front is marked by more than its colour: bold, and a bar under it
                        Text(verbatim: title)
                            .fontWeight(selected ? .bold : .regular)
                            .padding(.horizontal, 12)
                            .frame(maxHeight: .infinity)
                            .background(selected ? Color.accentColor.opacity(0.25) : .clear)
                            .overlay(alignment: .bottom) {
                                if selected { Rectangle().fill(Color.accentColor).frame(height: 3) }
                            }
                    }
                    .accessibilityAddTraits(index == strip.tabs.current ? .isSelected : [])
                }
            }
        }
        .background(.bar)
    }
}

/// The page the window switcher opened, in a pane over the console, under a header with its name and a close button.
/// It is modal to VoiceOver, which moves to its title as it opens. Escape does not close it: a game's key binding on
/// Escape goes on reaching the engine, as on the desktop, where docked windows take no key
struct PaneView: View {
    let session: ScriptWindowsSession
    let layout: WindowLayout
    let pane: LayoutRect
    let close: () -> Void

    var body: some View {
        let page = layout.openPage
        let windows = DrawnWindow.of(layout.paneWindows)
        let place = WindowPlace(
            windows: windows,
            controls: [layout.paneHeader].compactMap { $0 } + layout.paneFrameTabs.map(\.rect), bounds: pane)
        let title = page.map { session.state.tabTitle(of: $0) ?? $0.dock?.title ?? $0.name } ?? ""
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.background).placed(pane)
            if let header = layout.paneHeader {
                DockHeaderView(title: title, focusOn: page?.key, close: close).placed(header)
            }
            ForEach(windows, id: \.placed.window.key) { drawn in
                DrawnWindowView(session: session, drawn: drawn, place: place, page: true)
            }
            ForEach(layout.paneFrameTabs, id: \.frame.key) { strip in
                FrameTabsView(session: session, strip: strip).placed(strip.rect)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}
