import MudletCore
import OSLog
import SwiftUI
import UIKit

// At file scope: a generic type cannot hold a static stored property
private let boundKeysLog = Logger(subsystem: "org.mudlet.mudlet", category: "BoundKeys")

/// The game screen's `content`, under a view controller that sends a hardware key the profile binds to the binding
/// (`IEngine.pressKey`), as Android's game screen does, before the input line or the search bar types it or the input
/// line takes it for the history or Tab's completion. A key no binding takes types as before.
///
/// The game's caret key (`AppSetting.caretKey`) comes first, as desktop's beats a binding on it: it calls `onCaretKey`,
/// unless `caretReachable` is false, as while the map in front covers the text, which no focus then reaches.
/// While `caret` holds, the console's caret has the keys, and only a binding on a key that types still runs, as on the
/// desktop, where such a key goes to the command line: it then calls `onCaretTyped` too.
struct BoundKeys<Content: View>: View {
    let game: GameSession
    var caret = false
    var caretReachable = true
    var onCaretKey: () -> Void = {}
    var onCaretTyped: () -> Void = {}
    /// Command+E's, the script library's key (`GameShortcut.scripts`)
    var onScripts: () -> Void = {}
    @ViewBuilder var content: Content

    var body: some View {
        let caretKey = caretReachable ? game.settings.value(AppSetting.caretKey) : .none
        let commands = BoundKeyCommand.all(game.keyBindings).filter {
            !HardwareKeys.caretKeyMatches(caretKey, $0.binding)
                && (!caret || HardwareKeys.typesFromCaret($0.held, $0.text))
        }
        BoundKeysHost(
            commands: commands, caretKey: caretKey, onCaretKey: onCaretKey, onScripts: onScripts,
            content: AnyView(content)
        ) { command in
            // Typed, as a closure's `do` does not infer the error type its `try` throws
            do throws(EngineRefusal) {
                _ = try game.engine.pressKey(
                    command.binding.key, modifiers: command.binding.modifiers, text: command.text)
            } catch {
                boundKeysLog.notice("the engine refused a bound key: \(error.reason, privacy: .private)")
            }
            if caret { onCaretTyped() }
        }
    }
}

// SwiftUI's own key handling sees neither a key's HID usage nor all of its modifiers, and a focused text field types
// a key before the views around it see it. A key command is matched before the field gets the key, but only from a
// responder above the field, which a SwiftUI view is not: hence the content's own hosting controller under this one.
private struct BoundKeysHost: UIViewControllerRepresentable {
    let commands: [BoundKeyCommand]
    let caretKey: CaretKey
    let onCaretKey: () -> Void
    let onScripts: () -> Void
    let content: AnyView
    let onPress: (BoundKeyCommand) -> Void

    func makeUIViewController(context: Context) -> BoundKeysController {
        BoundKeysController(content: content)
    }

    func updateUIViewController(_ controller: BoundKeysController, context: Context) {
        controller.hosted.rootView = content
        controller.onPress = onPress
        controller.onCaretKey = onCaretKey
        controller.onScripts = onScripts
        controller.commands = commands
        controller.caretKey = caretKey
    }
}

private final class BoundKeysController: UIViewController {
    let hosted: UIHostingController<AnyView>
    var onPress: (BoundKeyCommand) -> Void = { _ in }
    var commands: [BoundKeyCommand] = [] {
        didSet {
            if commands != oldValue { keys = commands.map(Self.keyCommand) }
        }
    }
    private var keys: [UIKeyCommand] = []
    var onCaretKey: () -> Void = {}
    var caretKey = CaretKey.none {
        didSet {
            if caretKey != oldValue { caretKeys = Self.caretKeyCommands(caretKey) }
        }
    }
    private var caretKeys: [UIKeyCommand] = []
    var onScripts: () -> Void = {}

