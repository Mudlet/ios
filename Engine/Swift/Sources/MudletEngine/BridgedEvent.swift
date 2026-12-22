internal import CxxStdlib
import Foundation
import MudletCore
internal import MudletBridge

/// One mudlet_bridge::Event, copied into Swift values on the engine's thread, for the main actor to act on
struct BridgedEvent: Sendable {
    enum Kind: Sendable {
        case profileOpened, profileState, profilePasswordGiven, profileClosed, profilesChanged, engineStatus
        /// A script waits for the app to answer its host requests, through mudlet_bridge::serveHost()
        case hostRequest
        /// A script waits for the player to choose a file, which mudlet_bridge::answerFilePick() answers
        case filePick
        /// A filePick waits no longer, unanswered
        case filePickEnded
        /// An openProfileLater(), loadMapFile() or saveMapFile() is over: number its id, text the refusal or empty
        case answered
        case frontend(FrontendCall)
    }

    /// The IFrontend calls the bridge carries
    enum FrontendCall: Sendable {
        case line, lineUpdated, tail, cleared, status, hiddenInput, commandLine, notify, announce, attention
        case moveTypedLine, history, linksChanged, buttonBars, commands, keyBindings, windows, windowText, mainArea
        case windowCommandLine, packagesChanged, packageInstalled, errorConsoleEntry, errorConsoleCleared
        case scriptsStopped
        case map, appMap, mapDownload, mapFile
        case sounds, secureOffer, certificateRefused, replayRecording, replay

        @MainActor
        func make(on frontend: any IFrontend, _ event: BridgedEvent) {
            switch self {
            case .line:
                frontend.line(event.text, runs: event.runs, isPrompt: event.flag, time: event.time, lineId: event.lineId)
            case .lineUpdated:
                frontend.lineUpdated(event.lineId, text: event.text, runs: event.runs, isPrompt: event.flag,
                                     deleted: event.flag2)
            case .tail:
                frontend.tail(event.text, runs: event.runs, isPrompt: event.flag, time: event.time)
            case .cleared:
                frontend.cleared()
            case .status:
                frontend.status(event.key, value: event.text)
            case .hiddenInput:
                frontend.hiddenInput(event.flag)
            case .commandLine:
                frontend.commandLine(event.text)
            case .notify:
                frontend.notify(title: event.key, text: event.text, expireMs: Int(event.number))
            case .announce:
                frontend.announce(event.text, assertive: event.flag)
            case .attention:
                frontend.attention(Int(event.number))
            case .moveTypedLine:
                frontend.moveTypedLine()
            case .history:
                frontend.history(event.texts)
            case .linksChanged:
                frontend.linksChanged(event.ids)
            case .buttonBars:
                frontend.buttonBars(event.bars)
            case .commands:
                frontend.commands(event.commands)
            case .keyBindings:
                frontend.keyBindings(event.bindings)
            case .windows:
                frontend.windows(event.windows, labels: event.labels, textBoxes: event.textBoxes)
            case .windowText:
                frontend.windowText(event.key, text: event.windowText)
            case .mainArea:
                frontend.mainArea(event.mainArea)
            case .windowCommandLine:
                frontend.windowCommandLine(event.key, text: event.text)
            case .packagesChanged:
                frontend.packagesChanged()
            case .packageInstalled:
                frontend.packageInstalled(event.key, result: event.installResult, error: event.text)
            case .errorConsoleEntry:
                frontend.errorConsoleEntry(event.errorEntry)
            case .errorConsoleCleared:
                frontend.errorConsoleCleared()
            case .scriptsStopped:
                frontend.scriptsStopped(event.flag)
            case .map:
                frontend.map(event.mapFrame)
            case .appMap:
                frontend.appMap(event.mapFrame)
            case .mapDownload:
                frontend.mapDownload(event.mapDownload)
            case .mapFile:
                frontend.mapFile(event.mapFile)
            case .sounds:
                frontend.sounds(event.sounds)
            case .secureOffer:
                frontend.secureOffer(event.flag)
            case .certificateRefused:
                frontend.certificateRefused(event.certificate)
            case .replayRecording:
                frontend.replayRecording(event.flag, file: event.text)
            case .replay:
                frontend.replay(event.replay)
            }
        }
    }

