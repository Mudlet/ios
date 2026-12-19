import MudletCore
import SwiftUI
import UIKit

/// Opens a game script's web and mail links (ScriptWebPages) with the system, only while the app is in front and a
/// game's screen shows: each game screen says so with opensScriptWebPages(_:). The link is the script's: it is never
/// logged.
@MainActor
final class ScriptWebPageOpener {
    static let shared = ScriptWebPageOpener()

    private var pages = ScriptWebPages()
    /// Each game screen showing, and whether its scene is active: an iPad's windows each have a phase of their own
    private var screens: [UUID: Bool] = [:]
    private let system: @MainActor (URL, @escaping @MainActor (Bool) -> Void) -> Void

    /// system opens a link and says later whether it did
    init(
        system: @escaping @MainActor (URL, @escaping @MainActor (Bool) -> Void) -> Void = ScriptWebPageOpener.systemOpen
    ) {
        self.system = system
    }

    /// Whether the page at url is opening. A page the system then fails to open gives the turn back.
    func open(_ url: URL) -> Bool {
        let inFront = screens.values.contains(true)
        return pages.open(url, opener: inFront ? { self.handOver($0) } : nil)
    }

    /// The phase of a game screen's scene: coming back to active lets the next page open.
    func phase(_ phase: ScenePhase, was old: ScenePhase?, screen: UUID) {
        // A screen gone under a cover keeps none, so pages wait for it to appear again
        if screens[screen] != nil { screens[screen] = phase == .active }
        if phase == .active && old != nil && old != .active { pages.resumed() }
    }

    /// A game screen shows, as it appears and again as a full-screen cover over it closes, which its scene's phase
    /// does not tell; no return to the front
    func screenAppeared(_ screen: UUID, active: Bool) { screens[screen] = active }
    func screenDisappeared(_ screen: UUID) { screens[screen] = nil }

    // UIApplication.open answers only later, while the script waits for its answer now, so the hand-over is the answer.
    // Only one page opens a turn, so giving the turn back on a failure frees no page but this one's.
    private func handOver(_ url: URL) -> Bool {
        system(url) { [weak self] opened in
            guard !opened, let self else { return }
            // Never inside open(), whose access to pages is still going on if the system answers at once
            Task { @MainActor in self.pages.resumed() }
        }
        return true
    }

    static func systemOpen(_ url: URL, _ done: @escaping @MainActor (Bool) -> Void) {
        UIApplication.shared.open(url, options: [:]) { opened in
            MainActor.assumeIsolated { done(opened) }
        }
    }
}

extension View {
    /// Lets any game script's page open while this screen shows and the app is in front.
    func opensScriptWebPages(_ opener: ScriptWebPageOpener) -> some View {
        modifier(OpensScriptWebPages(opener: opener))
    }
}

private struct OpensScriptWebPages: ViewModifier {
    let opener: ScriptWebPageOpener
    @State private var screen = UUID()
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onAppear { opener.screenAppeared(screen, active: scenePhase == .active) }
            .onDisappear { opener.screenDisappeared(screen) }
            .onChange(of: scenePhase, initial: true) { old, new in
                // The first call, as the screen shows, is no return to the front
                opener.phase(new, was: old == new ? nil : old, screen: screen)
            }
    }
}
