import GameController
import MudletCore
import SwiftUI

/// The game area (Android's ScriptWindowsArea): the profile's button bars round it (ButtonBarsView), and in what they
/// leave, `console` where WindowLayout places the main console, the script windows round and over it
/// (ScriptWindowsView), then `overConsole` at the console's place, over the windows, and along the bottom, while there
/// are pages, the window switcher, which opens one in a pane over the console. It tells the session the main window's
/// size and device, and where the user windows are, laid out as though every window were drawn. What is drawn over the
/// console or round it, in this view's points, goes to WindowsOverConsole, for the map in the console's corner to keep
/// clear of.
struct ScriptWindowsArea<Console: View, OverConsole: View>: View {
    let session: ScriptWindowsSession
    let console: Console
    let overConsole: OverConsole

    init(
        session: ScriptWindowsSession, @ViewBuilder console: () -> Console,
        @ViewBuilder overConsole: () -> OverConsole
    ) {
        self.session = session
        self.console = console()
        self.overConsole = overConsole()
    }

    var body: some View {
        GeometryReader { proxy in
            // The whole area's width, bars and all, so the windows are fitted when the bars are
            let fitted = WindowLayout.fitted(
                .auto, width: Double(proxy.size.width), adaptive: session.state.mainArea?.adaptive == true)
            ButtonBarsView(session: session, fitted: fitted) {
                WindowsArea(
                    session: session, fitted: fitted, whole: proxy.size, console: console, overConsole: overConsole
                )
                // A profile opened again has a session of its own, which is told the sizes and places afresh
                .id(ObjectIdentifier(session))
            }
        }
        .coordinateSpace(.named(WindowsMetrics.space))
        // Over a label too, whose own hover then comes as well. Not as it ends, which a button going down does too
        .onContinuousHover { phase in
            if case .active = phase { session.mouseMoved() }
        }
    }
}

enum WindowsMetrics {
    /// ScriptWindowsArea's coordinate space, which WindowsOverConsole's rectangles are in
    static let space = "scriptWindowsArea"
    /// A dock's title row, the pane's header and the least height of an MXP frame's tabs: a touch's height, as the
    /// header's close button is
    static let header: CGFloat = 44
    /// The window switcher's row at the default text size, which grows with the text up to maxSwitcherShare of the area
    static let switcher: CGFloat = 52
    static let maxSwitcherShare: CGFloat = 0.25
}

/// What the bars leave of the game area: the console, the windows and the switcher, as ScriptWindowsArea says
private struct WindowsArea<Console: View, OverConsole: View>: View {
    let session: ScriptWindowsSession
    let fitted: Bool
    /// The whole game area, bars and all
    let whole: CGSize
    let console: Console
    let overConsole: OverConsole

