import SwiftUI
import UIKit
import os

/// A window over a scene's, for what must show whatever the scene's window presents: while a sheet, cover or alert is
/// up there, a screen under it can present nothing, and SwiftUI drops what it tries. Shown only while `presenting`, as
/// it takes every touch; its root view presents what it holds.
///
/// It follows `presenting`, and checks what it shows, from the main run loop, never the main queue: a script's file
/// pick can come while a call into the engine made from a block of the main queue waits for its answer, running the
/// run loop nested (`LiveEngineControl`'s `awaitFilePick`), where no other block of the main queue, nor a main-actor
/// Task, runs until it returns.
@MainActor
final class OverlayWindow {
    /// Under a map file's window (MapFileWindow), as what it presents asks the engine, which does nothing else meanwhile
    static let underAMapFile = UIWindow.Level.normal + 0.25
    static let aMapFiles = UIWindow.Level.normal + 0.5
    /// Over it: what a script asks as the map loads, whose answer the load waits for
    static let overAMapFile = UIWindow.Level.normal + 1

    private let window: UIWindow
    private weak var sceneWindow: UIWindow?
    private let log: Logger
    private let presenting: @MainActor () -> Bool
    private let unshown: @MainActor (_ last: Bool) -> Void
    /// The newest check, which alone acts: what was presented changed since an earlier one began
    private var checks = 0

    /// presenting is read with observation, and followed as it changes. unshown is told when the window has been up a
    /// while with nothing presented in it, as SwiftUI drops a presentation UIKit refuses: first to present it afresh,
    /// then, `last`, to drop what it holds, as the window then hides.
    init?(
        over sceneWindow: UIWindow, level: UIWindow.Level, log: Logger, root: some View,
        presenting: @escaping @MainActor () -> Bool,
        unshown: @escaping @MainActor (_ last: Bool) -> Void
    ) {
        guard let windowScene = sceneWindow.windowScene else {
            log.error("No scene for a window over the scene's yet")
            return nil
        }
        self.sceneWindow = sceneWindow
        self.log = log
        self.presenting = presenting
        self.unshown = unshown
        window = PassThroughWindow(windowScene: windowScene)
        // Over the scene's window and all it presents; the system's own alerts stay above
        window.windowLevel = level
        window.backgroundColor = .clear
        let host = UIHostingController(rootView: root)
        host.view.backgroundColor = .clear
        window.rootViewController = host
        follow()
    }

    private func follow() {
        let presenting = withObservationTracking {
            self.presenting()
        } onChange: { [weak self] in
            // Told before the change is made
            Self.later(0) { self?.follow() }
        }
        if presenting {
            if window.isHidden { window.makeKeyAndVisible() }
            checks += 1
            check(checks, retry: true)
        } else if !window.isHidden {
            // After SwiftUI's dismissal, which a hidden window would leave half done
            Self.later(0.5) { [weak self] in
                guard let self, !self.presenting() else { return }
                hide()
            }
        }
    }

    // Made afresh once, then dropped: the window would otherwise stay up over the app with nothing on it
    private func check(_ check: Int, retry: Bool) {
        Self.later(2) { [weak self] in
            guard let self, check == checks, presenting(), !window.isHidden,
                window.rootViewController?.presentedViewController == nil
            else { return }
            if retry {
                log.notice("A window over the scene's had nothing up; asking for it again")
                unshown(false)
                self.check(check, retry: false)
            } else {
                log.error("A window over the scene's had nothing up; dropped what it held")
                hide()
                unshown(true)
            }
        }
    }

    // The keys go back to the scene's window, or to one that still holds the scene
    private func hide() {
        window.isHidden = true
        let holding = window.windowScene?.windows.first { $0 is HoldingWindow && !$0.isHidden }
        (holding ?? sceneWindow)?.makeKey()
    }

    /// Runs work on the main run loop after delay seconds, in its common modes, which its nested runs serve too. From no
    /// actor, as an observation's onChange calls it, but on the main thread, where the app's models change.
    nonisolated static func later(_ delay: TimeInterval, _ work: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: delay, repeats: false) { _ in MainActor.assumeIsolated { work() } }
        RunLoop.main.add(timer, forMode: .common)
    }
}

extension View {
    /// Makes, once this view is in a window, what that window keeps: a window over it, say
    func overlayWindow<Kept>(_ make: @escaping @MainActor (UIWindow) -> Kept?) -> some View {
        modifier(OverlayWindowHost(make: make))
    }
}

private struct OverlayWindowHost<Kept>: ViewModifier {
    let make: @MainActor (UIWindow) -> Kept?
    @State private var kept: Kept?

    func body(content: Content) -> some View {
        content.background {
            WindowReader { found in
                // Not while SwiftUI updates the view the reader is in
                OverlayWindow.later(0) { if kept == nil { kept = make(found) } }
            }
        }
    }
}

/// Lets a touch outside what the window presents through to the scene's, so a presentation SwiftUI dropped leaves the
/// app usable
final class PassThroughWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === rootViewController?.view ? nil : hit
    }
}

/// Finds the window the scene's views are in
private struct WindowReader: UIViewRepresentable {
    let found: @MainActor (UIWindow) -> Void

    func makeUIView(context: Context) -> ReaderView {
        ReaderView(found: found)
    }

    func updateUIView(_ view: ReaderView, context: Context) {}

    final class ReaderView: UIView {
        let found: @MainActor (UIWindow) -> Void

        init(found: @escaping @MainActor (UIWindow) -> Void) {
            self.found = found
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            accessibilityElementsHidden = true
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { found(window) }
        }
    }
}
