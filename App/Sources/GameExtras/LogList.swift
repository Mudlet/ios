import MudletCore
import QuickLook
import SwiftUI
import os

/// The profile's logs in its log folder, in Game options and the profile editor, as on Android: newest first, with the
/// date each was last written and its size; the ten newest until "Show all". Each opens in a preview or goes to the
/// share sheet, from a copy made at the tap, as the game may still be writing the log, or is deleted once the player
/// confirms it; a copy or a delete that fails is told in an alert. VoiceOver reads each button with the log's name.
struct LogList: View {
    let folder: URL

    @State private var logs: [LogFile] = []
    @State private var showAll = false
    @State private var previewed: URL?
    @State private var shared: URL?
    @State private var deleting: LogFile?
    @State private var failure: Failure?
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let shown = 10
    private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "LogList")

    var body: some View {
        Section {
            if logs.isEmpty {
                // In the primary colour: the secondary one falls short of the contrast the accessibility audit asks
                Text(.logsNone)
            }
            ForEach(showAll ? logs : Array(logs.prefix(Self.shown)), id: \.name) { log in
                // At the accessibility sizes the buttons go under the name, which beside them would have no room
                let layout =
                    typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                layout {
                    VStack(alignment: .leading) {
                        Text(verbatim: log.name)
                        Text(
                            .logsDetails(
                                log.modified.formatted(date: .abbreviated, time: .shortened),
                                log.size.formatted(.byteCount(style: .file)))
                        )
                        .font(.caption)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    HStack {
                        logButtons(log)
                    }
                }
                .labelStyle(.iconTarget)
                .buttonStyle(.borderless)
            }
            if !showAll, logs.count > Self.shown {
                Button {
                    showAll = true
                } label: {
                    Text(.logsShowAll(logs.count))
                }
            }
        } header: {
            // As the app's other headings: a header's grey falls short of the contrast the accessibility audit asks
            Text(.logsTitle).sectionHeading()
        } footer: {
            // In the primary colour, as the trigger's footer: a footer's grey falls short of the contrast the audit asks
            Text(.logsFooter).foregroundStyle(Color.primary)
        }
        .onAppear { logs = LogFiles.list(folder) }
        .quickLookPreview($previewed)
        .sheet(isPresented: Binding(get: { shared != nil }, set: { if !$0 { shared = nil } })) {
            if let shared { ShareSheet(url: shared) }
        }
        .confirmationDialog(
            Text(.logsDeleteTitle(deleting?.name ?? "")),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible,
            presenting: deleting
        ) { log in
            Button(role: .destructive) {
                delete(log)
            } label: {
                Text(.logsDeleteConfirm)
            }
        } message: { _ in
            Text(.logsDeleteText)
        }
        .alert(
            failure == .delete ? Text(.logsDeleteFailed) : Text(.logsCopyFailed),
            isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
        ) {
            Button(role: .cancel) {
                failure = nil
            } label: {
                Text(.gameOk)
            }
        }
    }

    @ViewBuilder private func logButtons(_ log: LogFile) -> some View {
        Button {
            previewed = copy(log)
        } label: {
            Label {
                Text(.logsOpen(log.name))
            } icon: {
                Image(systemName: "doc.text.magnifyingglass")
            }
        }
        Button {
            shared = copy(log)
        } label: {
            Label {
                Text(.logsShare(log.name))
            } icon: {
                Image(systemName: "square.and.arrow.up")
            }
        }
        Button(role: .destructive) {
            deleting = log
        } label: {
            Label {
                Text(.logsDelete(log.name))
            } icon: {
                Image(systemName: "trash")
            }
        }
    }

    private func copy(_ log: LogFile) -> URL? {
        let into = URL.cachesDirectory.appending(path: "logs", directoryHint: .isDirectory)
        do {
            return try LogFiles.copy(from: folder, name: log.name, into: into)
        } catch {
            Self.log.error("Copying a log failed: \(error.localizedDescription, privacy: .private)")
            failure = .copy
            return nil
        }
    }

    private func delete(_ log: LogFile) {
        do {
            try LogFiles.delete(from: folder, name: log.name)
        } catch {
            Self.log.error("Deleting a log failed: \(error.localizedDescription, privacy: .private)")
            failure = .delete
        }
        logs = LogFiles.list(folder)
    }

    private enum Failure { case copy, delete }
}

/// The system's share sheet for one file
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
