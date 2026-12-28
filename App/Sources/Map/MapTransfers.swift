import MudletCore
import SwiftUI
import UniformTypeIdentifiers

/// The map the game offers, in the map's middle while no map is drawn: what it is, and the button that downloads it.
/// It scrolls where the map has no room for it.
struct MapOffer: View {
    let model: AppMapModel

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
    }

    private var content: some View {
        VStack(spacing: 12) {
            Text(.mapDownloadOffered(model.download.download.host))
                .multilineTextAlignment(.center)
            MapDownloadButton(model: model)
        }
        .padding()
        .frame(maxWidth: .infinity)
    }
}

/// Downloads the map the game offers; a second tap before the engine answers sends nothing (MapDownloadState)
struct MapDownloadButton: View {
    let model: AppMapModel

    var body: some View {
        Button {
            model.run { () throws(EngineRefusal) in try model.download.start() }
        } label: {
            Text(.mapDownloadButton(model.download.download.host))
                .multilineTextAlignment(.center)
                .frame(minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .disabled(!model.download.canDownload)
    }
}

/// Under the search: the map's download and its map file, each while it runs with Mudlet's progress and Cancel while
/// it can be stopped, then how it ended until dismissed, a failure in the error colour; a map loaded or a file done goes
/// by itself
struct MapTransfers: View {
    let model: AppMapModel
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl

    var body: some View {
        let download = model.download
        let files = model.files
        VStack(spacing: 8) {
            if download.running {
                MapProgressBar(
                    label: Self.label(download.download),
                    progress: Text(.mapDownloadProgress), fraction: download.fraction,
                    cancel: download.cancelable ? Text(.mapDownloadCancel) : nil
                ) {
                    model.run { () throws(EngineRefusal) in try download.cancel() }
                }
            } else if let ended = download.ended {
                MapEndedBar(
                    text: Self.text(ended.ending), failed: Self.failed(ended.ending), dismiss: Text(.mapDownloadDismiss)
                ) {
                    download.dismiss(ended)
                }
                .task(id: ended.seq) {
                    // The map shows the load itself, so its line goes by itself once read
                    guard case .loaded = ended.ending else { return }
                    try? await Task.sleep(for: .seconds(5))
                    if !Task.isCancelled { download.dismiss(ended) }
                }
            }
            if let job = files.job {
                MapProgressBar(
                    label: Self.label(job, progress: files.progress),
                    progress: Text(.mapFileProgress), fraction: files.fraction,
                    cancel: files.cancelable ? Text(.mapFileCancel) : nil
                ) {
                    files.cancel()
                }
            } else if let ended = files.ended {
                MapEndedBar(text: Self.text(ended), failed: Self.failed(ended), dismiss: Text(.mapFileDismiss)) {
                    files.dismiss(ended)
                }
                .task(id: voiceOver || switchControl ? nil : ended.seq) {
                    // The player asked for it a moment ago. It stays where it takes longer to reach
                    guard !Self.failed(ended), !voiceOver, !switchControl,
                        (try? await Task.sleep(for: .seconds(5))) != nil
                    else { return }
                    files.dismiss(ended)
                }
            }
        }
        .padding(.horizontal, 8)
    }

    // Mudlet's progress label, once it gives one
    private static func label(_ download: MapDownload) -> Text {
        download.label.isEmpty ? Text(.mapDownloadRunning(download.host)) : Text(verbatim: download.label)
    }

    static func label(_ job: MapFileRun.Job, progress: MapFile?) -> Text {
        if let label = progress?.label, !label.isEmpty { return Text(verbatim: label) }
        let resource: LocalizedStringResource = job == .load ? .mapFileLoading : .mapFileSaving
        return Text(resource)
    }

    /// What the bar says, and VoiceOver reads out, of how a download ended
    nonisolated static func text(_ ending: MapDownloadState.Ending) -> LocalizedStringResource {
        switch ending {
        case .loaded(let host): .mapDownloadLoaded(host)
        case .cancelled: .mapDownloadCancelled
        case .failed(let reason): .mapDownloadFailed(reason)
        }
    }

    nonisolated static func failed(_ ending: MapDownloadState.Ending) -> Bool {
        if case .failed = ending { true } else { false }
    }

    /// What the bar says, and VoiceOver reads out, of how a map file ended
    nonisolated static func text(_ ended: MapFileRun.Ended) -> LocalizedStringResource {
        let load = ended.job == .load
        switch ended.outcome {
        case .done: return load ? .mapFileLoaded : .mapFileSaved
        case .cancelled: return load ? .mapFileLoadCancelled : .mapFileSaveCancelled
        case .failed(let reason):
            let why = Self.why(reason)
            return load ? .mapFileLoadFailed(why) : .mapFileSaveFailed(why)
        }
    }

    nonisolated static func failed(_ ended: MapFileRun.Ended) -> Bool {
        if case .failed = ended.outcome { true } else { false }
    }

    nonisolated private static func why(_ reason: MapFileRun.Reason) -> String {
        switch reason {
        case .engine(let words), .io(let words): words
        case .tooLarge(let mebibytes): String(localized: .mapFileTooLarge(mebibytes))
        case .unanswered: String(localized: .mapFileUnanswered)
        }
    }
}

/// Reads out that the map's download began, and how it and its map file ended, once each, as it comes
struct MapTransferAnnouncements: ViewModifier {
    let model: AppMapModel

    func body(content: Content) -> some View {
        content
            .onChange(of: model.download.running) { _, running in
                guard running else { return }
                let download = model.download.download
                let text =
                    download.label.isEmpty ? String(localized: .mapDownloadRunning(download.host)) : download.label
                AccessibilityNotification.Announcement(text).post()
            }
            .onChange(of: model.download.ended) { _, ended in
                guard let ended, ended.readOut else { return }
                AccessibilityNotification.Announcement(String(localized: MapTransfers.text(ended.ending))).post()
            }
            .onChange(of: model.files.ended) { _, ended in
                guard let ended else { return }
                // Not cut off as the window that showed its progress goes and VoiceOver moves to what is under it
                var said = AttributedString(localized: MapTransfers.text(ended))
                said.accessibilitySpeechAnnouncementPriority = .high
                AccessibilityNotification.Announcement(said).post()
            }
    }
}

/// What runs, with its progress, which VoiceOver reads under its own name, and Cancel where it can be stopped
struct MapProgressBar: View {
    let label: Text
    /// Whether it names what is on screen, alone there
    var isHeading = false
    let progress: Text
    let fraction: Double?
    let cancel: Text?
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            label.accessibilityAddTraits(isHeading ? .isHeader : [])
            HStack {
                Group {
                    if let fraction {
                        ProgressView(value: fraction)
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .accessibilityLabel(progress)
                if let cancel {
                    Button(action: onCancel) {
                        cancel
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// How one ended, with its own dismiss button
private struct MapEndedBar: View {
    let text: LocalizedStringResource
    let failed: Bool
    let dismiss: Text
    let onDismiss: () -> Void

    var body: some View {
        HStack {
            Text(text)
                .foregroundStyle(failed ? Color.red : Color.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onDismiss) {
                Label {
                    dismiss
                } icon: {
                    Image(systemName: "xmark")
                }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
            }
        }
        .padding(.horizontal)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// The map files menu: load the map from a file the player picks, save it as Mudlet's own format or as JSON where the
/// player chooses, as the desktop's Map settings do, or share it with another app, as Android's does. Files pass
/// through the caches' map-files folder (MapFileStaging), each map in a folder of its own there
/// (AppMapModel.filesFolder), so one profile's save does not empty another's; the menu waits while one runs.
struct MapFilesMenu: View {
    let model: AppMapModel

    @State private var picking = false
    @State private var moving = false
    @State private var sharing = false

    var body: some View {
        Menu {
            Button {
                dropWaiting()
                picking = true
            } label: {
                Label {
                    Text(.mapFileLoad)
                } icon: {
                    Image(systemName: "square.and.arrow.down")
                }
            }
            Button {
                save(.dat)
            } label: {
                Label {
                    Text(.mapFileSave)
                } icon: {
                    Image(systemName: "arrow.down.doc")
                }
            }
            Button {
                save(.json)
            } label: {
                Label {
                    Text(.mapFileSaveJson)
                } icon: {
                    Image(systemName: "curlybraces")
                }
            }
            Button {
                dropWaiting()
                model.files.share(folder: model.filesFolder)
                // As save
                Task { sharing = model.files.shared != nil }
            } label: {
                Label {
                    Text(.mapFileShare)
                } icon: {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        } label: {
            Label {
                Text(.mapFileMenu)
            } icon: {
                Image(systemName: "folder")
            }
            .labelStyle(.iconOnly)
            .frame(minWidth: 44, minHeight: 44)
        }
        // A saved map waiting for its mover or the share sheet holds nothing back: one for which that never came is
        // given up by the next
        .disabled(model.files.busy && model.files.saved == nil && model.files.shared == nil)
        .putAwayForAGame { picking = false }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
            guard case .success(let picked) = result, model.files.beginLoad() else { return }
            let folder = model.filesFolder
            Task { @MainActor in
                let staged = await Task.detached(priority: .userInitiated) {
                    // A file from the picker is outside the app's sandbox until this
                    let scoped = picked.startAccessingSecurityScopedResource()
                    defer { if scoped { picked.stopAccessingSecurityScopedResource() } }
                    return MapFileRun.stage(picked, folder: folder)
                }.value
                model.files.staged(staged)
            }
        }
        // On a view of its own: one view presents only one of SwiftUI's file importer and mover
        .background {
            Color.clear
                .fileMover(
                    isPresented: $moving,
                    file: model.files.saved,
                    onCompletion: { result in
                        switch result {
                        case .success: model.files.moved()
                        case .failure(let error): model.files.moveFailed(error.localizedDescription)
                        }
                    },
                    onCancellation: { model.files.moveCancelled() }
                )
                .accessibilityHidden(true)
        }
        .background {
            Color.clear
                .sheet(
                    isPresented: $sharing,
                    onDismiss: {
                        // Told once the sheet has gone, when another share may be on its way
                        if !sharing { model.files.shareOver() }
                    }
                ) {
                    if let shared = model.files.shared {
                        ShareSheet(url: shared).staysForAGame(open: true, typed: true)
                    }
                }
                .accessibilityHidden(true)
        }
        // Once the menu has gone, as a mover asked for while the menu closes may not come up; and as the menu comes
        // back, for a save whose mover went with the menu before it was answered
        .onChange(of: model.files.saved, initial: true) { _, saved in
            Task { moving = saved != nil }
        }
        .onChange(of: model.files.shared, initial: true) { _, shared in
            Task { sharing = shared != nil }
        }
    }

    private func dropWaiting() {
        if model.files.saved != nil { model.files.moveCancelled() }
        model.files.shareOver()
    }

    private func save(_ format: MapFileStaging.Format) {
        dropWaiting()
        model.files.save(format, folder: model.filesFolder)
        // A save given up and made again to the same file changes nothing onChange sees
        Task { moving = model.files.saved != nil }
    }
}
