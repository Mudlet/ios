import MudletCore
import SwiftUI

/// The profile editor's Export, as Android's: the profile as a `.zip` desktop Mudlet opens once unzipped into its
/// profiles folder and Mudlet Web imports, moved where the player picks with iOS's own file mover, so the app needs no
/// access to their files. An open game is still writing its profile, which is whole only once it has closed and saved.
struct ProfileExportSection: View {
    let name: String
    let isOpen: Bool
    /// The engine's data folder, which holds `mudlet/profiles`
    let dataFolder: URL

    @State private var state: ExportState?
    @State private var written: URL?

    var body: some View {
        Section {
            Button(.backupExportButton, action: export)
                .disabled(isOpen || state == .running)
            if let status {
                Text(status)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        } header: {
            Text(.backupExportTitle)
        } footer: {
            Text(isOpen ? .backupExportCloseFirst : .backupExportText)
        }
        .fileMover(
            isPresented: Binding(get: { written != nil }, set: { if !$0 { discardWritten() } }),
            file: written
        ) { result in
            switch result {
            case .success: finishMove(.done)
            case .failure(let error as CocoaError) where error.code == .userCancelled: finishMove(nil)
            case .failure(let error): finishMove(.failed(error.localizedDescription))
            }
        }
    }

    private var status: LocalizedStringResource? {
        switch state {
        case nil: nil
        case .running: .backupExporting
        case .done: .backupExported
        case .failed(let why): .backupExportFailed(why)
        }
    }

    // Written first to a folder of its own in the app's temporary files, under the name the player sees in the mover,
    // which then moves it where they pick
    private func export() {
        state = .running
        let folder = ProfileArchive.folder(in: dataFolder, name: name)
        let fileName = ProfileArchive.fileName(name, on: Date())
        Task {
            let outcome = await Task.detached { () -> Result<URL, Error> in
                Result {
                    let staging = FileManager.default.temporaryDirectory
                        .appendingPathComponent(UUID().uuidString, isDirectory: true)
                    try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
                    let archive = staging.appendingPathComponent(fileName)
                    _ = try ProfileArchive.export(folder, to: archive)
                    return archive
                }
            }.value
            switch outcome {
            case .success(let archive): written = archive
            case .failure(let error): state = .failed(error.localizedDescription)
            }
        }
    }

    /// The mover ended: with the file moved, refused, or cancelled. Only this sets the outcome: SwiftUI may also close
    /// the mover's binding before or after it, which only cleans up.
    private func finishMove(_ outcome: ExportState?) {
        discardWritten()
        state = outcome
    }

    private func discardWritten() {
        if let written {
            try? FileManager.default.removeItem(at: written.deletingLastPathComponent())
        }
        written = nil
    }
}

enum ExportState: Equatable {
    case running, done
    case failed(String)
}
