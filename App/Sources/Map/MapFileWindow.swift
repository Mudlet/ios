import MudletCore
import SwiftUI
import UIKit

extension View {
    /// Holds the app while the engine loads or saves a map file, as desktop's progress dialog does: the engine does
    /// nothing else until it is done, so anything the player did would hold the main thread until then, and Cancel with
    /// it. In a window over this scene's, as a sheet or cover may be up there. run is the file's, read with observation,
    /// nil while the engine has none.
    func mapFileWindow(_ run: @escaping @MainActor () -> MapFileRun?) -> some View {
        overlayWindow { MapFileWindow(over: $0, run: run) }
    }
}

/// A window that takes every touch and key of its scene while it is up, for the menu's keys too (`CoverProbe`)
final class HoldingWindow: UIWindow {}

@MainActor
private final class MapFileWindow {
    private let window: HoldingWindow
    private weak var sceneWindow: UIWindow?
    private let run: @MainActor () -> MapFileRun?

    init?(over sceneWindow: UIWindow, run: @escaping @MainActor () -> MapFileRun?) {
        guard let windowScene = sceneWindow.windowScene else { return nil }
        self.sceneWindow = sceneWindow
        self.run = run
        window = HoldingWindow(windowScene: windowScene)
        // Over all the scene presents but a script's prompt, whichever came first
        window.windowLevel = OverlayWindow.aMapFiles
        window.backgroundColor = .clear
        let host = UIHostingController(rootView: MapFileCard(run: run))
        host.view.backgroundColor = .clear
        window.rootViewController = host
        window.accessibilityViewIsModal = true
        // The player may turn to this scene while the file is on, or a link to a game bring its window up
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowBecameKey), name: UIWindow.didBecomeKeyNotification, object: nil)
        follow()
    }

    // A finger already down still lifts in the window it went down in, and what that asks of the engine would hold the
    // main thread: a recogniser turned off lets go of its touches
    private func cancelTouches() {
        func cancel(in view: UIView) {
            // A wheel's or a trackpad's scroll has no touches
            for recogniser in view.gestureRecognizers ?? []
            where recogniser.numberOfTouches > 0 || [.began, .changed].contains(recogniser.state) {
                recogniser.isEnabled = false
                recogniser.isEnabled = true
            }
            view.subviews.forEach(cancel)
        }
        for other in under { cancel(in: other) }
    }

    /// The scene's windows this one is over, the lowest first
    private var under: [UIWindow] {
        (window.windowScene?.windows ?? []).filter { !$0.isHidden && $0.windowLevel < window.windowLevel }
            .sorted { $0.windowLevel < $1.windowLevel }
    }

    @objc private func windowBecameKey(_ told: Notification) {
        if !window.isHidden, under.contains(where: { $0 === told.object as? UIWindow }) { window.makeKey() }
    }

    private func follow() {
        let busy = withObservationTracking {
            run() != nil
        } onChange: { [weak self] in
            // Told before the change is made
            OverlayWindow.later(0) { self?.follow() }
        }
        if busy, window.isHidden {
            cancelTouches()
            window.isHidden = false
            // Not where another scene has the keyboard, or a script's prompt over this window
            if under.contains(where: \.isKeyWindow) { window.makeKey() }
        } else if !busy, !window.isHidden {
            let hadKeys = window.isKeyWindow
            window.isHidden = true
            if hadKeys { (under.last { $0 is PassThroughWindow } ?? sceneWindow)?.makeKey() }
        }
    }
}

/// The file's progress, with Cancel while it can be stopped, once it has taken a moment: a small map is done before it
/// would be read
struct MapFileCard: View {
    let run: @MainActor () -> MapFileRun?
    @State private var shown = false
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        let run = run()
        ZStack {
            // Clear, it still keeps the touches from what is under it
            Color.black.opacity(shown ? 0.4 : 0.001).ignoresSafeArea()
            if shown, let run, let job = run.job {
                // Scrolled where the largest text sizes or a phone on its side leave no room for it
                ViewThatFits(in: .vertical) {
                    bar(run, job)
                    ScrollView { bar(run, job) }
                }
                .frame(maxWidth: 420)
                .padding()
                .accessibilityFocused($focused)
                .onAppear { focused = true }
            }
        }
        .task(id: run != nil) {
            shown = false
            guard run != nil else { return }
            try? await Task.sleep(for: .milliseconds(300))
            shown = !Task.isCancelled
        }
    }

    private func bar(_ run: MapFileRun, _ job: MapFileRun.Job) -> some View {
        MapProgressBar(
            label: MapTransfers.label(job, progress: run.progress), isHeading: true,
            progress: Text(.mapFileProgress), fraction: run.fraction,
            cancel: run.cancelable ? Text(.mapFileCancel) : nil
        ) {
            run.cancel()
        }
        // Its one control's, Cancel
        .keyboardShortcut(.cancelAction)
    }
}