    var kind: Kind
    var profile: String
    var key: String
    var text: String
    var texts: [String]
    var runs: [ColorRun]
    var ids: [Int]
    var bars: [ButtonBar]
    var commands: [AddonCommandInfo]
    var bindings: [KeyBinding]
    var windows: [ScriptWindowInfo]
    var labels: [LabelInfo]
    var textBoxes: [TextBoxInfo]
    var windowText: WindowText
    var mainArea: MainArea
    var errorEntry: ErrorConsoleEntry
    var mapFrame: MapFrame?
    var mapDownload: MapDownload
    var mapFile: MapFile
    var sounds: Sounds
    var certificate: RefusedCertificate?
    var replay: Replay
    var time: Int64
    var lineId: Int64
    var number: Int64
    var state: ProfileState
    var installResult: PackageInstallResult
    var flag: Bool
    var flag2: Bool

    init(_ event: mudlet_bridge.Event) {
        switch event.kind {
        case .profileOpened: kind = .profileOpened
        case .profileState: kind = .profileState
        case .profilePasswordGiven: kind = .profilePasswordGiven
        case .profileClosed: kind = .profileClosed
        case .profilesChanged: kind = .profilesChanged
        case .engineStatus: kind = .engineStatus
        case .line: kind = .frontend(.line)
        case .lineUpdated: kind = .frontend(.lineUpdated)
        case .tail: kind = .frontend(.tail)
        case .cleared: kind = .frontend(.cleared)
        case .status: kind = .frontend(.status)
        case .hiddenInput: kind = .frontend(.hiddenInput)
        case .commandLine: kind = .frontend(.commandLine)
        case .notify: kind = .frontend(.notify)
        case .announce: kind = .frontend(.announce)
        case .attention: kind = .frontend(.attention)
        case .moveTypedLine: kind = .frontend(.moveTypedLine)
        case .history: kind = .frontend(.history)
        case .linksChanged: kind = .frontend(.linksChanged)
        case .buttonBars: kind = .frontend(.buttonBars)
        case .commands: kind = .frontend(.commands)
        case .keyBindings: kind = .frontend(.keyBindings)
        case .windows: kind = .frontend(.windows)
        case .windowText: kind = .frontend(.windowText)
        case .mainArea: kind = .frontend(.mainArea)
        case .windowCommandLine: kind = .frontend(.windowCommandLine)
        case .packagesChanged: kind = .frontend(.packagesChanged)
        case .packageInstalled: kind = .frontend(.packageInstalled)
        case .errorConsoleEntry: kind = .frontend(.errorConsoleEntry)
        case .errorConsoleCleared: kind = .frontend(.errorConsoleCleared)
        case .scriptsStopped: kind = .frontend(.scriptsStopped)
        case .map: kind = .frontend(.map)
        case .appMap: kind = .frontend(.appMap)
        case .mapDownload: kind = .frontend(.mapDownload)
        case .mapFile: kind = .frontend(.mapFile)
        case .sounds: kind = .frontend(.sounds)
        case .secureOffer: kind = .frontend(.secureOffer)
        case .certificateRefused: kind = .frontend(.certificateRefused)
        case .replayRecording: kind = .frontend(.replayRecording)
        case .replay: kind = .frontend(.replay)
        case .hostRequest: kind = .hostRequest
        case .filePick: kind = .filePick
        case .filePickEnded: kind = .filePickEnded
        case .answered: kind = .answered
        default: kind = .frontend(.cleared)
        }
        profile = String(event.profile)
        key = String(event.key)
        text = String(event.text)
        texts = event.texts.map { String($0) }
        runs = event.runs.map(ColorRun.init)
        ids = event.ids.map { Int($0) }
        bars = event.bars.map { bar in
            ButtonBar(id: Int(bar.id), name: String(bar.name), styleSheet: String(bar.styleSheet), place: String(bar.place),
                      vertical: bar.vertical, columns: Int(bar.columns), fillerOffset: Int(bar.fillerOffset),
                      buttons: Self.buttonTree(Array(bar.buttons)))
        }
        commands = event.commands.map {
            AddonCommandInfo(id: Int($0.id), package: String($0.package), name: String($0.name), icon: String($0.icon),
                             tooltip: String($0.tooltip), menuPath: String($0.menuPath), shortcut: String($0.shortcut),
                             onMenu: $0.onMenu, onToolbar: $0.onToolbar, enabled: $0.enabled, checkable: $0.checkable,
                             checked: $0.checked, pinned: $0.pinned, pulse: $0.pulse)
        }
        bindings = event.bindings.map { KeyBinding(key: Int($0.key), modifiers: Int($0.modifiers)) }
        windows = event.windows.map(ScriptWindowInfo.init)
        labels = event.labels.map(LabelInfo.init)
        textBoxes = event.textBoxes.map {
            TextBoxInfo(name: String($0.name), text: String($0.text), readOnly: $0.readOnly,
                        placeholder: String($0.placeholder), styleSheet: String($0.styleSheet),
                        tabMovesFocus: $0.tabMovesFocus)
        }
        windowText = WindowText(event.windowText)
        let area = event.mainArea
        mainArea = MainArea(size: Size(area.size), grid: Size(area.grid), textRect: Rect(area.textRect),
                            borderColor: Int(area.borderColor), adaptive: area.adaptive,
                            looks: area.looks.map {
                                MainArea.Look(look: String($0.look), packages: $0.packages.map { String($0) },
                                              mobile: $0.mobile)
                            })
        errorEntry = ErrorConsoleEntry(event.errorEntry)
        let isMap = event.kind == .map || event.kind == .appMap
        mapFrame = isMap && event.flag ? MapFrame(event.mapFrame) : nil
        mapDownload = MapDownload(event.mapDownload)
        mapFile = MapFile(event.mapFile)
        sounds = Sounds(played: event.sounds.played, scriptsMuted: event.sounds.scriptsMuted,
                        gameMuted: event.sounds.gameMuted)
        let refused = event.certificate
        certificate = event.kind == .certificateRefused && event.flag
            ? RefusedCertificate(
                issuedTo: String(refused.issuedTo), issuer: String(refused.issuer),
                expires: refused.hasExpires ? Date(timeIntervalSince1970: Double(refused.expires) / 1000) : nil,
                serial: String(refused.serial), expired: refused.expired, selfSigned: refused.selfSigned,
                others: refused.others, errors: refused.errors.map { String($0) })
            : nil
        replay = Replay(playing: event.replay.playing, paused: event.replay.paused, speed: Int(event.replay.speed))
        time = event.time
        lineId = event.lineId
        number = event.number
        // IEngineHost::ProfileState's order
        state = switch event.state {
        case 1: .loaded
        case 2: .closing
        case 3: .restoring
        default: .starting
        }
        // PackageInstallResult's order
        installResult = switch event.state {
        case 1: .installedWithErrors
        case 2: .alreadyInstalled
        case 3: .failed
        default: .installed
        }
        flag = event.flag
        flag2 = event.flag2
    }

