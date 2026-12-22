import Foundation
import MudletCore
import Observation
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import os

/// A game script's invokeFileDialog(): the app asks the player, with the script's title, whether to choose a file, as
/// the system's picker shows no title of its own; the file chosen there is copied into the folder the script's dialog
/// would have opened at, and its path is the script's answer. Cancel, or the picker's own, gives the script none. The
/// file's name and content are the player's: they are never logged.
///
/// Every answer is given synchronously, from the alert's button, the picker's own callback, or the main run loop's
/// timers and its scenes' notifications as they are posted (OverlayWindow, ScriptFileWindow), never after an await or
/// from a Task: a pick asked during a main-thread call into the engine holds that call until it is answered, while the
/// engine runs the main run loop nested, where a job queued for the main actor may never run.
@MainActor
@Observable
final class ScriptFileRequests {
    /// What a script waits for. location is the folder the file is copied into.
    struct Pick: Identifiable, Equatable, Sendable {
        let id: Int64
        let title: String
        let location: String
    }

    /// The pick the player is asked about, until it is answered
    private(set) var pending: Pick?
    /// Whether the system's picker shows
    var importing = false
    /// Whether the player is told the file chosen could not be copied
    var notCopied = false
    /// The id of the pick whose system picker is open or whose file is being copied
    private(set) var choosing: Int64?

    /// Whether the prompt shows: a pick is pending, its picker is not open, and the alert that the last file could not
    /// be copied has gone, as a view shows one alert at a time
    var prompting: Bool { pending != nil && choosing != pending?.id && !notCopied }

    /// Whether anything is to show: the prompt, the picker, or the alert that a file could not be copied
    var presenting: Bool { pending != nil || notCopied }

    /// Whether what shows is held back a moment, to be presented afresh once it is not: SwiftUI drops a presentation
    /// made while another is dismissed, and presents it again only once its flag has been false
    var held = false

    /// The scene these show in, of an iPad's windows: the one in front last made active as they began, else the last
    /// made active, or, with none yet, the first made active after; another only as that one goes or `settle` moves
    /// them. None while nothing is to show, or no scene has been made active.
    var shownIn: UUID? { presenting ? anchor : nil }

    // The scenes made active and not since disconnected, the one last made active last
    private var scenes: [UUID] = []
    // Those of them in front, made active and not since gone to the background
    private var front: Set<UUID> = []
    // The scene chosen for what shows
    private var anchor: UUID?
    // The scene to show in now: the one in front last made active, else the last made active
    private var sceneNow: UUID? { scenes.last(where: { front.contains($0) }) ?? scenes.last }

    /// Where each answer goes (IEngineControl.answerFilePick), the pick's id with the path of the file now in its folder,
    /// or empty for none
    @ObservationIgnored var answer: (Int64, String) -> Void = { _, _ in }

    // The app's own files, the only place a script's file is copied to
    @ObservationIgnored private let root: URL

    init(root: URL = .applicationSupportDirectory) {
        self.root = root
    }

    /// A script asks for a file (IEngineHost.filePick). One asked for while another is pending replaces it, and the
    /// older one is answered with none, which the engine ignores if it ended that one itself. A folder is answered at
    /// once with none, as on Android, whose system gives an app no path to a folder outside its own files.
    func ask(id: Int64, folder: Bool, title: String, location: String) {
        if folder {
            answer(id, "")
            return
        }
        if !presenting || anchor == nil { anchor = sceneNow }
        let replaced = pending
        drop()
        pending = Pick(id: id, title: title, location: location)
        if let replaced { answer(replaced.id, "") }
    }

    /// The engine no longer waits on this pick (IEngineHost.filePickEnded), as a newer one replaced it: its prompt and
    /// picker close, unanswered. Another pick's id leaves the pending one as it is.
    func drop(id: Int64) {
        guard pending?.id == id else { return }
        drop()
    }

    /// The engine stopped, ending its pick with none: the prompt and the picker close, and nothing is answered.
    func drop() {
        pending = nil
        choosing = nil
        importing = false
    }

