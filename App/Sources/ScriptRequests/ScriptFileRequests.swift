import Foundation
import MudletCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// A game script's invokeFileDialog(): the app asks the player, with the script's title, whether to choose a file, as
/// the system's picker shows no title of its own; the file chosen there is copied into the folder the script's dialog
/// would have opened at, and its path is the script's answer. Cancel, or the picker's own, gives the script none. The
/// file's name and content are the player's: they are never logged.
///
/// Every answer is given synchronously, from the alert's button or the picker's own callback, never after an await or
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

    /// Where each answer goes (IEngineControl.answerFilePick), the pick's id with the path of the file now in its folder,
    /// or empty for none. AppEngine's filePick, which answers none at once, calls ask instead once this is wired.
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
        let replaced = pending
        drop()
        pending = Pick(id: id, title: title, location: location)
        if let replaced { answer(replaced.id, "") }
    }

    /// The engine no longer waits on this pick (IEngineHost.filePickEnded), as a newer one replaced it or the engine
    /// stopped: its prompt and picker close, unanswered. Another pick's id leaves the pending one as it is.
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
    /// Asks the player for the file a game's script waits for, while this screen shows.
    func scriptFileRequests(_ requests: ScriptFileRequests) -> some View {
        modifier(ScriptFileRequestPrompt(requests: requests))
    }
}

private struct ScriptFileRequestPrompt: ViewModifier {
    @Bindable var requests: ScriptFileRequests

    private var asking: Binding<Bool> {
        Binding(
            get: { requests.prompting },
            // Each of the prompt's buttons answers for itself
            set: { _ in }
        )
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
                isPresented: $requests.importing, allowedContentTypes: [.item], allowsMultipleSelection: false,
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
            .alert(Text(.scriptFileNotCopied), isPresented: $requests.notCopied) {}
    }
}