    // Command+E here as well as in the app's Game menu: a focused text field takes it for the system's Use Selection
    // for Find, before the menu's item sees it. No title, as the menu's item names it in the system's list of shortcuts
    private static let scriptsKey: UIKeyCommand = {
        let key = UIKeyCommand(action: #selector(pressScripts(_:)), input: "e", modifierFlags: .command)
        key.wantsPriorityOverSystemBehavior = true
        return key
    }()

    init(content: AnyView) {
        hosted = UIHostingController(rootView: content)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(hosted)
        guard let hostedView = hosted.view else { return }
        hostedView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hostedView)
        NSLayoutConstraint.activate([
            hostedView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hostedView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hostedView.topAnchor.constraint(equalTo: view.topAnchor),
            hostedView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        hosted.didMove(toParent: self)
    }

    // On an iPhone a key reaches neither these commands nor the app's menu while nothing is the first responder, as
    // when the game screen first shows with the input line unfocused: this takes the keys then, and gives them up to
    // the input line or the search bar as either is focused
    override var canBecomeFirstResponder: Bool { true }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        takeKeysIfNoOneHasThem()
    }

    func takeKeysIfNoOneHasThem() {
        guard view.window != nil, presentedViewController == nil, hosted.presentedViewController == nil,
            UIResponder.first == nil
        else { return }
        becomeFirstResponder()
    }

    // A sheet the content shows, such as the history, passes its keys up the responder chain to this, but has them to
    // itself, as Android's dialogs do
    override var keyCommands: [UIKeyCommand]? {
        // Command+E before a binding on it, as desktop's main window's keys beat a binding
        hosted.presentedViewController == nil && presentedViewController == nil
            ? [Self.scriptsKey] + caretKeys + keys : []
    }

    @objc private func pressScripts(_ sender: UIKeyCommand) {
        onScripts()
    }

    @objc private func pressCaret(_ sender: UIKeyCommand) {
        onCaretKey()
    }

    // Each way of pressing the key that `HardwareKeys.caretKeyMatches` takes for it, as a key command matches its flags
    // exactly: Tab with or without Option (Shift makes it Qt's Backtab; Command+Tab is iPadOS's app switcher),
    // Control+Tab likewise, F6 alone
    private static func caretKeyCommands(_ caretKey: CaretKey) -> [UIKeyCommand] {
        let ways: [(String, UIKeyModifierFlags)] =
            switch caretKey {
            case .none: []
            case .tab: [("\t", []), ("\t", .alternate)]
            case .ctrlTab: [("\t", .control), ("\t", [.control, .alternate])]
            case .f6: [(UIKeyCommand.f6, [])]
            }
        // One titled, as the system's list of shortcuts, while Command is held, shows each that has a title
        return ways.enumerated().map { at, way in
            let key = UIKeyCommand(
                title: at == 0 ? String(localized: .gameCaretKey) : "",
                action: #selector(BoundKeysController.pressCaret(_:)), input: way.0, modifierFlags: way.1)
            // Else the text field's Tab, or Tab's completion, beats it
            key.wantsPriorityOverSystemBehavior = true
            return key
        }
    }

    @objc private func pressBound(_ sender: UIKeyCommand) {
        guard let pair = sender.propertyList as? [Int], pair.count == 2,
            let command = commands.first(where: { $0.binding == KeyBinding(key: pair[0], modifiers: pair[1]) })
        else { return }
        onPress(command)
    }

    // No title, so the bindings stay out of the list of shortcuts the system shows while Command is held
    private static func keyCommand(_ command: BoundKeyCommand) -> UIKeyCommand {
        var flags: UIKeyModifierFlags = []
        if command.held.contains(.shift) { flags.insert(.shift) }
        if command.held.contains(.control) { flags.insert(.control) }
        if command.held.contains(.alt) { flags.insert(.alternate) }
        if command.held.contains(.command) { flags.insert(.command) }
        if command.keypad { flags.insert(.numericPad) }
        let key = UIKeyCommand(
            action: #selector(BoundKeysController.pressBound(_:)), input: input(command.input), modifierFlags: flags,
            propertyList: [command.binding.key, command.binding.modifiers])
        // Else the text field's own handling of an arrow, Tab or Return beats a binding on it
        key.wantsPriorityOverSystemBehavior = true
        return key
    }

    private static let functionKeys = [
        UIKeyCommand.f1, UIKeyCommand.f2, UIKeyCommand.f3, UIKeyCommand.f4, UIKeyCommand.f5, UIKeyCommand.f6,
        UIKeyCommand.f7, UIKeyCommand.f8, UIKeyCommand.f9, UIKeyCommand.f10, UIKeyCommand.f11, UIKeyCommand.f12,
    ]

    private static func input(_ input: BoundKeyCommand.Input) -> String {
        switch input {
        case .character(let typed): typed
        case .escape: UIKeyCommand.inputEscape
        case .upArrow: UIKeyCommand.inputUpArrow
        case .downArrow: UIKeyCommand.inputDownArrow
        case .leftArrow: UIKeyCommand.inputLeftArrow
        case .rightArrow: UIKeyCommand.inputRightArrow
        case .home: UIKeyCommand.inputHome
        case .end: UIKeyCommand.inputEnd
        case .pageUp: UIKeyCommand.inputPageUp
        case .pageDown: UIKeyCommand.inputPageDown
        case .deleteForward: UIKeyCommand.inputDelete
        case .function(let number): functionKeys[number - 1]
        }
    }
}

extension UIResponder {
    private static weak var found: UIResponder?

    /// The first responder, if any: UIKit tells it only to an action sent to no one, which goes to it first. With none,
    /// the action goes to the key window or the application, which are no one's focus
    static var first: UIResponder? {
        found = nil
        UIApplication.shared.sendAction(#selector(recordFirst), to: nil, from: nil, for: nil)
        guard let found, !(found is UIWindow), found is UIView || found is UIViewController else { return nil }
        return found
    }

    @objc private func recordFirst() {
        UIResponder.found = self
    }
}