    /// A scene became active, so what begins next shows in it
    func sceneActive(_ scene: UUID) {
        scenes.removeAll { $0 == scene }
        scenes.append(scene)
        front.insert(scene)
        if presenting && anchor == nil { anchor = scene }
    }

    /// A scene was disconnected: what showed in it moves to another, the one in front last made active if any, and its
    /// picker, which went with it, is a cancel
    func sceneGone(_ scene: UUID) {
        scenes.removeAll { $0 == scene }
        front.remove(scene)
        guard anchor == scene else { return }
        pickerCancelled()
        anchor = sceneNow
    }

    /// A scene went to the background
    func sceneInBackground(_ scene: UUID) {
        front.remove(scene)
    }

    /// Once the scenes have settled after one went to the background or came to the front: what shows in a scene in the
    /// background moves to one in front, an iPad's window the player left it for, and its picker is a cancel. With
    /// none in front, as the whole app went to the background, whose scenes go one by one, it stays for the player's
    /// return.
    func settle() {
        guard let shown = shownIn, !front.contains(shown), let moved = sceneNow, front.contains(moved) else { return }
        pickerCancelled()
        anchor = moved
    }

    /// Nothing could be shown (OverlayWindow): the script's pick is answered with none
    func dropUnshown() {
        notCopied = false
        guard let pick = pending else { return }
        finish(pick.id, "")
    }

    /// The player chose to pick a file, from the prompt
    func choose() {
        guard let pick = pending else { return }
        choosing = pick.id
        importing = true
    }

    /// The player gave the script no file, from the prompt
    func cancel() {
        guard let pick = pending, choosing == nil else { return }
        finish(pick.id, "")
    }

    /// The system's picker was closed with no file
    func pickerCancelled() {
        guard let pick = picking else { return }
        finish(pick.id, "")
    }

    /// The system's picker could not give the file chosen
    func pickerFailed() {
        guard let pick = picking else { return }
        notCopied = true
        finish(pick.id, "")
    }

    /// The system's picker gave a file: it is copied into the pick's folder, then the script is answered with its path,
    /// or none if it could not be copied. The copy is made here, on the main thread, so the answer is given before the
    /// picker's callback returns: a script's file is small.
    func chosen(_ file: URL) {
        guard let pick = picking else { return }
        let copied = Self.copy(file, into: URL(fileURLWithPath: pick.location, isDirectory: true), root: root)
        if copied == nil { notCopied = true }
        finish(pick.id, copied?.path ?? "")
    }

    // The pending pick, while its system picker is open or its file copied; a picker left from a replaced pick has none
    private var picking: Pick? {
        guard let pick = pending, choosing == pick.id else { return nil }
        return pick
    }

    private func finish(_ id: Int64, _ path: String) {
        pending = nil
        choosing = nil
        importing = false
        answer(id, path)
    }

    /// The prompt's text: the script's title, if it gave one, above why it asks
    static func message(title: String) -> String {
        let why = String(localized: .scriptFileText)
        return title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? why : "\(title)\n\n\(why)"
    }

    // A file from the system's picker is another app's: it is read only inside its security-scoped access
    private static func copy(_ file: URL, into: URL, root: URL) -> URL? {
        guard ScriptFiles.inside(into, root) else { return nil }
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        do {
            let input = try FileHandle(forReadingFrom: file)
            defer { try? input.close() }
            return try ScriptFiles.copyInto(into, file.lastPathComponent) {
                let chunk = try input.read(upToCount: 65_536)
                return chunk?.isEmpty == false ? chunk : nil
            }
        } catch {
            return nil
        }
    }
}

extension View {
    /// Asks the player for the file a game's script waits for, in a window over this scene's (`OverlayWindow`), as a
    /// screen under a sheet or cover could present nothing: in the one scene `shownIn` names.
    func scriptFileRequests(_ requests: ScriptFileRequests) -> some View {
        overlayWindow { [requests] in ScriptFileWindow(requests: requests, over: $0) }
    }
}