    /// The bridge's flattened buttons as their tree again: each menu's children follow it, with its index as parent
    private static func buttonTree(_ flat: [mudlet_bridge.BarButton]) -> [BarButton] {
        func children(of parent: Int32) -> [BarButton] {
            flat.indices.filter { flat[$0].parent == parent }.map { index in
                let button = flat[index]
                return BarButton(id: Int(button.id), name: String(button.name), icon: String(button.icon),
                                 styleSheet: String(button.styleSheet), pushDown: button.pushDown,
                                 checked: button.checked, menu: button.menu, children: children(of: Int32(index)))
            }
        }
        return children(of: -1)
    }
}

extension Size {
    init(_ size: mudlet_bridge.Size) {
        self.init(width: Int(size.width), height: Int(size.height))
    }
}

extension Rect {
    init(_ rect: mudlet_bridge.Rect) {
        self.init(x: Int(rect.x), y: Int(rect.y), width: Int(rect.width), height: Int(rect.height))
    }
}

extension ColorRun {
    init(_ run: mudlet_bridge.ColorRun) {
        self.init(start: Int(run.start), length: Int(run.length), fg: Int(run.fg), bg: Int(run.bg),
                  attributes: TextAttributes(rawValue: Int(run.attributes)), link: Int(run.link))
    }
}