    @State private var selected: WindowKey?
    @State private var origin = CGPoint.zero
    /// The text's size where a pinch of it came to rest: Mudlet's main window and the script windows wait for that, as
    /// a script may lay out its interface anew at each size
    @State private var restingTextSize: Int?
    @Environment(AppEngine.self) private var appEngine: AppEngine?
    // A hundred, so the scale keeps its fraction
    @ScaledMetric(relativeTo: .body) private var dynamicTypePercent: CGFloat = 100
    @ScaledMetric(relativeTo: .body) private var switcherHeight = WindowsMetrics.switcher
    @Environment(\.displayScale) private var displayScale
    @Environment(\.startSizes) private var startSizes

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let switcher = min(switcherHeight, size.height * WindowsMetrics.maxSwitcherShare)
            // What the engine is told is laid out with every window drawn, so that scripts see the same whatever is
            // left out
            let asShown = laidOut(session.state, size, switcher: switcher)
            let drawn = session.drawn
            let layout = drawn == session.state ? asShown : laidOut(drawn, size, switcher: switcher)
            // For the next profile opened, which has no windows yet
            let startSize = laidOut(ScriptWindows(charWidth: session.state.charWidth), size, switcher: switcher)
                .mainWindowSize
            let device = asShown.device(
                density: Double(displayScale), pointer: PointerConnection.shared.connected)
            ZStack(alignment: .topLeading) {
                // The borders' colour fills the main window's area, showing where the console leaves room for them,
                // as the desktop paints its main frame
                if let border = drawn.mainArea?.borderColor, border >= ColorRun.rgbFlag {
                    Rectangle().fill(Color(rgb: border)).placed(layout.main).accessibilityHidden(true)
                }
                console
                    .placed(layout.console)
                    .accessibilityHidden(layout.consoleCovered)
                    // Read first, as on Android, the windows after it
                    .accessibilitySortPriority(1)
                ScriptWindowsView(
                    session: session, layout: layout,
                    area: layout.mapperArea(
                        width: Double(size.width), height: Double(size.height), switcher: Double(switcher)),
                    closePage: { selected = nil })
                overConsole.placed(layout.console)
                if !layout.pages.isEmpty {
                    WindowSwitcherView(session: session, pages: layout.pages, selected: selected) { page in
                        selected = selected == page ? nil : page
                    }
                    .placed(LayoutRect(0, Double(size.height - switcher), Double(size.width), Double(switcher)))
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
            .accessibilityElement(children: .contain)
            .preference(key: WindowsOverConsole.self, value: covering(layout, size: size, switcher: switcher))
            .preference(key: ScriptMapperDrawn.self, value: layout.mapperDrawn)
            .onChange(of: asShown.mainWindowSize, initial: true) { _, mainWindow in
                if let mainWindow { session.setMainWindowSize(mainWindow) }
            }
            .onChange(of: device, initial: true) { _, device in
                if let device { session.setMainWindowDevice(device) }
            }
            .task(id: textSize) {
                try? await Task.sleep(for: ConsoleView.screenSizeSettle)
                if !Task.isCancelled { restingTextSize = textSize }
            }
            .task(
                id: startSizes.map {
                    StartSizesMeasured(
                        value: StartMeasures(size: startSize, device: device), window: $0.window)
                }
            ) {
                // As the console's: a turn or the keyboard's going lays this out before the window has its new name, or
                // the area its room
                try? await Task.sleep(for: ConsoleView.screenSizeSettle)
                guard !Task.isCancelled, let startSizes else { return }
                if let size = startSize {
                    startSizes.keeper.keep(mainWindow: size, in: startSizes.window)
                }
                if let device { startSizes.keeper.keep(device: device, in: startSizes.window) }
            }
            .onChange(of: asShown.placements, initial: true) { _, placements in session.place(placements) }
            // A page the layout no longer offers can no longer be open, and one an MXP frame put another of its pages
            // in front of is that one
            .onChange(of: layout.selectedPage) { _, page in
                if selected != page { selected = page }
            }
        }
        .onGeometryChange(for: CGPoint.self) {
            $0.frame(in: .named(WindowsMetrics.space)).origin
        } action: {
            origin = $0
        }
    }

    private func laidOut(_ state: ScriptWindows, _ size: CGSize, switcher: CGFloat) -> WindowLayout {
        var area = WindowLayout.Area(
            w: Double(size.width), h: Double(size.height), fitted: fitted, appCharWidth: charWidth,
            headerHeight: Double(WindowsMetrics.header), selectedPage: selected)
        let full = WindowLayout.of(state, area)
        // Which windows are pages does not depend on the height, so the switcher's row can be taken from it
        if full.pages.isEmpty { return full }
        area.h = max(Double(size.height - switcher), 0)
        return WindowLayout.of(state, area)
    }

    /// The width of a character of the console's text, which `ConsoleView` draws in the same font and size, so that
    /// Mudlet's grid is the console's
    private var charWidth: Double {
        ConsoleMetrics.cell(
            appEngine?.fonts.current ?? .device,
            points: CGFloat(restingTextSize ?? textSize) * dynamicTypePercent / 100
        ).width
    }

    private var textSize: Int { appEngine?.settings[AppSetting.textSize] ?? AppSetting.textSize.defaultValue }