/// A scene's window for a script's file prompt, which tells the requests as its scene becomes active, leaves for the
/// background and goes. Its scene's notifications are taken as they are posted, not through the main queue, which a
/// pick can hold (OverlayWindow).
@MainActor
private final class ScriptFileWindow {
    private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "ScriptFiles")

    private let overlay: OverlayWindow
    private var observers: [any NSObjectProtocol] = []

    init?(requests: ScriptFileRequests, over sceneWindow: UIWindow) {
        let id = UUID()
        guard
            let overlay = OverlayWindow(
                over: sceneWindow, level: OverlayWindow.overAMapFile, log: Self.log,
                root: Color.clear.ignoresSafeArea().modifier(ScriptFileRequestPrompt(requests: requests, scene: id)),
                // Each step, the prompt, the picker and the alert, so that each is checked as it is presented
                presenting: {
                    requests.shownIn == id && (requests.prompting || requests.importing || requests.notCopied)
                },
                unshown: { last in
                    if last {
                        requests.dropUnshown()
                    } else {
                        requests.held = true
                        OverlayWindow.later(0.5) { requests.held = false }
                    }
                }),
            let scene = sceneWindow.windowScene
        else { return nil }
        self.overlay = overlay
        // Once the scenes have settled, as each of the app's goes to the background in turn
        func settleSoon() { OverlayWindow.later(1) { requests.settle() } }
        if scene.activationState == .foregroundActive {
            requests.sceneActive(id)
            settleSoon()
        }
        let center = NotificationCenter.default
        func observe(_ name: Notification.Name, _ told: @escaping @MainActor () -> Void) {
            observers.append(
                center.addObserver(forName: name, object: scene, queue: nil) { _ in
                    MainActor.assumeIsolated { told() }
                })
        }
        observe(UIScene.didActivateNotification) {
            requests.sceneActive(id)
            settleSoon()
        }
        observe(UIScene.didEnterBackgroundNotification) {
            requests.sceneInBackground(id)
            settleSoon()
        }
        observe(UIScene.didDisconnectNotification) { [weak self] in
            requests.sceneGone(id)
            self?.observers.forEach { center.removeObserver($0) }
            self?.observers = []
        }
    }
}

private struct ScriptFileRequestPrompt: ViewModifier {
    let requests: ScriptFileRequests
    let scene: UUID

    private var here: Bool { requests.shownIn == scene && !requests.held }

    private var asking: Binding<Bool> {
        Binding(
            get: { here && requests.prompting },
            // Each of the prompt's buttons answers for itself
            set: { _ in }
        )
    }

    /// One of the requests' flags while it shows here; set by SwiftUI only from here, not as a hold hides it
    private func shownHere(_ flag: ReferenceWritableKeyPath<ScriptFileRequests, Bool>) -> Binding<Bool> {
        Binding(get: { here && requests[keyPath: flag] }, set: { if here { requests[keyPath: flag] = $0 } })
    }

    func body(content: Content) -> some View {
        content
            .alert(Text(.scriptFileTitle), isPresented: asking, presenting: requests.pending) { _ in
                Button {
                    requests.choose()
                } label: {
                    Text(.scriptFileChoose)
                }
                Button(role: .cancel) {
                    requests.cancel()
                } label: {
                    Text(.scriptFileCancel)
                }
            } message: { pick in
                Text(verbatim: ScriptFileRequests.message(title: pick.title))
            }
            .fileImporter(
                isPresented: shownHere(\.importing), allowedContentTypes: [.item], allowsMultipleSelection: false,
                onCompletion: { result in
                    switch result {
                    case .success(let files):
                        if let file = files.first {
                            requests.chosen(file)
                        } else {
                            requests.pickerCancelled()
                        }
                    case .failure:
                        requests.pickerFailed()
                    }
                },
                onCancellation: { requests.pickerCancelled() }
            )
            .alert(Text(.scriptFileNotCopied), isPresented: shownHere(\.notCopied)) {}
    }
}