extension WindowText {
    init(_ text: mudlet_bridge.WindowText) {
        self.init(lineCount: Int(text.lineCount), first: Int(text.first), rows: text.rows.map {
            Row(text: String($0.text), runs: $0.runs.map(ColorRun.init), prompt: $0.prompt, wrapped: $0.wrapped)
        })
    }
}

extension ScriptWindowInfo {
    init(_ window: mudlet_bridge.ScriptWindow) {
        let dock = window.dock
        let console = window.console
        let tabs = window.frameTabs
        self.init(
            name: String(window.name), kind: String(window.kind), parent: String(window.parent),
            parentKind: String(window.parentKind), geometry: Rect(window.geometry), visible: window.visible,
            shown: window.shown, stackOrder: Int(window.stackOrder), background: Int(window.background),
            backgroundAlpha: Int(window.backgroundAlpha), fontFamily: String(window.fontFamily),
            fontSize: window.fontSize, inDock: window.inDock,
            dock: window.hasDock
                ? Dock(autoDock: dock.autoDock, area: String(dock.area), floating: dock.floating, title: String(dock.title))
                : nil,
            console: window.hasConsole
                ? Console(scrolledBackTo: console.hasScrolledBackTo ? Int(console.scrolledBackTo) : nil,
                          columns: Int(console.columns), rows: Int(console.rows), scrollBar: console.scrollBar,
                          timeStamps: console.timeStamps)
                : nil,
            frameTabs: window.hasFrameTabs
                ? FrameTabs(pages: tabs.pages.map { String($0) }, titles: tabs.titles.map { String($0) },
                            current: Int(tabs.current))
                : nil,
            styleSheet: String(window.styleSheet), packages: window.packages.map { String($0) }, mobile: window.mobile)
    }
}

extension LabelInfo {
    init(_ label: mudlet_bridge.Label) {
        let value = label.accessibleValue
        self.init(
            name: String(label.name), text: String(label.text), image: String(label.image), svg: label.svg,
            svgTint: Int(label.svgTint), svgTintAlpha: Int(label.svgTintAlpha), svgRotation: label.svgRotation,
            svgShearX: label.svgShearX, svgShearY: label.svgShearY, movie: String(label.movie),
            moviePaused: label.moviePaused, movieFrame: Int(label.movieFrame), movieSpeed: Int(label.movieSpeed),
            movieSize: Size(label.movieSize), toolTip: String(label.toolTip), clickThrough: label.clickThrough,
            accessibleName: String(label.accessibleName), accessibleButton: label.accessibleButton,
            liveRegion: String(label.liveRegion),
            accessibleValue: label.hasAccessibleValue
                ? AccessibleValue(value: value.value, min: value.min, max: value.max)
                : nil,
            styleSheet: String(label.styleSheet))
    }
}

extension Point {
    init(_ point: mudlet_bridge.Point) {
        self.init(x: point.x, y: point.y)
    }
}

extension MapFrame {
    init(_ frame: mudlet_bridge.MapFrame) {
        let view = frame.view
        self.init(
            png: Data(frame.png), size: Size(frame.size), viewOnly: frame.viewOnly,
            view: frame.hasView
                ? MapViewInfo(area: Int(view.area), areaName: String(view.areaName), level: Int(view.level),
                              zoom: view.zoom, minZoom: view.minZoom, maxZoom: view.maxZoom, following: view.following,
                              playerRoom: Int(view.playerRoom), roomSize: view.roomSize, moved: view.moved,
                              rooms: view.rooms.map {
                                  MapRoomPlace(id: Int($0.id), position: Point($0.position), name: String($0.name))
                              },
                              levels: view.levels.map { Int($0) })
                : nil,
            info: MapInfo(lines: frame.info.lines.map {
                MapInfoLine(text: String($0.text), bold: $0.bold, italic: $0.italic, color: String($0.color))
            }, background: String(frame.info.background), backgroundAlpha: Int(frame.info.backgroundAlpha)))
    }
}

