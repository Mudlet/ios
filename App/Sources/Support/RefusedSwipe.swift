import SwiftUI
import UIKit

extension View {
    /// On a sheet's content: while `unsaved`, a swipe down, or an iPad's tap beside the sheet, leaves the sheet up and
    /// calls `asked`. SwiftUI's `interactiveDismissDisabled` refuses one too, but says nothing of it.
    func refusesSwipe(while unsaved: Bool, asked: @escaping () -> Void) -> some View {
        interactiveDismissDisabled(unsaved)
            .background(RefusedSwipe(asked: asked).accessibilityHidden(true))
    }
}

private struct RefusedSwipe: UIViewRepresentable {
    let asked: () -> Void

    func makeCoordinator() -> SheetDelegate { SheetDelegate() }

    func makeUIView(context: Context) -> SheetProbe {
        let view = SheetProbe()
        view.isUserInteractionEnabled = false
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: SheetProbe, context: Context) {
        context.coordinator.asked = asked
        // SwiftUI may have put its own back
        view.attach()
    }

    static func dismantleUIView(_ view: SheetProbe, coordinator: SheetDelegate) {
        coordinator.detach()
    }
}

/// A view of the sheet's content, by which the sheet is found once it is in its window
private final class SheetProbe: UIView {
    weak var delegate: SheetDelegate?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        attach()
    }

    func attach() {
        guard window != nil else { return }
        var responder: UIResponder? = self
        while let next = responder, !(next is UIViewController) { responder = next.next }
        guard var own = responder as? UIViewController else { return }
        while let parent = own.parent { own = parent }
        // Asked of one not presented, it would make a presentation of its own
        guard own.presentingViewController != nil else { return }
        delegate?.attach(to: own.presentationController)
    }
}

/// The delegate of the sheet's presentation: hears of a swipe refused, and hands SwiftUI's own the rest, which is how
/// SwiftUI learns that the sheet has gone
@MainActor
private final class SheetDelegate: NSObject, UIAdaptivePresentationControllerDelegate {
    var asked: () -> Void = {}
    private weak var sheet: UIPresentationController?
    // UIKit asks for it on the main thread, through methods of NSObject's that belong to no actor
    nonisolated(unsafe) private var swiftUIs: (any UIAdaptivePresentationControllerDelegate)?

    func attach(to presentation: UIPresentationController?) {
        guard let presentation, presentation.delegate !== self else { return }
        sheet = presentation
        swiftUIs = presentation.delegate
        presentation.delegate = self
    }

    func detach() {
        if let sheet, sheet.delegate === self { sheet.delegate = swiftUIs }
        sheet = nil
        swiftUIs = nil
    }

    func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
        swiftUIs?.presentationControllerDidAttemptToDismiss?(presentationController)
        asked()
    }

    nonisolated override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || swiftUIs?.responds(to: selector) == true
    }

    nonisolated override func forwardingTarget(for selector: Selector!) -> Any? { swiftUIs }
}
