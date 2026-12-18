import MudletCore
import SwiftUI

/// The script windows over and around the main console, where WindowLayout puts them (Android's ScriptWindowsArea):
/// each window drawn by its kind, docked user windows under a title row with a close button, MXP frames' tab headers
/// above the page in front, and the page the switcher opened in a pane over the console. The game screen gives it the
/// layout for its area and tells the session what Mudlet is to be told of it.
struct ScriptWindowsView: View {
    let session: ScriptWindowsSession
    let layout: WindowLayout
    /// Closes the page open in the pane
    let closePage: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(DrawnWindow.of(layout.windows), id: \.placed.window.key) { drawn in
                DrawnWindowView(session: session, drawn: drawn)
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
    }
}

extension View {
    /// This view at rect, in the game area's points from its top left
    func placed(_ rect: LayoutRect) -> some View {
        frame(width: max(rect.w, 0), height: max(rect.h, 0)).offset(x: rect.x, y: rect.y)
    }
}

/// A window and, for a scroll box, the windows that scroll in it
struct DrawnWindowView: View {
    let session: ScriptWindowsSession
    let drawn: DrawnWindow

    var body: some View {
        let placed = drawn.placed
        if let content = placed.content {
            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    ForEach(drawn.scrolled, id: \.placed.window.key) { inner in
                        DrawnWindowView(session: session, drawn: inner)
                    }
                }
                .frame(width: content.w, height: content.h, alignment: .topLeading)
            }
            .placed(placed.rect)
        } else {
            WindowContentView(session: session, window: placed.window)
                // A window cut by its parent shows the part of it inside: drawn whole, clipped to what shows
                .frame(width: max(placed.full.w, 0), height: max(placed.full.h, 0))
                .offset(x: placed.full.x - placed.rect.x, y: placed.full.y - placed.rect.y)
                .frame(width: max(placed.rect.w, 0), height: max(placed.rect.h, 0), alignment: .topLeading)
                .clipped()
                .offset(x: placed.rect.x, y: placed.rect.y)
        }
    }
}

/// What a window shows, by its kind
struct WindowContentView: View {
    let session: ScriptWindowsSession
    let window: ScriptWindowInfo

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
        default:
            // A mapper is the map's to draw; a scroll box draws only what is in it
            Color.clear
        }
    }
}

/// A docked user window's title row, with its close button
struct DockHeaderView: View {
    let title: String
    let close: () -> Void

    var body: some View {
        HStack {
            Text(verbatim: title)
                .font(.subheadline.bold())
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: close) {
                Image(systemName: "xmark")
                    .accessibilityLabel(Text(.windowsClose(title)))
            }
        }
        .padding(.horizontal, 8)
        .background(.bar)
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
                        Text(verbatim: title)
                            .padding(.horizontal, 12)
                            .frame(maxHeight: .infinity)
                            .background(index == strip.tabs.current ? Color.accentColor.opacity(0.25) : .clear)
                    }
                    .accessibilityAddTraits(index == strip.tabs.current ? .isSelected : [])
                }
            }
        }
        .background(.bar)
    }
}

/// The page the window switcher opened, in a pane over the console, under a header with its name and a close button
struct PaneView: View {
    let session: ScriptWindowsSession
    let layout: WindowLayout
    let pane: LayoutRect
    let close: () -> Void

    var body: some View {
        let title =
            layout.paneWindows.first.map {
                session.state.tabTitle(of: $0.window) ?? $0.window.dock?.title ?? $0.window.name
            } ?? ""
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.background).placed(pane)
            DockHeaderView(title: title, close: close)
                .placed(
                    LayoutRect(pane.x, pane.y, pane.w, max((layout.paneWindows.first?.rect.y ?? pane.y) - pane.y, 0)))
            ForEach(DrawnWindow.of(layout.paneWindows), id: \.placed.window.key) { drawn in
                DrawnWindowView(session: session, drawn: drawn)
            }
            ForEach(layout.paneFrameTabs, id: \.frame.key) { strip in
                FrameTabsView(session: session, strip: strip).placed(strip.rect)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}