extension MapDownload {
    init(_ download: mudlet_bridge.MapDownload) {
        // MapDownload::State's order
        let state: State = switch download.state {
        case 1: .downloading
        case 2: .loaded
        case 3: .failed
        case 4: .cancelled
        default: .none
        }
        self.init(offered: download.offered, host: String(download.host), state: state, label: String(download.label),
                  value: Int(download.value), maximum: Int(download.maximum), cancelable: download.cancelable,
                  error: String(download.error))
    }
}

extension MapFile {
    init(_ file: mudlet_bridge.MapFile) {
        // MapFile::State's order
        let state: State = switch file.state {
        case 1: .done
        case 2: .failed
        case 3: .cancelled
        default: .running
        }
        self.init(operation: file.operation == 1 ? .save : .load, state: state, label: String(file.label),
                  value: Int(file.value), maximum: Int(file.maximum), cancelable: file.cancelable,
                  error: String(file.error))
    }
}

extension RoomDetails {
    init(_ room: mudlet_bridge.RoomDetails) {
        self.init(id: Int(room.id), name: String(room.name), areaId: Int(room.areaId), area: String(room.area),
                  x: Int(room.x), y: Int(room.y), z: Int(room.z), steps: Int(room.steps),
                  exits: room.exits.map {
                      RoomExitInfo(direction: String($0.direction), to: Int($0.to), toName: String($0.toName),
                                   locked: $0.locked)
                  },
                  symbol: String(room.symbol), env: Int(room.env), color: String(room.color), weight: Int(room.weight),
                  locked: room.locked)
    }
}

extension RoomMatch {
    init(_ room: mudlet_bridge.RoomMatch) {
        // RoomMatch::Match's order
        let match: Match = switch room.match {
        case 0: .exact
        case 1: .prefix
        case 3: .id
        default: .contains
        }
        self.init(id: Int(room.id), name: String(room.name), areaId: Int(room.areaId), area: String(room.area),
                  match: match, steps: Int(room.steps))
    }
}

extension mudlet_bridge.Point {
    init(_ point: Point) {
        self.init()
        x = point.x
        y = point.y
    }
}

extension mudlet_bridge.PointerEvent {
    init(_ event: PointerEvent) {
        self.init()
        // PointerEvent::Type's order
        type = switch event.kind {
        case .press: 0
        case .release: 1
        case .doubleClick: 2
        case .move: 3
        case .enter: 4
        case .leave: 5
        case .wheel: 6
        }
        position = mudlet_bridge.Point(event.position)
        button = Int32(clamping: event.button)
        buttons = Int32(clamping: event.buttons)
        modifiers = Int32(clamping: event.modifiers)
        wheelY = Int32(clamping: event.wheelY)
    }
}

extension mudlet_bridge.RoomEdit {
    init(_ edit: RoomEdit) {
        self.init()
        if let name = edit.name {
            hasName = true
            self.name = std.string(name)
        }
        if let symbol = edit.symbol {
            hasSymbol = true
            self.symbol = std.string(symbol)
        }
        if let env = edit.env {
            hasEnv = true
            self.env = Int32(clamping: env)
        }
        if let weight = edit.weight {
            hasWeight = true
            self.weight = Int32(clamping: weight)
        }
        if let locked = edit.locked {
            hasLocked = true
            self.locked = locked
        }
        if let position = edit.position {
            hasPosition = true
            x = Int32(clamping: position.x)
            y = Int32(clamping: position.y)
            z = Int32(clamping: position.z)
        }
    }
}

extension mudlet_bridge.MainWindowDevice {
    init(_ device: MainWindowDevice) {
        self.init()
        coarsePointer = device.coarsePointer
        hover = device.hover
        devicePixelRatio = device.devicePixelRatio
        pixelScale = device.pixelScale
    }
}

extension mudlet_bridge.Size {
    init(_ size: Size) {
        self.init()
        width = Int32(clamping: size.width)
        height = Int32(clamping: size.height)
    }
}

extension mudlet_bridge.Rect {
    init(_ rect: Rect) {
        self.init()
        x = Int32(clamping: rect.x)
        y = Int32(clamping: rect.y)
        width = Int32(clamping: rect.width)
        height = Int32(clamping: rect.height)
    }
}
