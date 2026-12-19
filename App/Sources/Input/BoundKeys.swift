import MudletCore
import OSLog
import SwiftUI
import UIKit

// At file scope: a generic type cannot hold a static stored property
private let boundKeysLog = Logger(subsystem: "org.mudlet.mudlet", category: "BoundKeys")

/// The game screen's `content`, under a view controller that sends a hardware key the profile binds to the binding
/// (`IEngine.pressKey`), as Android's game screen does, before the input line or the search bar types it or the input
/// line takes it for the history or Tab's completion. A key no binding takes types as before.
struct BoundKeys<Content: View>: View {
    let game: GameSession
    @ViewBuilder var content: Content

    var body: some View {
        BoundKeysHost(commands: BoundKeyCommand.all(game.keyBindings), content: AnyView(content)) { command in
            // Typed, as a closure's `do` does not infer the error type its `try` throws
            do throws(EngineRefusal) {
                _ = try game.engine.pressKey(
                    command.binding.key, modifiers: command.binding.modifiers, text: command.text)
            } catch {
                boundKeysLog.notice("the engine refused a bound key: \(error.reason, privacy: .private)")
            }
        }
    }
}

// SwiftUI's own key handling sees neither a key's HID usage nor all of its modifiers, and a focused text field types
// a key before the views around it see it. A key command is matched before the field gets the key, but only from a
// responder above the field, which a SwiftUI view is not: hence the content's own hosting controller under this one.
private struct BoundKeysHost: UIViewControllerRepresentable {
    let commands: [BoundKeyCommand]
    let content: AnyView
    let onPress: (BoundKeyCommand) -> Void

    func makeUIViewController(context: Context) -> BoundKeysController {
        BoundKeysController(content: content)
    }

    func updateUIViewController(_ controller: BoundKeysController, context: Context) {
        controller.hosted.rootView = content
        controller.onPress = onPress
        controller.commands = commands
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

    // A sheet the content shows, such as the history, passes its keys up the responder chain to this, but has them to
    // itself, as Android's dialogs do
    override var keyCommands: [UIKeyCommand]? {
        hosted.presentedViewController == nil && presentedViewController == nil ? keys : []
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