    /// What is drawn over the console or round it, in the whole area's points: the windows, docks' and frames' headers,
    /// the pane and the switcher, and the bars, borders and docks round the console
    private func covering(_ layout: WindowLayout, size: CGSize, switcher: CGFloat) -> [CGRect] {
        func shifted(_ rect: LayoutRect) -> CGRect {
            CGRect(x: origin.x + rect.x, y: origin.y + rect.y, width: rect.w, height: rect.h)
        }
        var rects = layout.windows.filter { $0.scrollBox == nil }.map { shifted($0.rect) }
        rects += layout.dockHeaders.map { shifted($0.rect) } + layout.frameTabs.map { shifted($0.rect) }
        if let pane = layout.pane { rects.append(shifted(pane)) }
        if !layout.pages.isEmpty {
            rects.append(shifted(LayoutRect(0, Double(size.height - switcher), Double(size.width), Double(switcher))))
        }
        let console = shifted(layout.console)
        let round = [
            CGRect(x: 0, y: 0, width: whole.width, height: console.minY),
            CGRect(x: 0, y: console.maxY, width: whole.width, height: whole.height - console.maxY),
            CGRect(x: 0, y: console.minY, width: console.minX, height: console.height),
            CGRect(x: console.maxX, y: console.minY, width: whole.width - console.maxX, height: console.height),
        ]
        return rects + round.filter { $0.width > 0 && $0.height > 0 }
    }
}

/// What is kept of the main window for the next game opened
private struct StartMeasures: Equatable {
    let size: MudletCore.Size?
    let device: MainWindowDevice?
}

/// What ScriptWindowsArea draws over the main console or round it, in its points, for the game screen's map in the
/// console's corner (GameMapLayers' windows)
struct WindowsOverConsole: PreferenceKey {
    static let defaultValue: [CGRect] = []

    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) {
        value += nextValue()
    }
}

/// Whether ScriptWindowsArea draws a script's mapper window, for the game screen's map to stay out of the console's
/// corner and from behind its text while it does, as on Android: never as well as one
struct ScriptMapperDrawn: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

/// The window switcher (Android's WindowSwitcher): a tab for each page, which opens it in the pane over the console,
/// and closes it again. The page open is selected, for VoiceOver too; a title cut to fit shows whole in the large
/// content viewer.
struct WindowSwitcherView: View {
    let session: ScriptWindowsSession
    let pages: [ScriptWindowInfo]
    let selected: WindowKey?
    let select: (WindowKey) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(pages, id: \.key) { page in
                    let open = page.key == selected
                    Button {
                        select(page.key)
                    } label: {
                        // Open is marked by more than its colour: bold, and filled
                        Text(verbatim: title(page))
                            .fontWeight(open ? .bold : .regular)
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(open ? Color.accentColor.opacity(0.25) : .clear, in: Capsule())
                            .overlay { Capsule().strokeBorder(open ? Color.accentColor : Color.secondary) }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(open ? .isSelected : [])
                    .accessibilityShowsLargeContentViewer()
                }
            }
            .padding(.horizontal, 8)
            .frame(maxHeight: .infinity)
        }
        .background(.bar)
    }

    // An MXP frame's page is called what its tab shows, a dock what its title says
    private func title(_ page: ScriptWindowInfo) -> String {
        if let tab = session.state.tabTitle(of: page) { return tab }
        if let title = page.dock?.title, !title.isEmpty { return title }
        return page.name
    }
}

/// Whether a mouse or trackpad is connected, which Mudlet is told with the main window's device (Android's
/// rememberMouseConnected)
@MainActor @Observable
final class PointerConnection {
    static let shared = PointerConnection()

    private(set) var connected: Bool
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    private init() {
        connected = !GCMouse.mice().isEmpty
        observers = [Notification.Name.GCMouseDidConnect, .GCMouseDidDisconnect].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.connected = !GCMouse.mice().isEmpty }
            }
        }
    }
}
