#if DEBUG
    import UIKit

    /// A camera that sees what it is given.
    @MainActor
    final class ScriptedCamera: CodeCamera {
        var onCode: ((String) -> Void)?
        var onRunning: ((Bool) -> Void)?
        private(set) var preview: UIView?
        private(set) var running = false
        var starts = true
        /// Whether another app takes it while it starts
        var takenAtStart = false
        /// Called as it is asked for access, before it answers
        var asked: () -> Void = {}

        private let answer: CameraAccess

        init(_ answer: CameraAccess) { self.answer = answer }

        func access() async -> CameraAccess {
            asked()
            return answer
        }

        func start() async -> Bool {
            guard starts else { return false }
            running = true
            if takenAtStart { onRunning?(false) }
            let view = UIView()
            view.backgroundColor = .darkGray
            preview = view
            return true
        }

        func stop() { running = false }
    }
#endif
