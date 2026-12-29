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
    @ViewBuilder var content: Content

    @State private var above = KeysAbove()

    var body: some View {
        let caretKey = caretReachable ? game.settings.value(AppSetting.caretKey) : .none
        let commands = BoundKeyCommand.all(game.keyBindings).filter {
            !HardwareKeys.caretKeyMatches(caretKey, $0.binding)
                && (!caret || HardwareKeys.typesFromCaret($0.held, $0.text))
        }
        BoundKeysHost(
            above: above, commands: commands, caretKey: caretKey, onCaretKey: onCaretKey,
            content: AnyView(content.environment(\.keysAbove, above))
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

extension EnvironmentValues {
    /// The keys the game screen takes before what is in it
    @Entry var keysAbove = KeysAbove.none
}

/// The keys `BoundKeys` takes. SwiftUI gives a key to the `onKeyPress` of what has the focus before UIKit matches the
/// key commands above it, and one handled there reaches no key command: an `onKeyPress` in the game screen has to leave
/// these alone.
@MainActor
final class KeysAbove {
    nonisolated static let none = KeysAbove()

    fileprivate weak var controller: BoundKeysController?

    nonisolated init() {}

    func take(_ press: KeyPress) -> Bool {
        guard let controller, !controller.covered else { return false }
        return Self.takes(
            press.key, typing: press.characters, modifiers: press.modifiers, commands: controller.commands,
            caretKey: controller.caretKey)
    }

    nonisolated static func takes(
        _ key: KeyEquivalent, typing typed: String, modifiers: EventModifiers, commands: [BoundKeyCommand],
        caretKey: CaretKey
    ) -> Bool {
        let held = HardwareKeys.Held(modifiers)
        if key == .tab, held.isDisjoint(with: [.shift, .command]),
            caretKey == (held.contains(.control) ? .ctrlTab : .tab)
        {
            return true
        }
        if let name = names[key] { return commands.contains { $0.input == name && $0.held == held } }
        // A command is named by what its key types with Shift, as "+", but a letter's by its lower case
        let character = (held.contains(.shift) ? typed : String(key.character)).lowercased()
        // The number pad's Enter types a character of its own
        let input = BoundKeyCommand.Input.character(character == "\u{3}" ? "\r" : character)
        let keypad = modifiers.contains(.numericPad)
        return commands.contains { $0.keypad == keypad && $0.input == input && $0.held == held }
    }

    // UIKit marks some of these as the number pad's wherever they are, and no binding on them is the number pad's
    private nonisolated static let names: [KeyEquivalent: BoundKeyCommand.Input] = [
        .escape: .escape, .upArrow: .upArrow, .downArrow: .downArrow, .leftArrow: .leftArrow, .rightArrow: .rightArrow,
        .home: .home, .end: .end, .pageUp: .pageUp, .pageDown: .pageDown, .deleteForward: .deleteForward,
    ]
}

// SwiftUI's own key handling sees neither a key's HID usage nor all of its modifiers, and a focused text field types
// a key before the views around it see it. A key command is matched before the field gets the key, but only from a
// responder above the field, which a SwiftUI view is not: hence the content's own hosting controller under this one.
private struct BoundKeysHost: UIViewControllerRepresentable {
    let above: KeysAbove
    let commands: [BoundKeyCommand]
    let caretKey: CaretKey
    let onCaretKey: () -> Void
    let content: AnyView
    let onPress: (BoundKeyCommand) -> Void

    func makeUIViewController(context: Context) -> BoundKeysController {
        let controller = BoundKeysController(content: content)
        above.controller = controller
        return controller
    }

    func updateUIViewController(_ controller: BoundKeysController, context: Context) {
        controller.hosted.rootView = content
        controller.onPress = onPress
        controller.onCaretKey = onCaretKey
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

    /// A sheet the content shows, such as the history, passes its keys up the responder chain to this, but has them to
    /// itself, as Android's dialogs do
    var covered: Bool { hosted.presentedViewController != nil || presentedViewController != nil }

    override var keyCommands: [UIKeyCommand]? { covered ? [] : caretKeys + keys }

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
            // A repeat would take the keys back again, and a short press repeats too while the app is too slow to see
            // the key let go of. Before iOS 26 a key command always repeats
            if #available(iOS 26.0, *) { key.repeatBehavior = .nonRepeatable }
            return key
        }
    }

    @objc private func pressBound(_ sender: UIKeyCommand) {
        guard let pair = sender.propertyList as? [Int], pair.count == 2,
            let command = commands.first(where: { $0.binding == KeyBinding(key: pair[0], modifiers: pair[1]) })
        else { return }
        BindingProbe.log("BOUND")
        // Once what the app has not seen yet has had its turn
        DispatchQueue.main.async { BindingProbe.log("a turn later") }
        onPress(command)
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        BindingProbe.log("controller began")
        super.pressesBegan(presses, with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        BindingProbe.log("controller ended")
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        BindingProbe.log("controller cancelled")
        super.pressesCancelled(presses, with: event)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        BindingProbe.spy(on: view.window)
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
