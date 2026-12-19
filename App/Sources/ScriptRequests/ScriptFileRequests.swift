import Foundation
import MudletCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// A game script's invokeFileDialog(): the app asks the player, with the script's title, whether to choose a file, as
/// the system's picker shows no title of its own; the file chosen there is copied into the folder the script's dialog
/// would have opened at, and its path is the script's answer. Cancel, or the picker's own, gives the script none. The
/// file's name and content are the player's: they are never logged.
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

    /// Whether the prompt shows: a pick is pending and its picker is not open
    var prompting: Bool { pending != nil && choosing != pending?.id }

    /// Where each answer goes (IEngineControl.answerFilePick), the pick's id with the path of the file now in its folder,
    /// or empty for none
    @ObservationIgnored var answer: (Int64, String) -> Void = { _, _ in }

    // The app's own files, the only place a script's file is copied to
    @ObservationIgnored private let root: URL
    @ObservationIgnored private let copier: @Sendable (_ file: URL, _ into: URL, _ root: URL) async -> URL?

    /// copier copies a file the player chose into a folder within root, giving the copy or nil
    init(
        root: URL = .applicationSupportDirectory,
        copier: @escaping @Sendable (_ file: URL, _ into: URL, _ root: URL) async -> URL? = { file, into, root in
            await Task.detached(priority: .userInitiated) { ScriptFileRequests.copy(file, into: into, root: root) }
                .value
        }
    ) {
        self.root = root
        self.copier = copier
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
    /// or none if it could not be copied.
    func chosen(_ file: URL) async {
        guard let pick = picking else { return }
        let into = URL(fileURLWithPath: pick.location, isDirectory: true)
        let copied = await copier(file, into, root)
        // A pick that ended meanwhile, as one a newer pick replaced, is not answered: its script stopped waiting
        guard picking?.id == pick.id else { return }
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
    nonisolated static func copy(_ file: URL, into: URL, root: URL) -> URL? {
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
                            Task { await requests.chosen(file) }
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
